#!/usr/bin/env python3
"""Build 29 source-level checks for the Build 28 second-round review.

This is not a Flutter analyzer, Android compilation, deployment, APK install,
acoustic measurement or physical-device acceptance test.
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]

def read(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")

voice = read("lib/features/translation/data/services/voice_output.dart")
group = read("lib/features/translation_broadcast/group_media_controller.dart")
viewmodel = read("lib/features/translation/presentation/viewmodels/translation_session_view_model.dart")
pairing = read("android/app/src/main/kotlin/com/x10think/wave/WaveBluetoothDiscovery.kt")
mesh = read("android/app/src/main/kotlin/com/x10think/wave/MeshEngine.kt")
lan = read("android/app/src/main/kotlin/com/x10think/wave/LanEngine.kt")
edge = read("supabase/functions/translation-room-access/index.ts")
sql = read("supabase/migrations/20261124010000_translation_room_integrity.sql")
room = read("lib/features/translation_broadcast/translation_group_room_screen.dart")
qr_test = read("test/translation_room_qr_test.dart")
pubspec = read("pubspec.yaml")

checks = {
    "Source version is Build 29, 30, 31 or 32 candidate": bool(re.search(r"^version: 6\.3\.7\+(29|30|31|32)$", pubspec, re.M)),
    "PCM playback failure event is exposed": "playbackFailed" in voice,
    "Failed native player is disposed before next start": "await stopLive();" in voice and "await live.dispose();" in voice,
    "PCM failure receives only one bounded retry": "One bounded player recreation/re-feed attempt" in group,
    "PCM failure switches to one caption TTS path": "_activateCaptionFallback(stage)" in group and "if (_captionTtsFallback) return;" in group,
    "Queued old-epoch PCM is invalidated on fallback": "_resetPcm();" in group and "generation != _pcmGeneration" in group,
    "Standard translation view model handles playback failure event": "case LiveVoiceEvent.playbackFailed:" in viewmodel,
    "Bluetooth scan callback is installed before discovery starts": pairing.index("scanResult = result") < pairing.index("radio.startDiscovery()"),
    "Bluetooth bond callback is installed before createBond": pairing.index("bondResult = result") < pairing.index("peer.createBond()"),
    "Bluetooth stop source announces a room-preserving pause": "setGlobalPlaybackState(false)" in mesh[mesh.index("fun stopSharedAudio"):mesh.index("fun mediaDiscontinuity")],
    "Wi-Fi/Hotspot stop source announces a room-preserving pause": "setGlobalPlaybackState(false)" in lan[lan.index("fun stopSharedAudio"):lan.index("fun mediaDiscontinuity")],
    "Bluetooth mic stop announces pause": "audio.stopCapture()\n            setGlobalPlaybackState(false)" in mesh,
    "Wi-Fi/Hotspot mic stop announces pause": "audio.stopCapture()\n            setGlobalPlaybackState(false)" in lan,
    "Secure Edge Function accepts receiver leave and heartbeat": '"leave", "heartbeat"' in edge,
    "Leave/heartbeat checks authenticated room membership": "member.member_role !== role" in edge,
    "Leave marks membership disconnected": 'action === "leave" ? "disconnected"' in edge,
    "Heartbeat refreshes membership last_seen_at": "last_seen_at: new Date().toISOString()" in edge,
    "Rejoin refreshes the same membership row": "connection_state='connecting'" in sql and "last_seen_at=now()" in sql,
    "Capacity excludes disconnected/expired members": "connection_state <> 'disconnected'" in sql and "interval '90 seconds'" in sql,
    "Flutter sends periodic membership heartbeat": "Duration(seconds: 30)" in room and "_sendMembershipHeartbeat()" in room,
    "Receiver leave calls secure leave action": "host ? 'close' : 'leave'" in room,
    "QR close/back/reopen widget regression test retained": "Closing or backing out of the room QR keeps the room active" in qr_test,
    "Bluetooth remains Host-direct; no receiver-to-receiver relay": "Bluetooth Classic RFCOMM direct-only" in mesh and "Bluetooth Audio Share is strictly Host-direct" in mesh,
}

for name, ok in checks.items():
    print(("PASS" if ok else "FAIL") + " " + name)

failed = [name for name, ok in checks.items() if not ok]
print(f"\nSummary: {len(checks)-len(failed)}/{len(checks)} source checks passed.")
print("LIMIT: source checks only; no Flutter/Dart SDK, Android SDK, ADB device, gateway deployment or acoustic test is implied.")
if failed:
    sys.exit(1)
