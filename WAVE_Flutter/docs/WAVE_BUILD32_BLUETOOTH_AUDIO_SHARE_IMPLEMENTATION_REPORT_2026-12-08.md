# WAVE 6.3.7+32 — Bluetooth Audio Share / Four-Phone Implementation Report

**Baseline:** Uploaded `WAVE_Final(1).zip`, Build 6.3.7+31  
**Candidate:** WAVE 6.3.7+32  
**Target:** Four total phones — one Host + three direct Receivers  
**Scope:** Audio Share only (Bluetooth primary fix; Wi-Fi/Hotspot regression protection)  
**Status:** Source candidate. Physical-device acceptance and Android APK build are pending.

## 1. User-reported defect and acceptance objective

The Host and first two Bluetooth Receivers play correctly. When the third Receiver joins, that Receiver starts audio briefly, then becomes silent and reconnects. The latest user test reports that Wi-Fi and Hotspot Audio Share no longer have the previously reported buffering/latency issues and must remain unchanged.

The Build 32 objective is to improve the Host + three Receiver Bluetooth path without rewriting the existing engine, while preserving Wi-Fi/Hotspot source paths.

## 2. Baseline source findings

Build 31 already contains:

- Four Host-owned RFCOMM listener slots and Host-direct topology.
- One independent socket reader/writer and bounded outbox per Receiver.
- One shared Host capture pipeline.
- 16 kHz, mono, PCM16, 20 ms frames (640 bytes each).
- Per-Receiver playout delay and bounded stale-frame handling.
- An optional Android MediaCodec Opus path, disabled by default.
- Per-Receiver queue/drop and playback diagnostics.

Therefore Build 32 does not add a second Bluetooth engine, a new relay topology, or duplicate capture pipelines. The observed third-Receiver failure cannot be proven from source alone; the actual failing device's RFCOMM and AudioTrack diagnostics are needed to distinguish radio throughput, writer stalls, packet loss and local playback failure.

## 3. Build 32 changes

### BT-4PHONE-01 — Adaptive Bluetooth codec selection

- The Host probes its local 48 kbit/s Opus encoder once when a Bluetooth session starts. LAN/Hotspot keeps the shared codec default of 32 kbit/s if its optional Opus mode is used.
- Each Receiver probes its local Opus decoder once when a Bluetooth session starts.
- A Receiver advertises its decoder capability using a marked PING timestamp. The marker quantizes the timestamp by less than 1.05 ms and does not add a new packet kind or alter the Wi-Fi/Hotspot packet path.
- The Host selects Opus automatically only when at least three direct Receivers are verified, the Host encoder is ready, and every active Receiver has positively advertised decoder support.
- One- and two-Receiver Bluetooth sessions remain PCM by default, preserving the already-working path.
- If a Receiver is legacy/unsupported, or any codec is unavailable, the Host stays on PCM.
- The Receiver keeps its pre-probed decoder for the first Host frame and recreates it only when an existing Host stream changes. Five consecutive Opus encode/decode failures trigger a safe PCM fallback. Existing queued frames drain in FIFO order because each frame carries its codec identifier; only the Receiver that reports decoder loss has its own unsent Opus backlog cleared. Healthy Receivers are not flushed and sockets/room membership are not restarted.
- The existing per-frame codec identifier is used so receivers can decode PCM and Opus frames safely during transition.

### BT-4PHONE-02 — RFCOMM writer efficiency and observability

- Each peer writer now combines the length prefix and encrypted packet into one framed byte array and sends it in one socket write.
- The dedicated peer writer uses Android audio scheduling priority.
- Per-peer writer packet/byte totals, slow-write count, maximum write duration and last-successful-write age are exposed in native diagnostics.
- Per-peer Opus decoder capability is exposed in the peer state.

### BT-4PHONE-03 — Existing topology and fallback preserved

- Bluetooth remains Host-direct only; no Receiver-to-Receiver forwarding or relay is introduced.
- Existing independent queues, socket ownership, playout policy and AudioTrack engine remain.
- PCM remains the safe compatibility fallback.
- `LanEngine.kt`, `LanRuntime.kt`, `LanQualityPolicy.kt`, `LanPlaybackTimeline.kt`, Live Translation, WAVE Calls and UI source are unchanged in this candidate. The shared PING/PONG framing remains unchanged; only additive Bluetooth capability helpers are added.

## 4. Expected Bluetooth data-rate reduction

At the current 16 kHz mono PCM16 format, the raw audio payload is approximately 256 kbit/s per Receiver before transport/encryption overhead. Three independent Receivers therefore require approximately 768 kbit/s of aggregate raw payload.

When all devices support the Bluetooth-specific 48 kbit/s Opus encoder/decoder, the compressed payload is approximately 48 kbit/s per Receiver (about 144 kbit/s aggregate before overhead). This is a theoretical payload comparison, not a measured radio-throughput result or a guarantee of sound quality on every Android codec implementation.

If any Receiver cannot decode Opus, Build 32 deliberately falls back to PCM rather than sending a codec that would produce silence.

## 5. Source-level verification

Build 32 adds:

- `BluetoothCodecPolicyTest.kt` — verifies the three-Receiver threshold and encoder/decoder compatibility gate.
- `MeshProtocolCodecCapabilityTest.kt` — verifies capability markers and timestamp recovery.
- `verify_build32_bluetooth_audio.py` — checks the codec policy, PCM fallback, diagnostics, direct-only topology, per-peer playout and unchanged LAN engine hash.

The complete source-check runner is `../RUN_WAVE_BUILD32_SOURCE_CHECKS.sh`.

## 6. Build 32 source-check results

The Build 32 source-check runner completed successfully in this packaging environment:

- Translation Gateway pytest: **140 passed**.
- WAVE Calls Gateway pytest: **29 passed**.
- Build 31/32 post-test source audit: **28/28 passed**.
- Build 32 Bluetooth Audio Share audit: **20/20 passed**.
- Direct-only Bluetooth audit: **21 checks passed**.
- V6 source audit: **20 checks passed**.
- UIUX source audit: **9 checks passed**.
- WAVE final source audit: **28 checks passed**.
- Audio Share hard-lock verification: **passed** (225 protected files and 35 approved UI hashes matched).
- Kotlin policy/wire tests: TranslationCaptionWire, DirectPeerPolicy/Outbox, DirectGroupManager, AdaptivePlayoutPolicy, CallPcmQueuePolicy, LanQualityPolicy, BluetoothCodecPolicy and MeshProtocolCodecCapability all passed.

Full console output is included as `BUILD32_SOURCE_CHECKS.log` at the archive root. These are source, policy and gateway checks; they do not prove Android MediaCodec compatibility or physical radio performance.

## 7. Physical acceptance still required

The following are not verified by source tests:

- Host + three Receivers over Bluetooth for 30 minutes.
- Actual Opus availability and stable MediaCodec output on all four phone models.
- Third-Receiver first-audio time, disconnect/reconnect behaviour and audio clarity.
- P50/P95/P99 source-to-speaker latency and Receiver-to-Receiver skew.
- Music/video continuity and lip-sync.
- Screen lock/background operation, output-route changes and external Bluetooth earbuds.
- Battery/thermal behaviour.
- Wi-Fi and Hotspot four-phone regression.

The source candidate must not be marked PASS until the physical acceptance matrix is completed. No zero-latency or zero-buffering guarantee is made.

## 8. Build environment limitation

This packaging environment has Java and Kotlin/JVM available, but Flutter/Dart SDK, Android SDK/`android.jar`, Gradle Android dependencies and ADB are not available. Therefore:

- Pure Kotlin policy/wire tests can run here.
- Python source audits and gateway regression tests can run here.
- Flutter `pub get`, `analyze`, `test`, Android APK build/install and physical-device tests cannot be completed here.

No APK is included. Use `RUN_WAVE_BUILD32_FINAL_CHECKS.sh` or `.bat` on a configured development machine to build the debug APK, then install the same Build 32 package on all four phones.

## 9. Release decision

**Build 32 is a source candidate, not a physically accepted release.** It adds a capability-gated Bluetooth Opus path intended to reduce three-Receiver radio load while retaining PCM compatibility and per-peer diagnostics. The third-Receiver issue is considered resolved only after the four-phone physical matrix passes.
