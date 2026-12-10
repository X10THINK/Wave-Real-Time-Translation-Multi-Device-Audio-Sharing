package com.x10think.wave

import java.util.ArrayDeque
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

/**
 * Direct Bluetooth peer retention and bounded-queue policy.
 *
 * These policies deliberately contain no parent/child or relay topology.
 * Each Bluetooth Receiver is a direct Host peer with its own socket and outbox.
 */
internal object DirectPeerPolicy {
    const val JOIN_GRACE_MS = 8_000L
    const val HEARTBEAT_IDLE_MS = 15_000L
    const val WRITE_STALL_MS = 12_000L
    const val AUDIO_MAX_QUEUED_MS = 200L

    /** Missing PCM is preferable to playing stale audio after a radio stall. */
    fun audioExpired(nowMs: Long, queuedAtMs: Long): Boolean =
        nowMs >= queuedAtMs && nowMs - queuedAtMs > AUDIO_MAX_QUEUED_MS

    /** Bounded, deterministic retry backoff avoids repeated SDP connection storms. */
    fun reconnectDelayMs(failures: Int, addressHash: Int): Long {
        val shift = failures.coerceIn(0, 4)
        val baseMs = 2_000L * (1L shl shift)
        val jitterMs = (addressHash.toLong() and 0x3ffL)
        return (baseMs + jitterMs).coerceAtMost(20_000L)
    }

    fun shouldClose(nowMs: Long, lastHeardMs: Long, writingSinceMs: Long,
                    graceUntilMs: Long): Boolean {
        if (nowMs < graceUntilMs) return false
        val silentTooLong = nowMs >= lastHeardMs &&
            nowMs - lastHeardMs >= HEARTBEAT_IDLE_MS
        val writerStuck = writingSinceMs > 0L && nowMs >= writingSinceMs &&
            nowMs - writingSinceMs >= WRITE_STALL_MS
        return silentTooLong || writerStuck
    }
}

/** One wakeup for both queues; socket writers always service control before audio. */
internal class DirectPeerOutbox<T>(private val regularCapacity: Int, private val controlCapacity: Int) {
    enum class Kind { CONTROL, SYNC, AUDIO, BEST_EFFORT }
    enum class Offer { QUEUED, REPLACED, DROPPED, CLOSED }
    data class Item<T>(val packet: T, val kind: Kind, val enqueuedMs: Long)

    private val lock = ReentrantLock()
    private val available = lock.newCondition()
    private val critical = ArrayDeque<Item<T>>()
    private val regular = ArrayDeque<Item<T>>()
    private var closed = false

    fun offer(item: Item<T>): Offer = lock.withLock {
        if (closed) return Offer.CLOSED
        val priority = item.kind == Kind.CONTROL || item.kind == Kind.SYNC
        val queue = if (priority) critical else regular
        val capacity = if (priority) controlCapacity else regularCapacity
        if (item.kind == Kind.BEST_EFFORT && queue.size >= capacity - 4) return Offer.DROPPED
        val replaced = queue.size >= capacity
        if (replaced) {
            val replaceable = if (priority) Kind.SYNC else Kind.AUDIO
            val oldest = queue.firstOrNull { it.kind == replaceable } ?: return Offer.DROPPED
            queue.remove(oldest)
        }
        queue.addLast(item)
        available.signal()
        if (replaced) Offer.REPLACED else Offer.QUEUED
    }

    fun take(): Item<T>? = lock.withLock {
        while (!closed && critical.isEmpty() && regular.isEmpty()) available.await()
        critical.pollFirst() ?: regular.pollFirst()
    }

    fun regularSize(): Int = lock.withLock { regular.size }
    fun controlSize(): Int = lock.withLock { critical.size }
    fun discardAudio() = lock.withLock { regular.removeIf { it.kind == Kind.AUDIO } }

    fun close() = lock.withLock {
        closed = true
        critical.clear()
        regular.clear()
        available.signalAll()
    }
}
