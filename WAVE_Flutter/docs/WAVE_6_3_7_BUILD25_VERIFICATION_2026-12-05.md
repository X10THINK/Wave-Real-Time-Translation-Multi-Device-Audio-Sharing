# WAVE Build 25 — Verification Report

## Environment

- Source: uploaded `WAVE_6.3.7+24_Legacy_AudioTrack_UIUX_Integrated_2026-12-05_Source.zip`
- Build identity: 6.3.7+25
- Python: available
- Kotlin compiler: available (JVM-only test sources)
- Flutter / Dart: unavailable
- Android SDK / emulator / physical devices: unavailable

## Results

| Verification | Result |
|---|---:|
| Translation Gateway pytest | 131 passed |
| WAVE Calling Gateway pytest | 28 passed |
| MediaPcmBridge signal / format tests | PASS |
| MediaPcmBridge 20 ms source timestamp cadence | PASS |
| Media tap asynchronous ownership/delivery | PASS |
| Live Translation receiver queue-drop metrics | PASS |
| LAN adaptive playout policy | PASS |
| Bluetooth adaptive playout policy | PASS |
| Translated-call queue policy | PASS |
| Build 25 source acceptance audit | Run result recorded in package checks |
| Bluetooth Direct-Only source audit | Run result recorded in package checks |
| UIUX 01–09 source audit | Run result recorded in package checks |
| Flutter analyze / Flutter tests | NOT RUN — Flutter unavailable |
| Android APK build | NOT RUN — Flutter / Android SDK unavailable |
| Physical device latency / audio tests | NOT RUN — devices unavailable |

## Interpretation

The Python gateway tests and JVM-only Kotlin tests verify their respective logic and source contracts. They do not prove Android AudioTrack behavior, real network jitter, device codec support, actual speaker latency, video lip-sync, Gemini cloud latency, or production readiness.

Before release, run the supplied Windows combined checks, build a release APK, then collect per-device metrics: `senderDrops`, `lateAudioFrames`, `underruns`, `audioTrackUnderruns`, `audioTrackBufferMs`, `mediaTapQueueDepth`, `mediaTapInputDrops`, translation first-audio P50/P95, receiver buffered audio P50/P95, and translated-call pending audio / underruns.
