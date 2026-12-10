package com.x10think.wave

/** Bounded LAN playout adaptation. Each quality report is consumed once.
 * Wi-Fi and phone Hotspot use different starting/minimum targets; congestion
 * increases the target quickly, while clean reports recover it gradually.
 * These are tuning starting points, not measured latency guarantees.
 */
internal object LanQualityPolicy {
    const val WIFI_INITIAL_DELAY_MS = 160
    const val WIFI_MIN_DELAY_MS = 120
    const val HOTSPOT_INITIAL_DELAY_MS = 200
    const val HOTSPOT_MIN_DELAY_MS = 160
    const val MAX_DELAY_MS = 600

    fun nextDelay(
        currentMs: Int,
        hasFreshReport: Boolean,
        maxNewGlitches: Int,
        maxRttMs: Double,
        minimumDelayMs: Int = WIFI_MIN_DELAY_MS,
    ): Int {
        val floor = minimumDelayMs.coerceIn(80, MAX_DELAY_MS)
        val current = currentMs.coerceIn(floor, MAX_DELAY_MS)
        if (!hasFreshReport) return current
        if (!maxRttMs.isFinite() || maxNewGlitches < 0) return current
        val unstable = maxNewGlitches > 2 || (maxRttMs >= 0.0 && maxRttMs > 180.0)
        return if (unstable) (current + 40).coerceAtMost(MAX_DELAY_MS)
        else (current - 20).coerceAtLeast(floor)
    }
}
