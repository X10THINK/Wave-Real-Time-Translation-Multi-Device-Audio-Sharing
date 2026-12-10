package com.x10think.wave

fun main() {
    val p = AdaptivePlayoutPolicy
    require(p.INITIAL_DELAY_MS == 180)
    require(p.MIN_DELAY_MS == 120)
    require(p.bluetoothDelay(180, 0, 0, 40.0) == 170)
    require(p.bluetoothDelay(180, 0, 0, 20.0) == 170)
    require(p.bluetoothDelay(180, 1, 0, 40.0) == 220)
    require(p.bluetoothDelay(180, 0, 3, 40.0) == 220)
    require(p.bluetoothDelay(580, 2, 8, 300.0) == 600)
    require(p.bluetoothDelay(600, 3, 8, 300.0) == 600)
    require(p.bluetoothDelay(120, 0, 0, 20.0) == 120)
    require(p.bluetoothDelay(300, 0, 0, 250.0) == 340)
    println("PASS per-peer adaptive playout: lower start, RTT floor, congestion response, recovery and bounds")
}
