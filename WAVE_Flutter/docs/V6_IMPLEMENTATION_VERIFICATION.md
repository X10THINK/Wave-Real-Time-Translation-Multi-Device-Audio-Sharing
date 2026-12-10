# Wave V6 — Evidence and Remaining Release Blockers

**Build status (2026-11-16): SOURCE ZIP ONLY. No Flutter build, Android Gradle build, installation, or phone measurement in this runtime.** Existing SDK is not available in the working environment.

## Implemented code in V6

| Area | What changed | Verification here |
|---|---|---|
| Audio Share navigation | V3.1 source selection only after Lobby/Live, direct method tiles, no mandatory Network Setup for Audio Share | 18 code assertions |
| Live Translation | Existing flow retained, Azure omitted | Code assertions |
| Receiver local controls | Local gain/mute/pause/play and reset-to-current-timeline on resume | Native source audit, no phone playback proof |
| Host per-peer commands | LAN group-authenticated RCMD propagated downstream via relay; Bluetooth direct verified peer only | Protocol framing tested, no radio proof |
| Security | WAVE4 existing AES-GCM envelope reused for controls and audio | Existing AES replay/wrong-key/tamper JVM tests |
| Host global stop | Stops media/capture while leaving network session active | Source checks, no Android integration test |
| Movie minimize | Media3 pause on page dispose and hidden/paused Android lifecycle | Source checks |
| Theater placement | Host sends speaker position, Receiver displays guide | Source checks; NOT surround DSP |
| Offline LAN preflight | Detect local IPv4; role-sensitive Wi-Fi/hotspot guidance | Source checks |
| App display name | Wave | Manifest checked |

## Tests executed

- `tools/source_audit.py` — 13 static assertions: PASS.
- `tools/session_lifecycle_audit.py` — 8 static assertions: PASS.
- `tools/deep_regression_audit.py` — 21 static assertions revised for capture-only mic permissions: PASS.
- `tools/v5_regression_audit.py` — 15 static assertions: PASS.
- `tools/relay_source_audit.py` — source assertions: PASS.
- `tools/v6_source_audit.py` — 18 static assertions: PASS.
- `ProtocolSelfTest.kt` — packet framing, timestamps, clock math, dedup: PASS.
- `WaveV4CoreTest.kt` — AES-GCM tamper/replay/wrong-key, election: PASS.
- `WaveV5MediaPcmTest.kt` — 16/24/44.1/48 kHz media conversion frames: PASS.
- `WaveV5UdpLoopbackTest.kt` — 100 local encrypted packets: PASS.
- `WaveV6ControlProtocolTest.kt` — play/pause/gain/speaker-role packet formats, reject invalid fields: PASS.
- AndroidManifest XML parsing: PASS.

**No claimed checks above are equivalent to Flutter Dart analysis, Kotlin Android compilation, multi-phone tests, latency or lip-sync measurement, battery/background OEM validation, or a security penetration test.**

## Unfinished core scope — DO NOT call production complete

1. Full Bluetooth self-forming mesh and reliable A→B→D operation on real hardware; V5.1 patch only controls suspected software timeouts.
2. Automatic Host election across all transports, safe session membership reconfiguration, and seamless Wi-Fi↔Hotspot↔Bluetooth network migration. Existing LAN fixed-voter election is a limited case.
3. Truly authenticated identities per device, per-device keys, delivery acknowledgements, revocation and key rotation. Group AES-GCM alone does not prevent an insider impersonating another sender.
4. 48k stereo/high fidelity Opus interoperability and adaptive jitter buffering across diverse Android audio devices. The current media source still streams 16k mono PCM by default.
5. Verified receiver-to-receiver playout alignment and Host movie video ↔ remote audio lip-sync. Current basic timestamp sync does not compensate Host video output.
6. Actual discrete multichannel theater audio, automated speaker calibration, LFE routing, downmix on speaker loss. V6 adds placement/assignment UI only.
7. Advanced Host→Receiver remote command acknowledgement and Bluetooth multi-hop forwarding of these controls (direct Bluetooth only in this build).
8. Reliable cross-process media resumption after OS kills; Android force-stop cannot be bypassed. Existing native Media3 handles normal UI navigation, not unconditional persistence.
9. Hotspot max-client estimation: Android does not provide a reliable universal maximum; V6 displays honest hardware-dependent guidance, not invented numeric limits.
10. Device-tested music/movie audio clarity, hotspot stability, Bluetooth delay, AirDrop-like pairing/nearby discovery, App-billing, Live Translation runtime. Azure intentionally excluded.
11. Pixel-exact latest redesigned UI: only V5.1 source plus UX V3.1 DOCX were available; separately redesigned screen files must be supplied for exact asset/component replacement.
12. Release APK compilation, real-device lab benchmarks, performance and security QA, crash reporting, release signing.

## Real-device acceptance (after a successful APK compile)

- A Host / B,C listeners on Wi-Fi: imported music and movie sound present; pause/resume B does not affect C; Host stops playback without ending room.
- A Host / B,C Bluetooth plus D→B: A→B must remain connected as D joins; B relays to D; log peer identities and packet drops.
- Host individual pause/gain command changes selected receiver only; when paused receiver forwards to downstream without interruption. Verify commands work over actual LAN routes; BT only directly connected peers.
- Host video visible: receiver audio timing relative to video measured; video minimized must pause video/audio but session remain.
- Theater positioning: Host sends FL/FR etc; chosen receiver displays correct placement, but audio is not yet channel-separated.
- Background: screen off music continues on supported Android devices; force-stop/permission denial clearly handled.

## Notes on source provenance

V6 was derived from the exact mounted `WAVE_V5_1_Bluetooth_Relay_Link_Stability_No_Azure_Source.zip` and aligned with user supplied Audio Share UX V3.1/updated Goals 01–06. There was no newer uploaded Flutter UI ZIP or user-supplied redesigned screen source in this session.
