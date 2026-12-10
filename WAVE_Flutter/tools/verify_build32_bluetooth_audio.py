#!/usr/bin/env python3
"""Build 32 source audit for four-phone Bluetooth Audio Share only."""
from pathlib import Path
import hashlib
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
KOTLIN = ROOT / 'android/app/src/main/kotlin/com/x10think/wave'
MESH = (KOTLIN / 'MeshEngine.kt').read_text(encoding='utf-8')
PROTO = (KOTLIN / 'MeshProtocol.kt').read_text(encoding='utf-8')
POLICY = (KOTLIN / 'BluetoothCodecPolicy.kt').read_text(encoding='utf-8')
OPUS = (KOTLIN / 'OpusFrameCodec.kt').read_text(encoding='utf-8')
PUBSPEC = (ROOT / 'pubspec.yaml').read_text(encoding='utf-8')
# Verified Build 31 APK source SHA-256 values, including its LAN compile repair.
LAN_BASELINE_SHA256 = {
    'LanEngine.kt': '00b7ea97d659645ee5d9e4f2903bf724435dd58ef4179d97501cf655c56bb7cc',
    'LanRuntime.kt': 'd31dd679f839e402c2e42fbd78a704d0f79bf6f69dd3bdc87a1f66a31f65ad52',
    'LanQualityPolicy.kt': '81a9d5df70b81c6f41b9e08b1f789260efd6a6a79aee324ccd4e783c7c429ac7',
    'LanPlaybackTimeline.kt': 'badc5f276631557fb25037b988546bb02716c4f4cad24c070737671632d95afe',
}

checks = {
    'candidate version is 6.3.7+32': bool(re.search(r'^version: 6\.3\.7\+32$', PUBSPEC, re.M)),
    'Bluetooth remains Host-direct with four receiver slots': 'private val SLOTS = (1..4)' in MESH and 'directCapacity" to 4' in MESH,
    'Bluetooth receiver-to-receiver forwarding remains absent': 'if (a.hops != 0) return' in MESH and 'private val forwarded' not in MESH,
    'Opus is automatic only from three direct receivers': 'OPUS_MIN_RECEIVERS = 3' in POLICY and 'active.size >= BluetoothCodecPolicy.OPUS_MIN_RECEIVERS' in MESH,
    'Host encoder must be locally available before Opus': 'localOpusEncoderReady' in MESH and 'hostEncoderReady' in POLICY,
    'Bluetooth uses 48 kbit/s Opus while LAN keeps the 32 kbit/s default': 'OpusFrameCodec(bitRate = 48_000)' in MESH and 'private val bitRate: Int = 32_000' in OPUS and 'KEY_BIT_RATE,bitRate' in OPUS,
    'every active receiver must advertise decoder capability': 'active.all { it.remoteOpusDecoderSupported }' in MESH,
    'codec capability uses the existing PING/PONG packet path': 'codecCapabilityPingToken' in PROTO and 'opusDecoderCapability' in MESH,
    'Receiver repeats codec capability with its periodic heartbeat': 'val pingToken = if (host) pingNow else' in MESH and 'codecCapabilityPingToken(pingNow, localOpusDecoderReady)' in MESH,
    'legacy/unsupported receivers remain PCM-compatible': 'PCM compatibility mode' in MESH and 'val codec = if (selected == null) 0 else 1' in MESH and 'encoded?.takeIf { remoteOpusDecoderSupported }' in MESH,
    'repeated Opus encode failures switch back to PCM': 'opusEncodeConsecutiveFailures.incrementAndGet() >= 5' in MESH and 'encoder output unavailable' in MESH,
    'repeated Opus decode failures request PCM fallback': 'opusDecodeConsecutiveFailures.incrementAndGet()' in MESH and 'requested safe PCM fallback' in MESH,
    'first Host frame keeps the already-probed Receiver decoder': 'val previousOrigin = lastAudioOrigin' in MESH and 'if (previousOrigin != null) opus.closeDecoder()' in MESH,
    'codec changes preserve healthy peer queues and isolate decoder-loss cleanup': 'Do not flush healthy' in MESH and 'if (!supported) discardQueuedAudio()' in MESH and MESH.count('synchronized(codecQueueLock)') == 2 and 'active.forEach { it.discardQueuedAudio() }' not in MESH,
    'per-peer writer metrics are exposed': all(x in MESH for x in ['writerPackets', 'writerBytes', 'writerSlowWrites', 'writerMaxDurationMs', 'lastSuccessfulWriteAgeMs']),
    'RFCOMM frame length and ciphertext are sent in one write': 'stream.write(framed)' in MESH and 'stream.writeShort(sealed.size)' not in MESH,
    'each Bluetooth writer uses audio scheduling priority': 'Process.THREAD_PRIORITY_AUDIO' in MESH,
    'per-peer playout targets remain independent': 'peer.playoutDelayMs' in MESH[MESH.index('private fun emitMicAudio'):MESH.index('fun setMic(')],
    'Wi-Fi/Hotspot LAN transport/runtime/quality/timeline files are unchanged': all(hashlib.sha256((KOTLIN / name).read_bytes()).hexdigest() == expected for name, expected in LAN_BASELINE_SHA256.items()),
    'Shared PING/PONG framing remains backward-compatible for LAN': 'const val PING = 3' in PROTO and 'const val PONG = 4' in PROTO and 'fun millisToken(t: Long): ByteArray = ByteBuffer.allocate(8).putLong(t).array()' in PROTO,
}

failed = []
for name, ok in checks.items():
    print(('PASS' if ok else 'FAIL') + ': ' + name)
    if not ok:
        failed.append(name)

if failed:
    print(f'FAIL: {len(failed)} Build 32 Bluetooth source check(s).')
    sys.exit(1)
print(f'PASS: {len(checks)}/{len(checks)} Build 32 Bluetooth Audio Share source checks.')
print('LIMIT: source-level checks only; no Android build or physical-device acceptance is implied.')
