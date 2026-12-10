package com.x10think.wave

fun main() {
    val t = LanPlaybackTimeline()
    val switched = LanPlaybackTimeline.Frame.SWITCH
    val keep = LanPlaybackTimeline.Frame.KEEP
    val drop = LanPlaybackTimeline.Frame.DROP
    check(t.accept(11, 100) == switched)
    check(t.accept(11, 90) == keep) // Same-stream UDP reordering.
    check(t.resetAt(200))
    check(t.accept(11, 180) == drop)
    check(t.accept(12, 210) == switched)
    check(!t.resetAt(200)) // Duplicate reset after new audio arrived.
    check(t.accept(13, 310) == switched) // First packet precedes its reset.
    check(!t.resetAt(300))
    check(t.accept(12, 270) == drop)
    check(t.accept(13, 305) == keep)
    check(t.accept(11, 9000) == drop) // An old epoch with a queued future deadline.
    t.clear()
    check(t.accept(7, 1) == switched) // New host has a different clock.
    println("PASS LAN playback timeline")
}
