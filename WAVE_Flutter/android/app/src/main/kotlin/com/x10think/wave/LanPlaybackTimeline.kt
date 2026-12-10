package com.x10think.wave

/** All timestamps here come from the current host's monotonic capture clock. */
internal class LanPlaybackTimeline {
    enum class Frame { KEEP, SWITCH, DROP }
    private var origin: Long? = null
    private val retired = ArrayDeque<Long>()
    private fun retire() {
        origin?.let { retired.addLast(it) }
        if (retired.size > 32) retired.removeFirst()
    }
    private var newest = Long.MIN_VALUE
    private var cutoff = Long.MIN_VALUE

    fun clear() {
        retired.clear()
        origin = null
        newest = Long.MIN_VALUE
        cutoff = Long.MIN_VALUE
    }

    fun resetAt(hostTime: Long): Boolean {
        if (hostTime <= cutoff) return false
        cutoff = hostTime
        if (newest >= hostTime) return false
        retire()
        origin = null
        return true
    }

    fun accept(id: Long, captured: Long): Frame {
        if (id in retired || captured < cutoff) return Frame.DROP
        if (origin == id) {
            newest = maxOf(captured, newest)
            return Frame.KEEP
        }
        if (captured <= newest) return Frame.DROP
        retire()
        origin = id
        newest = captured
        return Frame.SWITCH
    }
}
