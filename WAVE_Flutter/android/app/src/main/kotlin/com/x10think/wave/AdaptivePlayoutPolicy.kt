package com.x10think.wave

/**
 * Per-receiver Bluetooth playout adaptation. Starts lower than V2's 300 ms
 * target, then increases quickly on measured queue/drop/RTT congestion and
 * slowly recovers after clean intervals. Values are initial engineering
 * settings and must be validated on physical devices.
 */
internal object AdaptivePlayoutPolicy {
    const val INITIAL_DELAY_MS = 180
    const val MIN_DELAY_MS = 120
    const val MAX_DELAY_MS = 600

    fun bluetoothDelay(
        current: Int,
        newlyDropped: Long,
        queuedFrames: Int,
        rttMs: Double,
    ): Int {
        val measuredRtt = if (rttMs.isFinite() && rttMs >= 0.0) rttMs else 80.0
        val desiredFloor = (MIN_DELAY_MS + ((measuredRtt - 40.0).coerceAtLeast(0.0) * 0.5))
            .toInt().coerceIn(MIN_DELAY_MS, 320)
        val congested = newlyDropped > 0L || queuedFrames >= 3 || measuredRtt > 150.0
        return when {
            congested -> (current + 40).coerceAtMost(MAX_DELAY_MS)
            current > desiredFloor -> (current - 10).coerceAtLeast(desiredFloor)
            current < desiredFloor -> (current + 10).coerceAtMost(desiredFloor)
            else -> current.coerceIn(MIN_DELAY_MS, MAX_DELAY_MS)
        }
    }
}
