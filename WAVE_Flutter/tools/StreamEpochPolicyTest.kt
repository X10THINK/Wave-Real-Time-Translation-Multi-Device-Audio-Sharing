package com.x10think.wave

fun main() {
    val epoch = StreamEpochPolicy(11)
    check(epoch.next(50) == StreamEpochPolicy.Frame(11, 0))
    check(epoch.next(60) == StreamEpochPolicy.Frame(11, 1))

    epoch.reset(22, 100)
    check(epoch.next(99) == null)
    check(epoch.next(100) == StreamEpochPolicy.Frame(22, 0))
    check(epoch.next(110) == StreamEpochPolicy.Frame(22, 1))

    epoch.reset(33, 200)
    check(epoch.next(150) == null)
    check(epoch.next(201) == StreamEpochPolicy.Frame(33, 0))
    println("PASS stream epoch rejects pre-seek PCM and resets sequence once")
}
