package com.x10think.wave

import com.x10think.wave.DirectPeerOutbox.Kind
import com.x10think.wave.DirectPeerOutbox.Offer
import java.util.concurrent.FutureTask
import java.util.concurrent.TimeUnit

fun main() {
    val p = DirectPeerPolicy
    check(!p.shouldClose(8_000L, 0L, 6_300L, 0L))
    check(!p.shouldClose(7_000L, 0L, 6_000L, 8_000L))
    check(!p.shouldClose(8_000L, 0L, 4_000L, 8_000L))
    check(p.shouldClose(15_001L, 0L, 0L, 0L))
    check(p.shouldClose(25_001L, 20_000L, 13_000L, 0L))
    check(!p.shouldClose(10_000L, 9_000L, 2_000L, 0L))
    check(!p.audioExpired(199L, 0L))
    check(!p.audioExpired(200L, 0L))
    check(p.audioExpired(201L, 0L))
    check(!p.audioExpired(40L, 50L))
    check(p.reconnectDelayMs(0, 0) == 2_000L)
    check(p.reconnectDelayMs(1, 0) == 4_000L)
    check(p.reconnectDelayMs(2, 0) == 8_000L)
    check(p.reconnectDelayMs(3, 0) == 16_000L)
    check(p.reconnectDelayMs(10, 1023) == 20_000L)
    check(p.reconnectDelayMs(-4, 0) == 2_000L)
    verifyOutbox()
    println("PASS DirectPeerPolicy: join grace, heartbeat, writer stall, bounded audio age, reconnect backoff")
}

private fun verifyOutbox() {
    val outbox = DirectPeerOutbox<String>(regularCapacity = 6, controlCapacity = 3)
    fun offer(packet: String, kind: Kind) =
        outbox.offer(DirectPeerOutbox.Item(packet, kind, 1L))

    check(offer("ping", Kind.BEST_EFFORT) == Offer.QUEUED)
    for (index in 1..5) check(offer("pcm $index", Kind.AUDIO) == Offer.QUEUED)
    check(offer("pong", Kind.BEST_EFFORT) == Offer.DROPPED)
    check(offer("pcm 6", Kind.AUDIO) == Offer.REPLACED)
    check(offer("hello", Kind.CONTROL) == Offer.QUEUED)
    check(offer("old sync", Kind.SYNC) == Offer.QUEUED)
    check(offer("admitted", Kind.CONTROL) == Offer.QUEUED)
    check(offer("reset", Kind.CONTROL) == Offer.REPLACED)
    check(offer("extra sync", Kind.SYNC) == Offer.DROPPED)
    check(outbox.controlSize() == 3 && outbox.regularSize() == 6)
    check(List(5) { outbox.take()?.packet } == listOf("hello", "admitted", "reset", "ping", "pcm 2"))
    outbox.discardAudio()
    check(outbox.regularSize() == 0)

    val wake = FutureTask { outbox.take() }
    val writer = Thread(wake).apply { isDaemon = true; start() }
    try {
        waitForWriter(writer)
        check(offer("sync", Kind.SYNC) == Offer.QUEUED)
        check(wake.get(2, TimeUnit.SECONDS)?.packet == "sync")
        val close = FutureTask { outbox.take() }
        val closingWriter = Thread(close).apply { isDaemon = true; start() }
        waitForWriter(closingWriter)
        outbox.close()
        check(close.get(2, TimeUnit.SECONDS) == null)
        check(offer("late pcm", Kind.AUDIO) == Offer.CLOSED)
    } finally {
        outbox.close()
    }
    println("PASS DirectPeerOutbox: priority FIFO, bounds, audio eviction, wakeup and shutdown")
}

private fun waitForWriter(writer: Thread) {
    val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(2)
    while (writer.state != Thread.State.WAITING) {
        check(System.nanoTime() < deadline) { "Direct peer writer did not wait for work" }
        Thread.sleep(1)
    }
}
