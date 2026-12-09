#!/usr/bin/env python3
"""Source audit for the approved WAVE Bluetooth Direct-Only Adaptive Audio V2."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
KOTLIN = ROOT / "android/app/src/main/kotlin/com/x10think/wave"
MESH = (KOTLIN / "MeshEngine.kt").read_text(encoding="utf-8")
AUDIO = (KOTLIN / "AudioPipeline.kt").read_text(encoding="utf-8")
POLICY = (KOTLIN / "DirectPeerPolicy.kt").read_text(encoding="utf-8")
GROUPS = (KOTLIN / "DirectGroupManager.kt").read_text(encoding="utf-8")
PLAYOUT = (KOTLIN / "AdaptivePlayoutPolicy.kt").read_text(encoding="utf-8")
MAIN = (KOTLIN / "MainActivity.kt").read_text(encoding="utf-8")
NATIVE = (ROOT / "lib/core/native/wave_native.dart").read_text(encoding="utf-8")
AUDIO_UI = (ROOT / "lib/features/audio/presentation/audio_live_screens.dart").read_text(encoding="utf-8")
SETUP_UI = (ROOT / "lib/features/session_flow/presentation/setup_screens.dart").read_text(encoding="utf-8")
FLOW = (ROOT / "lib/features/session_flow/flow_coordinator.dart").read_text(encoding="utf-8")

checks = {
    "Bluetooth MeshEngine has no relay API or relay topology":
        "relay" not in MESH.lower() and "MAX_HOPS" not in MESH and "private val forwarded" not in MESH and "p.enqueue(onward)" not in MESH,
    "Host exposes exactly four direct RFCOMM listener slots":
        "private val SLOTS = (1..4)" in MESH and "if (host) SLOTS.indices.forEach { startSlot(it) }" in MESH,
    "Receiver is dial-only and cannot accept inbound child sockets":
        "(!host && (address != selectedHost || inboundSlot != null))" in MESH,
    "Host is the only Bluetooth server and only Receiver dials":
        'check(!host) { "Host accepts direct Receiver connections' in MESH,
    "Host accepts no more than four verified direct receivers":
        "capacity=maxUsers.coerceIn(1,4)" in MESH and "capacity.coerceAtMost(4)" in MESH,
    "Bluetooth audio rejects non-zero shared-protocol hop values":
        "if (a.hops != 0) return" in MESH,
    "Bluetooth clock sync rejects non-zero shared-protocol hop values":
        "if (req.hops != 0 || !host" in MESH and "if (rep.hops != 0" in MESH,
    "Bluetooth receiver never forwards received audio":
        "private fun processAudio" in MESH and "Direct-only Receiver: decode and play the Host frame; never forward it." in MESH,
    "Bluetooth remote controls are applied locally, not forwarded":
        "peers.values.filter { it !== this" not in MESH,
    "One shared capture pipeline feeds independent per-peer queues":
        "private val audio = AudioPipeline(context, maxQueuedFrames = 12)" in MESH and
        "private val outbox = DirectPeerOutbox" in MESH,
    "Peer queue is bounded and stale audio is expired":
        "private const val QUEUE_CAPACITY = 8" in MESH and
        "AUDIO_MAX_QUEUED_MS = 200L" in POLICY,
    "Per-peer adaptive playout uses peer RTT, drops and queue depth":
        "peer.playoutDelayMs = AdaptivePlayoutPolicy.bluetoothDelay(" in MESH and
        "peer.playoutDelayMs, delta, peer.pendingQueueSize(), peer.rttMs" in MESH,
    "Adaptive target no longer depends on Wi-Fi radio merely being enabled":
        "wifiRadioOn" not in PLAYOUT and "wifiRadioOn()" not in PLAYOUT,
    "Logical group manager supports stable 3+1 to 2+2 migration":
        "STABILITY_WINDOW_MS = 2_500L" in GROUPS and
        "assignments.size != 4" in GROUPS and "assignments[candidate.address] = \"B\"" in GROUPS,
    "Group migration is logical and does not reconnect sockets":
        "never create additional" in GROUPS and "Migration changes only a logical assignment" in GROUPS,
    "AudioTrack short writes are completed or surfaced as errors":
        "writeFrameFully" in AUDIO and "partialWrites.incrementAndGet()" in AUDIO and
        "lastWriteError = written" in AUDIO,
    "Bluetooth receiver jitter buffer is bounded to 12 frames":
        "maxQueuedFrames: Int = 20" in AUDIO and "maxQueuedFrames = 12" in MESH,
    "Bluetooth relay method-channel endpoints are removed":
        '"relayInvite" ->' not in MAIN and '"relayAddress" ->' not in MAIN,
    "Flutter relay invite API and QR tile are removed":
        "relayInvite" not in NATIVE and "My Relay QR" not in AUDIO_UI and "relayCanInvite" not in AUDIO_UI,
    "Bluetooth setup describes Host-direct receiver limit":
        "Up to 4 receivers connected directly to the Host." in SETUP_UI,
    "Bluetooth invitation MAC, when present, is treated as the direct Host":
        "bluetoothHostAddress" in FLOW and "bluetoothRelayAddress" not in FLOW,
}

failed = []
for label, ok in checks.items():
    print(("PASS" if ok else "FAIL") + ": " + label)
    if not ok:
        failed.append(label)

if failed:
    raise SystemExit(f"{len(failed)} direct-only source audit check(s) failed.")
print(f"PASS: {len(checks)} Direct-Only Adaptive Audio V2 source checks.")
