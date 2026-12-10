package com.x10think.wave

/** Assigns transport identity and sequence numbers while rejecting PCM captured
 * before the latest seek or source discontinuity. */
internal class StreamEpochPolicy(initialOrigin: Long) {
    data class Frame(val origin: Long, val sequence: Int)

    private var origin = initialOrigin
    private var sequence = 0
    private var cutoffNs = Long.MIN_VALUE

    @Synchronized fun reset(newOrigin: Long, newCutoffNs: Long) {
        origin = newOrigin
        sequence = 0
        cutoffNs = newCutoffNs
    }

    @Synchronized fun next(capturedNs: Long): Frame? {
        if (capturedNs < cutoffNs) return null
        return Frame(origin, sequence++)
    }
}
