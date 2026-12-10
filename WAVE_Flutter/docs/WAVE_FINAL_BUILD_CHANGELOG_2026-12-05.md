# WAVE 6.3.7+24 Source Change Log — 2026-12-05

## Source selection

- Base: ZIP 03 Direct-Only NextGen for Bluetooth direct-only topology, translation voice fallback and current combined project layout.
- UIUX and Calling baseline: ZIP 02 Combined UIUX 01–15 + Calling Latency Fix.
- Audio Share engine: restored from ZIP 02 legacy AudioTrack + MediaCodec/PCM implementation. Oboe and native libopus are intentionally excluded.
- Wi-Fi/Hotspot: retained LAN relay implementation.

## Code changes

1. `AudioPipeline.kt`
   - Uses the legacy `Pcm16AudioTrackIO` AudioTrack path only.
   - Keeps 20 ms scheduled playout and bounded reorder queue.
   - Completes short positive writes and surfaces repeated zero/negative writes.
   - Correctly clears playback-running state on a failed output thread.
   - Adds `recoverPlayback()` for the session watchdog.
   - Adds AudioTrack underrun/buffer diagnostics.
   - Uses nanosecond parking for scheduled frame deadlines.
2. `OpusFrameCodec.kt`
   - Restored the ZIP 02 Android MediaCodec Opus implementation.
   - Conditionally requests Android 11+ low-latency decoder mode only if the selected codec advertises support.
   - PCM remains default; optional Opus is not auto-enabled without receiver capability negotiation.
3. `MeshEngine.kt`
   - Retains ZIP 03 Bluetooth direct-only peers and per-peer bounded queues.
   - Keeps Bluetooth relay and receiver forwarding removed.
   - Removes automatic Opus startup; keeps PCM-first compatibility default.
   - Reports AudioTrack diagnostics, not Oboe metrics.
4. `LanEngine.kt`
   - Retains existing Wi-Fi/Hotspot relay routing.
   - Removes automatic Opus startup; keeps PCM-first compatibility default.
   - Retains playback recovery and AudioTrack diagnostics.
5. Native build removal
   - Removed `NativeAudioBridge.kt` and `android/app/src/main/cpp`.
   - Restored non-CMake Android Gradle configuration.
   - No Oboe or native libopus dependency is required.
6. Live Translation
   - `room_live_s2s.py` now emits 40 ms PCM16 output frames instead of 200 ms frames.
   - Gateway test verifies five 40 ms frames preserve the exact original 200 ms PCM bytes.
   - Removed an unused Host-side `local_fanout_audio` copy because no Receiver transport consumed it.
   - Existing Receiver PCM playback and local TTS fallback retained.
7. Calls and UI
   - ZIP 02 translated-call PCM queue/player, gateway, and UIUX 01–15 preserved.
   - Calls remain a separate 24 kHz AudioTrack pipeline.

## Explicit non-changes

- No Wi-Fi/Hotspot relay removal.
- No Bluetooth relay restoration.
- No Oboe or Native libopus.
- No change to WAVE Calls product architecture.
- No claim that APK/device tests passed.
