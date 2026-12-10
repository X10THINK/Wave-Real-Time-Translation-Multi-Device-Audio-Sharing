package com.x10think.wave

/** Pure duration accounting for the translated-call native PCM queue. */
internal class CallPcmQueuePolicy(
    sampleRateHz: Int = 24_000,
    maxPendingMs: Int = 320,
) {
    init {
        require(sampleRateHz in 8_000..48_000)
        require(maxPendingMs in 100..2_000)
    }

    private val bytesPerSecond = sampleRateHz.toLong() * 2L // mono PCM16
    val maxPendingBytes: Long = bytesPerSecond * maxPendingMs / 1_000L

    fun pendingMs(pendingBytes: Long): Int =
        ((pendingBytes.coerceAtLeast(0L) * 1_000L) / bytesPerSecond).toInt()

    fun canAccept(pendingBytes: Long, incomingBytes: Int): Boolean =
        incomingBytes > 0 && incomingBytes % 2 == 0 &&
            pendingBytes >= 0 && pendingBytes + incomingBytes <= maxPendingBytes
}
