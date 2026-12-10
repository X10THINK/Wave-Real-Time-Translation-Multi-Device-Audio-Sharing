package com.x10think.wave

/** Host minus receiver offset in elapsed-realtime nanoseconds. */
internal class ReceiverClock {
    private data class Sample(val time: Long, val offset: Long, val rtt: Long)
    private val window = ArrayDeque<Sample>()
    private var last = 0L
    private var offset = 0L
    private var driftPpm = 0.0

    @Synchronized fun clear() {
        window.clear()
        last = 0
        driftPpm = 0.0
    }

    @Synchronized fun update(time: Long, estimate: ClockMath.Estimate): Boolean {
        if (last != 0L && time <= last) return false
        if (time - last > 7_000_000_000L) clear()
        val best = window.minOfOrNull { it.rtt }
        if (estimate.rttNanos > 500_000_000L ||
            (best != null && estimate.rttNanos > best * 2 + 12_000_000L)) return false
        val sample = Sample(time, estimate.offsetNanos, estimate.rttNanos)
        window.addLast(sample)
        if (window.size > 8) window.removeFirst()
        val ranked = window.sortedBy { it.rtt }.take(3).map { it.offset }.sorted()
        val target = ranked[ranked.size / 2]
        offset = if (last == 0L) target else offset + (target - offset).coerceIn(-2_000_000L, 2_000_000L)
        val first = window.first()
        if (time - first.time >= 4_000_000_000L) {
            driftPpm = ((sample.offset - first.offset).toDouble() * 1e6 /
                (time - first.time)).coerceIn(-250.0, 250.0)
        }
        last = time
        return true
    }

    @Synchronized fun at(time: Long): Long? {
        val age = time - last
        if (window.isEmpty() || age !in 0..7_000_000_000L) return null
        return offset + (age * driftPpm / 1e6).toLong()
    }

    @Synchronized fun diagnostics(time: Long) = mapOf(
        "clockSampleAgeMs" to if (last == 0L) -1L else (time - last) / 1_000_000L,
        "clockSampleCount" to window.size,
        "clockUncertaintyMs" to window.minOfOrNull { it.rtt / 2e6 },
        "clockDriftPpmEstimate" to driftPpm,
    )
}
