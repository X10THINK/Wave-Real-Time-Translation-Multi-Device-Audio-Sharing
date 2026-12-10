package com.x10think.wave

fun main() {
    val manager = DirectGroupManager()
    check(manager.add("R1") == "A")
    check(manager.add("R2") == "A")
    check(manager.add("R3") == "A")
    check(manager.snapshot().values.count { it == "A" } == 3)
    check(manager.add("R4") == "B")
    check(manager.snapshot().values.count { it == "A" } == 3)
    check(manager.snapshot().values.count { it == "B" } == 1)

    val notReady = listOf(
        health("R1", "A", 1_000, true, 35.0, 0, 0),
        health("R2", "A", 1_000, true, 40.0, 0, 0),
        health("R3", "A", 1_000, true, 45.0, 0, 0),
        health("R4", "B", 9_000, false, 40.0, 0, 0),
    )
    check(manager.rebalance(notReady, 12_000) == null)

    val ready = notReady.map {
        if (it.address == "R4") it.copy(clockSyncSeen = true) else it
    }
    val migration = manager.rebalance(ready, 12_000)
    val moved = migration ?: error("Expected stable 3+1 to 2+2 migration")
    check(moved.from == "A" && moved.to == "B")
    check(manager.snapshot().values.count { it == "A" } == 2)
    check(manager.snapshot().values.count { it == "B" } == 2)
    check(manager.rebalance(ready, 13_000) == null) // idempotent

    manager.remove("R4")
    check(manager.snapshot().values.all { it == "A" })
    check(manager.add("R5") == "B")
    manager.clear()
    check(manager.snapshot().isEmpty())
    println("PASS DirectGroupManager: 3+1 admission, stable 2+2 rebalance, removal and rejoin")
}

private fun health(
    address: String, group: String, verifiedAt: Long, synced: Boolean,
    rtt: Double, queue: Int, drops: Long,
) = DirectGroupManager.PeerHealth(address, group, verifiedAt, synced, rtt, queue, drops)
