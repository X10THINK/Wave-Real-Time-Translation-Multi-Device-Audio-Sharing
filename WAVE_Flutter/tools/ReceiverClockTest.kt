package com.x10think.wave

fun main() {
    val clock = ReceiverClock()
    check(clock.at(0L) == null)
    var time = 10_000_000_000L
    fun sample(offset: Long, rtt: Long = 10_000_000L) =
        clock.update(time, ClockMath.Estimate(offset, rtt))
    check(sample(100_000_000L))
    check(clock.at(time) == 100_000_000L)
    time += 2_000_000_000L
    check(!sample(900_000_000L, 200_000_000L))
    check(sample(100_100_000L))
    time += 2_000_000_000L
    check(sample(100_200_000L))
    check(clock.at(time + 1_000_000_000L)!! > clock.at(time)!!)
    val previous = clock.at(time)!!
    time += 1_000_000_000L
    check(sample(250_000_000L))
    check(kotlin.math.abs(clock.at(time)!! - previous) <= 2_000_000L)
    check(clock.at(time + 8_000_000_000L) == null)
    clock.clear()
    check(clock.at(time) == null)
    check(sample(-20_000_000L))
    check(clock.at(time) == -20_000_000L)
    println("PASS receiver clock acquisition, slew, drift, RTT rejection, expiry and reset")
}
