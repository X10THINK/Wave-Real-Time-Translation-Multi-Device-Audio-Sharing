package com.x10think.wave

fun main() {
    val policy = CallPcmQueuePolicy(sampleRateHz = 24_000, maxPendingMs = 320)
    check(policy.maxPendingBytes == 15_360L)
    check(policy.pendingMs(6_720L) == 140)
    check(policy.canAccept(14_400L, 960))
    check(!policy.canAccept(14_401L, 960))
    check(!policy.canAccept(0L, 959))
    check(!policy.canAccept(15_360L, 2))
    println("CallPcmQueuePolicyTest OK")
}
