package com.x10think.wave

fun main() {
    val policy = LanQualityPolicy
    check(policy.WIFI_INITIAL_DELAY_MS == 160)
    check(policy.WIFI_MIN_DELAY_MS == 120)
    check(policy.HOTSPOT_INITIAL_DELAY_MS == 200)
    check(policy.HOTSPOT_MIN_DELAY_MS == 160)
    check(policy.nextDelay(160, false, 9, 900.0) == 160)
    check(policy.nextDelay(160, true, 3, 20.0) == 200)
    check(policy.nextDelay(580, true, 5, 500.0) == 600)
    check(policy.nextDelay(160, true, 0, 50.0) == 140)
    check(policy.nextDelay(120, true, 0, 50.0) == 120)
    check(policy.nextDelay(200, true, 0, 50.0, policy.HOTSPOT_MIN_DELAY_MS) == 180)
    check(policy.nextDelay(160, true, 0, 250.0) == 200)
    println("PASS LAN quality: Wi-Fi/Hotspot floors, congestion response, clean recovery and bounds")
}
