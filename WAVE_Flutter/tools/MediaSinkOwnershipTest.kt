package com.x10think.wave

import java.nio.ByteBuffer
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

fun main() {
    val oldFrames = AtomicInteger(0)
    val newFrames = AtomicInteger(0)
    val latch = CountDownLatch(1)
    val oldOwner: (ByteArray, Long) -> Unit = { _, _ -> oldFrames.incrementAndGet() }
    val newOwner: (ByteArray, Long) -> Unit = { _, _ -> newFrames.incrementAndGet(); latch.countDown() }
    WaveInternalMediaTap.setInputFormat(16_000, 1, 2)
    WaveInternalMediaTap.setSink(oldOwner)
    WaveInternalMediaTap.setSink(newOwner)
    WaveInternalMediaTap.detachSink(oldOwner)
    check(WaveInternalMediaTap.hasSink(newOwner))
    WaveInternalMediaTap.takeBuffer(ByteBuffer.allocate(1280), System.nanoTime())
    check(latch.await(1, TimeUnit.SECONDS)) { "media PCM worker did not deliver frames" }
    check(oldFrames.get() == 0 && newFrames.get() > 0)
    WaveInternalMediaTap.detachSink(newOwner)
    check(!WaveInternalMediaTap.hasSink(newOwner))
    println("PASS media tap ownership and asynchronous PCM worker delivery")
}
