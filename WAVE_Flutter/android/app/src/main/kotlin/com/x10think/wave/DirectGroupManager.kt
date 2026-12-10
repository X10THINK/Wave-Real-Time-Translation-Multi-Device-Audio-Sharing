package com.x10think.wave

/**
 * Logical scheduling groups for the four direct Bluetooth peers.
 *
 * Groups are metadata/scheduling domains only: they never create additional
 * Bluetooth adapters, sockets, capture pipelines, or receiver-to-receiver links.
 */
internal class DirectGroupManager {
    data class PeerHealth(
        val address: String,
        val groupId: String,
        val verifiedAtMs: Long,
        val clockSyncSeen: Boolean,
        val rttMs: Double,
        val queueDepth: Int,
        val recentAudioDrops: Long,
    )

    data class Migration(val address: String, val from: String, val to: String)

    private val assignments = LinkedHashMap<String, String>()

    @Synchronized
    fun add(address: String): String {
        assignments[address]?.let { return it }
        val groupA = assignments.values.count { it == "A" }
        val groupB = assignments.values.count { it == "B" }
        val group = if (assignments.size < 3 && groupB == 0) "A"
                    else if (groupA > groupB) "B"
                    else "A"
        assignments[address] = group
        return group
    }

    @Synchronized
    fun remove(address: String) {
        assignments.remove(address)
        // With three or fewer peers, keep a single active group. A future
        // fourth peer will again enter B before the stability-gated rebalance.
        if (assignments.size <= 3) {
            assignments.keys.toList().forEach { assignments[it] = "A" }
        }
    }

    /**
     * Converts 3+1 into 2+2 only after the newest peer has been stable and
     * synchronized. Migration changes only a logical assignment; no socket is
     * closed, reopened, or moved between phones.
     */
    @Synchronized
    fun rebalance(peers: List<PeerHealth>, nowMs: Long): Migration? {
        if (assignments.size != 4 || peers.size != 4) return null
        val a = assignments.filterValues { it == "A" }.keys
        val b = assignments.filterValues { it == "B" }.keys
        if (a.size != 3 || b.size != 1) return null

        val newPeer = peers.firstOrNull { it.address in b } ?: return null
        if (nowMs < newPeer.verifiedAtMs ||
            nowMs - newPeer.verifiedAtMs < STABILITY_WINDOW_MS ||
            !newPeer.clockSyncSeen ||
            newPeer.rttMs < 0.0 ||
            newPeer.queueDepth > MAX_READY_QUEUE_DEPTH ||
            newPeer.recentAudioDrops > 0L) return null

        val candidate = peers.asSequence()
            .filter { it.address in a }
            .minByOrNull(::migrationRisk) ?: return null

        assignments[candidate.address] = "B"
        return Migration(candidate.address, "A", "B")
    }

    @Synchronized
    fun groupFor(address: String): String = assignments[address] ?: "A"

    @Synchronized
    fun snapshot(): Map<String, String> = assignments.toMap()

    @Synchronized
    fun clear() = assignments.clear()

    private fun migrationRisk(peer: PeerHealth): Double {
        val rtt = if (peer.rttMs.isFinite() && peer.rttMs >= 0.0) peer.rttMs else 500.0
        return peer.queueDepth * 1_000.0 + rtt * 10.0 + peer.recentAudioDrops * 5_000.0
    }

    companion object {
        const val STABILITY_WINDOW_MS = 2_500L
        const val MAX_READY_QUEUE_DEPTH = 2
    }
}
