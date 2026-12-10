# WAVE 6.3.7+21 — Dual Audio Engine Preservation Merge

**Date:** 2026-12-03  
**Base source:** `WAVE_6.3.7+21_Combined_UIUX_01-15_and_Calling_Latency_Fix_2026-12-02(1).zip`  
**Audio Share donor:** `Audio share worked.zip`  
**Output:** combined Flutter/Android and gateway source package; not an APK or device-certified release.

## Objective

Restore the previously working Audio Share engine implementation from the donor archive while preserving the newer WAVE Calls translated-audio engine and the current WAVE 6.3.7+21 UI/UX source.

## Audio Share files restored from the old ZIP

The following three native Audio Share engine core files were restored byte-for-byte from `Audio share worked.zip`:

1. `android/app/src/main/kotlin/com/x10think/wave/AudioPipeline.kt`
2. `android/app/src/main/kotlin/com/x10think/wave/LanEngine.kt`
3. `android/app/src/main/kotlin/com/x10think/wave/MeshEngine.kt`

This restores the donor Audio Share capture/playback pipeline and its existing LAN/Bluetooth receiver-control behavior, including the older `ROLE` command handling. The restored `AudioPipeline.kt` uses its original direct `AudioTrack` construction/write path; it does not call the newer Call-specific PCM helper.

## WAVE Calls engine preserved from the new ZIP

The following Call components remain from the newer WAVE 6.3.7+21 source and were not replaced by donor engine files:

- `android/app/src/main/kotlin/com/x10think/wave/CallTranslatedAudioPlayer.kt`
- `android/app/src/main/kotlin/com/x10think/wave/CallPcmQueuePolicy.kt`
- `android/app/src/main/kotlin/com/x10think/wave/Pcm16AudioTrackIO.kt`
- `android/app/src/main/kotlin/com/x10think/wave/MainActivity.kt` — retains `wave.call/translated_audio` MethodChannel and EventChannel integration.
- `android/app/src/main/kotlin/com/x10think/wave/WaveCallNotifications.kt`
- `lib/features/wave_call/` — current calling UI, API, incoming-call monitor and translated-audio Dart sources.
- `wave-calling-gateway/` — retained, including its tests.
- Call-related tests under `test/wave_call_*.dart`.

The Call player uses a separate 24 kHz mono PCM16 voice-communication AudioTrack and its own duration-bounded queue. The Call-specific `Pcm16AudioTrackIO` helper remains available to WAVE Calls only. Audio Share and WAVE Calls do not share packet transport, queue state, session state or playback pipeline.

## Newer supporting functionality retained

The newer source versions of `MeshForegroundService.kt`, `WaveMediaService.kt`, `MainActivity.kt`, the Call player/helper, translation integration, Dart UI/UX, Android manifests, media controls, notification/overlay support and gateway configuration were retained. The newer defensive input guards in `AdaptivePlayoutPolicy.kt` and `LanQualityPolicy.kt` were also retained.

No entire donor project folder was copied over the new project. The newer WAVE Calls engine and approved UI/UX source were not overwritten. The Call/helper docstrings were clarified to describe the now-separated playback paths accurately.

## Verification completed

- Audio Share donor SHA-256 checks: **3/3 passed**.
- Preserved WAVE Calls implementation/bridge/Dart/gateway SHA-256 checks: **36/36 passed**; the two docstring-only clarifications were separately hash-verified (**2/2 passed**).
- Dual-engine separation/source assertions: **6/6 passed**.
- WAVE translation/gateway suite: **127 passed**.
- Standalone translated-call gateway suite: **28 passed**.
- Approved UI/UX source acceptance checks (CHANGE 01–15): **passed**.
- General WAVE static source audit: **13 checks passed**.
- Kotlin `TranslationCaptionWireTest`: **passed**.
- Kotlin `CallPcmQueuePolicyTest`: **passed**.
- WAVE Audio Share source hard-lock: **passed** — 228 protected non-translation files, 98 translation-editable files, 15 approved UI files.
- ZIP integrity check: run on the final output archive.

The full hash list is in `docs/WAVE_DUAL_AUDIO_ENGINE_MERGE_MANIFEST.json`. The hard-lock manifest was refreshed to make this user-approved merged source the new reviewed baseline.

## Not verified / remaining work

- Flutter/Dart SDK and Android SDK were unavailable in this execution environment: `flutter analyze`, Flutter widget tests, Android Gradle/Kotlin app compilation and APK generation were **not run**.
- No two physical phones were available. Real Audio Share Wi-Fi/Hotspot/Bluetooth direct/relay behavior and WAVE Calls setup/first-audio/speaker latency/underruns remain to be measured on devices.
- This merge preserves the Call source; it does not prove live Gemini connectivity, production billing readiness or measured speaker latency.
- CHANGE 06 still requires a real video upload/transfer operation exposing `bytesTransferred` and `totalBytes`; no fabricated progress is shown.
- CHANGE 13 process-dead incoming-call delivery still requires Firebase project configuration, `google-services.json`, Firebase Messaging setup, authenticated token registration and a trusted backend FCM sender. Android force-stop cannot be bypassed.
- Gateway deployment and release signing/publishing were not performed.

## Final architecture

- **Audio Share:** donor Audio Share `AudioPipeline` + donor LAN and Bluetooth Mesh engine core; current supporting services and defensive playout policies retained.
- **WAVE Calls:** newer independent translated-call PCM player/queue/helper + Gemini Live gateway path.
- **Shared app shell:** newer WAVE 6.3.7+21 UI/UX, media, notification, translation and calling integration.


## 2026-12-03 approved follow-up — Bluetooth Direct-Only Adaptive Audio V2

After the dual-engine merge, the user approved a direct-only Bluetooth architecture. The follow-up implementation is documented in `WAVE_DIRECT_ONLY_ADAPTIVE_AUDIO_V2.md`.

- Bluetooth Audio Share no longer admits receiver children or forwards audio, sync or remote-control packets.
- Four direct Host connections remain the product limit.
- Logical Group A/B assignment performs a stable 3+1 to 2+2 rebalance without physical socket migration.
- Per-peer playout adaptation, shorter bounded queues, AudioTrack short-write handling and limited playback recovery were added.
- Wi-Fi/Hotspot `LanEngine` behavior and all WAVE Calls source files remain protected.

Pure-JVM policy/protocol tests and the 21-check direct-only source audit passed. Flutter/Android builds and physical-phone performance tests remain pending because the required SDKs/devices were unavailable in the implementation environment.
