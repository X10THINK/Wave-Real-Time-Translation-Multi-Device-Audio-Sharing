# Wave V6.1 — Bug Fix Implementation & Test Report

**Base:** V6 Consolidated Source. **Scope:** 17 Nov 2026 handwritten 10-item report. **Not an APK device certification.**

| # | Bug | Source change | Verification / limitation |
|---|---|---|---|
| 1 | Room Code too long / not working | W6 compact join code, 128-bit CSPRNG token, room-bound AES-GCM key derivation, native nearby room join on Wi-Fi, Bluetooth paired peer workflow | JVM compact/legacy crypto tests pass. Plain Room ID still intentionally not sufficient for security. Compact text code is ~34 chars, not a 4-digit PIN; QR with Host IP remains more reliable if LAN broadcast blocked. Install matching build on all devices. |
| 2 | Recents swipe doesn't stop session | Foreground network and Media3 service `onTaskRemoved` explicitly end native sessions and media | Source path added; Android/OEM callbacks require real-device verification. Normal Home or screen-off continues music. |
| 3 | Receiver pause state doesn't follow Host | New host shared media commands (LAN multicast via authenticated control forwarding; direct Bluetooth authenticated command) + receiver status UI | Protocol tests pass, no full Android test. Bluetooth second-hop status propagation remains unimplemented; Media3 notification/controller pauses bypass Flutter command path. |
| 4 | Audio-only files accepted in Movie Player | Native `MediaMetadataRetriever` checks actual video track | Source added, not phone-validated. Media3 format support remains device/codec dependent. |
| 5 | Images/unsupported files in picker | Audio/video allowed extension lists + native media-track validation | Filter & track checks added; Android DocumentsUI may still visually show generic files on some devices, but open is rejected. |
| 6 | Device songs not listed automatically | Android MediaStore `READ_MEDIA_AUDIO` / legacy read permission; My Music list and refresh, tap-to-play | Source added, not phone-validated. Only music exposed by MediaStore and currently accessible is shown (up to 1000 discovered, 200 rendered). |
| 7 | Missing basic video controls | Media3 seek, ±10 sec, speed, fullscreen video, Fit/Fill/Zoom | Source added; device verification still needed for overlay layout and container orientation. |
| 8 | Extra Audio Broadcast card | Removed; existing Host `mediaOpen/mediaPlay` sets direct internal media PCM | V5 media tap source/loopback tests pass; real audio capture not verified. |
| 9 | Technical Codec/PCM/Opus text in user UI | Removed Host codec switch and media explanations; Network diagnostics collapsed | Source inspection passes. Advanced Opus remains experimental in native code. |
| 10 | Unnecessary toolbar buttons | Simplified media page: relevant play/pause, seek, fullscreen, speed/fit only | Partial: exact toolbar buttons to remove were not identifiable from the photo; latest separately redesigned UI source not available. |

## Regression checks executed

- Legacy source checks: 13, 8, 21, 15, 9, 18 passed respectively.
- New V6.1 source assertions: 14 passed.
- Kotlin framing control test: passed including new global play/pause actions 5/6.
- AES-GCM security: legacy tamper/replay/wrong-key/room and new compact invitation test passed.
- Media PCM test: 16/24/44.1/48 kHz, mono and stereo conversion passed.
- Encrypted UDP localhost loopback: 100 of 100 packets passed.
- **Flutter analyze/test/APK build: NOT RUN; Flutter/Android SDK missing.**
- **Real Android phone validation: NOT RUN.**

## Manual verification checklist (different model phones; install identical V6.1 build on each)

1. A Host joins same Wi-Fi with B Receiver using the W6 compact code; if discovery fails, scan QR and retry. Repeat on hotspot and paired Bluetooth.
2. Host plays music, pauses and resumes. B state must follow; B local pause must not mute C. Check host individual participant control separately.
3. Import an audio file into Video Player: reject. Import a genuine movie: play, seek, fullscreen, fit/fill/zoom. Reject an image. Confirm B only receives audio.
4. Grant Music access; verify accessible tracks are listed without manual file browsing. Tap and confirm Host audio automatically reaches B without an Audio Broadcast button.
5. Lock screen / press Home while music playing; it should continue. Swipe WAVE away from Recent Apps: session/audio should stop. Test after app reopens.
6. Test A Host → B Relay → D Receiver Bluetooth while pausing Host. The *multi-hop pause status* is not yet a supported guarantee. Collect logs rather than claiming complete.
7. Measure playback synchronization, background stability, permissions, battery and room capacity. No fixed latency/receiver count has been certified.

## Approved UI state

Audio Share UX V3.1 navigation is retained. Visual changes in this patch use existing White/Turquoise/Pearl-style components. The separately user-redesigned **final** UI source/design files were not accessible in this upload; pixel-accurate final visual implementation must not be claimed.
