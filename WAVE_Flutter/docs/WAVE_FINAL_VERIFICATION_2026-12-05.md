# WAVE 6.3.7+24 Verification — 2026-12-05

## Verification status

This report records source-level and automated tests executed in the packaging environment. It is not a physical-device test report.

### Executed checks

- Translation Gateway: **127 Python tests passed**.
- Standalone WAVE Calling Gateway: **28 Python tests passed**.
- UIUX 01–15 source acceptance: **PASS**.
- Bluetooth Direct-Only source audit: **21/21 PASS**.
- WAVE final architecture audit: **21/21 PASS** (no Oboe/native libopus; AudioTrack/MediaCodec retained; Wi-Fi/Hotspot relay retained).
- Audio Share protected-source lock: **PASS** (235 protected baseline files, 98 translation-owned baseline files, 15 approved UI hashes).
- Kotlin pure-policy tests: **5 test programs PASS** (caption wire, direct peer policy/outbox, direct group manager, adaptive playout, translated-call PCM queue).
- Additional static source audits: **13/13 and 20/20 PASS**.

### Device tests still required

- Bluetooth: one Host + four Receivers, multiple OEMs, screen-off, reconnect and 60-minute stream.
- Wi-Fi: one Host + ten Receivers, relay hop, AP client isolation, weak signal and relay disconnect.
- Mobile Hotspot: one Host + eight Receivers, hotspot changes and network recovery.
- Live Translation: Tamil/Sinhala/English, background noise, 40 ms output packetization, Receiver PCM/TTS fallback, Gemini disconnect and 60-minute session.
- WAVE Calls: two-way translated call over same Wi-Fi, cross-network, TURN, background incoming notification and 60-minute call.

### Release blockers not solved by source-only work

- Flutter/Android SDK build and signed release APK.
- Real-device latency, clarity, buffering, battery and thermal measurements.
- Gemini Live session resumption/GoAway recovery.
- Production TURN deployment and credentials.
- FCM project configuration and trusted backend sender.
- Offline Receiver translation delivery and iOS/Web clients.

Do not use a source audit PASS as evidence of a device-level latency or reliability PASS.
