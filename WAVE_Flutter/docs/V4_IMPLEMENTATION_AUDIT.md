# WAVE V4 — Engineering Audit (2026-11-14)

## Changes present in source

- `SecureEnvelope.kt`: 32-byte random session key (transported by full invitation) and per-packet AES-GCM nonce + room AAD, fixed cap, replay cache. Tested with wrong key, tamper, replay and wrong room.
- `MeshEngine.kt`: authenticated encrypted RFCOMM frames, identity via secret possession, retry of previously verified/selected physical peers, Opus opt-in.
- `LanEngine.kt`: AES-GCM encrypted UDP (except public ANN discovery), fixed 3-member voting view, vote requests, majority and Host announce, follower rejoin; measured clock RTT/playout counters, quality hints, IP-change detection.
- `LeaderElection.kt`: pure-JVM synchronized term/ballot implementation, no more than one vote per member/term in memory. Nonvoter followers track elected Host but cannot vote. **No persistent per-member vote recording across process death**; current persistence only tracks current term.
- `OpusFrameCodec.kt`: Android `MediaCodec` optional encode/decode at 16 kHz mono (runtime-probed). PCM fallback on encode failure. No end-to-end feature negotiation; decoder output rates may differ; NOT ready for production.
- `WaveMediaService.kt`: Android Media3 ExoPlayer + MediaSessionService and embedded Flutter PlatformView, video only Host, audio capture via user-allowed MediaProjection path; playback independent from one Flutter route.
- `MainActivity.kt` and `MeshForegroundService.kt`: secure invitation checks, media commands, Mic/MediaProjection service permission upgrades, notification Stop cleanup, player stop with session.
- Flutter: secure QR/copy join, native role state, LAN election indicator, media player, optional Opus toggle, original-audio-only translation UI without false translation results.

## Verified here

- `kotlinc` compile + JVM execution of `SecureEnvelope.kt`, `LeaderElection.kt`, `MeshProtocol.kt` with `WaveV4CoreTest.kt`: PASS.
- `kotlinc` protocol self-test: PASS.
- `python tools/source_audit.py`: 13 of 13 PASS (source-text checks).
- `python tools/session_lifecycle_audit.py`: 8 of 8 PASS (source-text checks).
- `python tools/deep_regression_audit.py`: 21 of 21 PASS (source-text checks).
- ZIP archive integrity: verify on packaging.

**Not verified:** Flutter analyzer, Flutter widget tests, Android Gradle compile, Kotlin Android types/dependencies, Android 10–16 foreground restrictions, Media3 rendering, Opus codec, real phone audio, sync, multi-hop, background survivability, security attack resistance, Azure service. Android SDK and Flutter not installed in build environment.

## Critical risks remaining

1. **Host election cannot be considered production consensus.** Fixed voter view (3 voters) only, group PSK identity, no durable vote journaling or joint membership changes, partitions may leave subgroups unable to elect. An offline source cannot transfer its microphone/movie file to another Host. Nonvoter listeners can follow a leader announced by a voter; authentication remains group-wide.
2. **Bluetooth mesh:** RFCOMM actual connection topology is constrained by OEM/OS limits and pairing. No automatic scan of strangers, no seamless arbitrarily deep/branching mesh, and no RF range extension without a real next-hop link. Queue bounds and retry are improvements, NOT fully self-healing routing.
3. **Cross-transport:** no automatic migration between Bluetooth↔Wi-Fi↔Hotspot. LAN/IP-change recovery is only a preliminary same-transport mechanism.
4. **Crypto:** QR secret holders can impersonate each other; no user/device certificate, key rotation, revocation, forward secrecy, or security audit. Public ANN packets remain unencrypted and may be spoofed to cause denial/misrouting; audio/control after invitation use group AES-GCM.
5. **Codec:** Opus is experimental and OFF by default; PCM traffic can congest Bluetooth. Codec negotiation/decoder compatibility and packet-loss concealment should be completed.
6. **AV sync:** host video and local sound are rendered by the same player while receivers hear buffered audio later. Automatic compensation of the host's video clock against estimated receiver playout offset remains unimplemented; cannot claim movie lip-sync.
7. **Android process:** Media3 service can continue while Activity leaves and app is backgrounded; a user force-stop ends it. OS process death may end MediaProjection permission, networking and playback; no automatic transparent reconstruction. This is an OS restriction, not a missing switch.
8. **Azure:** SDK not connected; user did not provide key/region or a secure token issuer. Translation, captions and translated voice are unavailable. No fake outputs.

## Before any release

Run Android APK build (`BUILD_WAVE_APK.bat`) and resolve compile failures if any. On at least 4 Android phones: verify Bluetooth secure invite, LAN 3-voter election, source changes, outage recovery, Opus interop and background notification. Add per-device authorization, harden encryption/membership, complete transport migration, implement video-clock compensation, and conduct physical latency/quality measurements. Translation requires a separately secured provider integration and real service credentials.
