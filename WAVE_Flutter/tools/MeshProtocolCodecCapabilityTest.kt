package com.x10think.wave

fun main() {
    val now = 987_654_321_123_456L
    val opus = MeshProtocol.codecCapabilityPingToken(now, true)
    val pcm = MeshProtocol.codecCapabilityPingToken(now, false)
    check(MeshProtocol.opusDecoderCapability(opus) == true)
    check(MeshProtocol.opusDecoderCapability(pcm) == false)
    check(MeshProtocol.pingTimestamp(opus) <= now)
    check(now - MeshProtocol.pingTimestamp(opus) < (1L shl 20))
    check(MeshProtocol.pingTimestamp(pcm) <= now)
    check(now - MeshProtocol.pingTimestamp(pcm) < (1L shl 20))
    val ordinary = 987_654_321_123_456L and ((1L shl 20) - 1L).inv()
    check(MeshProtocol.opusDecoderCapability(ordinary) == null)
    check(MeshProtocol.pingTimestamp(ordinary) == ordinary)
    println("PASS MeshProtocolCodecCapability: backward-compatible PING marker and RTT timestamp recovery")
}
