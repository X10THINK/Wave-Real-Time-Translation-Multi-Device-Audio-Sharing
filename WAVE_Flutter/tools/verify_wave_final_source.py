#!/usr/bin/env python3
"""Source-level acceptance checks for WAVE 6.3.7+24 legacy AudioTrack build."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
PKG = ROOT.parent
KOTLIN = ROOT / "android/app/src/main/kotlin/com/x10think/wave"

def read(path: str) -> str:
    p = ROOT / path
    assert p.is_file(), f"Missing source: {path}"
    return p.read_text(encoding="utf-8")

pipeline = read("android/app/src/main/kotlin/com/x10think/wave/AudioPipeline.kt")
opus = read("android/app/src/main/kotlin/com/x10think/wave/OpusFrameCodec.kt")
mesh = read("android/app/src/main/kotlin/com/x10think/wave/MeshEngine.kt")
lan = read("android/app/src/main/kotlin/com/x10think/wave/LanEngine.kt")
call_player = read("android/app/src/main/kotlin/com/x10think/wave/CallTranslatedAudioPlayer.kt")
call_buffer = read("lib/features/wave_call/call_pcm_buffer.dart")
call_output = read("lib/features/wave_call/call_translated_audio_output.dart")
main_activity = read("android/app/src/main/kotlin/com/x10think/wave/MainActivity.kt")
room_live = read("translation_gateway/gateway/room_live_s2s.py")
group_media = read("lib/features/translation_broadcast/group_media_controller.dart")
voice_output = read("lib/features/translation/data/services/voice_output.dart")
app_gradle = read("android/app/build.gradle.kts")
pubspec = read("pubspec.yaml")
media_bridge = read("android/app/src/main/kotlin/com/x10think/wave/MediaPcmBridge.kt")
media_service = read("android/app/src/main/kotlin/com/x10think/wave/WaveMediaService.kt")
pcm_io = read("android/app/src/main/kotlin/com/x10think/wave/Pcm16AudioTrackIO.kt")
lan_policy = read("android/app/src/main/kotlin/com/x10think/wave/LanQualityPolicy.kt")

checks = {
    "Build version is 6.3.7+29 through +32": bool(re.search(r"^version: 6\.3\.7\+(29|30|31|32)$", pubspec, re.M)),
    "Audio Share playback is legacy AudioTrack only":
        "Pcm16AudioTrackIO.createLowLatencyMonoTrack" in pipeline and
        "NativeAudioBridge" not in pipeline and "outputEngineName: String get() = \"AudioTrack\"" in pipeline,
    "Audio Share retains 20 ms 16 kHz PCM frames":
        "RATE = 16_000" in pipeline and "FRAME_NS = 20_000_000L" in pipeline and
        "FRAME_BYTES" in pipeline,
    "AudioTrack partial writes are completed and errors surfaced":
        "writeFrameFully" in pipeline and "partialWrites.incrementAndGet()" in pipeline and
        "lastWriteError = written" in pipeline,
    "AudioTrack failure clears running state and can recover":
        "playbackRunning.set(false)" in pipeline and "fun recoverPlayback()" in pipeline,
    "AudioTrack underruns and buffer metrics are exposed":
        "audioTrackUnderruns" in pipeline and "audioTrackBufferFrames" in pipeline and
        "audioTrackBufferMs" in pipeline,
    "Audio Share queues are bounded to shorter LAN/Bluetooth windows":
        "maxQueuedFrames = 16" in lan and "maxQueuedFrames = 12" in mesh and
        "bufferDurationMs = 40" in pipeline and
        "contentType = AudioAttributes.CONTENT_TYPE_MUSIC" in pipeline and
        "setContentType(contentType)" in pcm_io,
    "No Oboe or native libopus bridge remains in Android source":
        not (KOTLIN / "NativeAudioBridge.kt").exists() and
        not (ROOT / "android/app/src/main/cpp").exists() and
        "NativeAudioBridge" not in opus and "oboe" not in pipeline.lower(),
    "Legacy Android MediaCodec Opus remains optional with bounded dequeue waits":
        "MediaCodec.createByCodecName" in opus and "MediaFormat.KEY_LOW_LATENCY" in opus and
        "dequeueInputBuffer(1_500)" in opus and "repeat(4)" in opus and
        "NativeAudioBridge" not in opus,
    "Audio Share defaults to PCM-first compatibility mode":
        "opusEnabled = false" in mesh and "opusEnabled = false" in lan,
    "Wi-Fi/Hotspot playout has separate lower adaptive floors":
        "WIFI_INITIAL_DELAY_MS = 160" in lan_policy and
        "HOTSPOT_INITIAL_DELAY_MS = 200" in lan_policy and
        "minimumDelayMs=minimumPlayoutDelayMs" in lan,
    "Wi-Fi/Hotspot playout has separate lower adaptive floors":
        "WIFI_INITIAL_DELAY_MS = 160" in lan_policy and
        "HOTSPOT_INITIAL_DELAY_MS = 200" in lan_policy and
        "minimumDelayMs=minimumPlayoutDelayMs" in lan,
    "Bluetooth Mesh is direct-only with four Host listener slots":
        "private val SLOTS = (1..4)" in mesh and "if (a.hops != 0) return" in mesh and
        "Direct-only Receiver" in mesh,
    "Bluetooth Mesh has no relay forwarding":
        "MAX_HOPS" not in mesh and "private val forwarded" not in mesh and
        "p.enqueue(onward)" not in mesh,
    "Wi-Fi and Hotspot relay is retained":
        "MAX_HOPS" in lan and "frame.hops<MAX_HOPS" in lan and "sendAudio(onwards" in lan,
    "WAVE Calls remain on separate 24 kHz AudioTrack path":
        "SAMPLE_RATE_HZ = 24_000" in call_player and
        "Pcm16AudioTrackIO.createLowLatencyMonoTrack" in call_player and
        "CallTranslatedAudioPlayer" in main_activity and "Audio Share" in call_player,
    "Translated Calls use 20 ms input/output framing and bounded queue":
        "frameBytes = 640" in call_buffer and
        "maxPendingMs = 320" in call_buffer and "'maxPendingMs': 320" in call_output and
        "TRACK_BUFFER_MS = 120" in call_player and "prebufferMs: Int = 120" in call_player,
    "Live Translation gateway emits 40 ms PCM frames":
        "LIVE_OUTPUT_FRAME_BYTES = 1_920" in room_live and
        "while len(pcm_pending) >= LIVE_OUTPUT_FRAME_BYTES" in room_live,
    "Receiver live PCM and local TTS fallback remain":
        "_liveVoice.pushLive(data)" in group_media and "_scheduleAudioArrivalFallback" in group_media and
        "_captionSpeech.addDelta(delta)" in group_media,
    "Receiver live voice uses reduced adaptive startup and sampled buffer queries":
        "defaultValue: 140" in voice_output and "Duration(milliseconds: 800)" in voice_output and
        "_bufferClock.elapsedMilliseconds - _lastBufferQueryMs >= 200" in voice_output,
    "Unused Host local_fanout_audio queue copy is removed":
        "local_fanout_audio" not in room_live,
    "No native CMake/NDK audio build is configured":
        "externalNativeBuild" not in app_gradle and "cmake" not in app_gradle.lower(),
    "Media3 PCM conversion is moved to bounded worker and preserves source timestamps":
        "ArrayBlockingQueue<QueuedMediaBuffer>(8)" in media_bridge and
        "timedOutput" in media_bridge and
        "SystemClock.elapsedRealtimeNanos()" in media_service and
        "mediaTapInputDrops" in lan and "mediaTapInputDrops" in mesh,
    "Live Translation credit reservations are prefetched off frame boundary":
        "def _prefetch_next" in room_live and "settlement_tasks" in room_live and
        "self._schedule_settlement(completed)" in room_live,
    "Live Translation membership checks run periodically outside the PCM receive loop":
        "async def _verification_loop" in room_live and
        "not self.coordinator._authorization_healthy" in room_live,
    "Live Translation reconnect replay is bounded to recent packets":
        "RECOVERY_SECONDS = 2" in room_live and "RECOVERY_MAX_REPLAY_PACKETS = 8" in room_live,
    "Live Translation receiver queue drops are measured":
        "receiver_queue_drops" in room_live and "peak_receiver_queue_depth" in room_live,
    "Media3 PCM conversion is moved to bounded worker and preserves frame timestamps":
        "ArrayBlockingQueue<QueuedMediaBuffer>(8)" in read("android/app/src/main/kotlin/com/x10think/wave/MediaPcmBridge.kt") and
        "timedOutput" in read("android/app/src/main/kotlin/com/x10think/wave/MediaPcmBridge.kt") and
        "SystemClock.elapsedRealtimeNanos()" in read("android/app/src/main/kotlin/com/x10think/wave/WaveMediaService.kt"),
}

failed = []
for label, ok in checks.items():
    print(("PASS" if ok else "FAIL") + ": " + label)
    if not ok:
        failed.append(label)

# The standalone translated-call gateway is in the package root.
# In the combined source archive, WAVE Calls gateway is a sibling of WAVE_Flutter.
# Keep compatibility with older layouts that placed it inside the Flutter project.
call_gateway_candidates = [
    PKG.parent / "wave-calling-gateway/gateway/call_translate_app.py",
    PKG / "wave-calling-gateway/gateway/call_translate_app.py",
]
call_gateway = next((candidate for candidate in call_gateway_candidates if candidate.is_file()), None)
if call_gateway is not None:
    text = call_gateway.read_text(encoding="utf-8")
    ok = "CALL_OUTPUT_FRAME_BYTES" in text and "CALL_OUTPUT_FRAME_MS" in text
else:
    ok = False
print(("PASS" if ok else "FAIL") + ": WAVE Calls gateway keeps 20 ms output frame constants")
if not ok:
    failed.append("WAVE Calls gateway keeps 20 ms output frame constants")

if failed:
    raise SystemExit(f"FAIL: {len(failed)} WAVE final source check(s)")
print(f"PASS: {len(checks) + 1} WAVE 6.3.7 source checks (not a Flutter build or device test)")
