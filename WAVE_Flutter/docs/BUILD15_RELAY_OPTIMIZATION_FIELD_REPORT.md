# WAVE 6.3.3 Build15 — Relay-only optimization (1–4 direct receivers)

## Baseline and scope

Source baseline: `WAVE_6_3_3_Build15_Relay_Only_Locked_Source.zip`, itself a byte-identical app-code copy of the user-supplied Build15 source plus lock verification scripts. The **175 original protected files remain unchanged**, including all Flutter UI, Media3, audio codec, LAN/Hotspot, gateway, QR interface, and `MainActivity.kt`.

Only these four allowlisted files were edited:

1. `android/app/src/main/kotlin/com/x10think/wave/MeshEngine.kt`
2. `android/app/src/main/kotlin/com/x10think/wave/RelayLinkPolicy.kt`
3. `tools/RelayLinkPolicyTest.kt`
4. `tools/relay_source_audit.py`

This report is a **new non-code document** and does not widen the protected-file allowlist.

## What changed and why

| Change | Intended benefit | Important limitation |
| --- | --- | --- |
| Existing 4 Bluetooth RFCOMM services retained; relay children allowed whenever an upstream parent is verified | Relay works with **1, 2, 3 or 4** direct Host receivers, without waiting for a full Host | Each phone still has a finite simultaneous RF link and Android hardware capacity; QR/approval interface is locked |
| Dedicated bounded FIFO queue for HELLO, ADMITTED, REMOTE_CONTROL and SYNC | Audio backlog cannot starve admission, Host pause or clock-sync | When an RF socket is blocked for long enough even priority control can be delayed; priority queue is finite |
| Audio age bound of 320 ms and 12-frame per-link queue | Prevents seconds of old queued PCM being played following congestion | Congested radio may drop frames; cannot promise zero buffering or same-time audio |
| HELLO enqueued before reader/writer threads start | Prevents ADMITTED racing ahead of the parent's HELLO | Does not certify over-the-air pairing success |
| Relay forwards original encoded audio before local decoding, and only toward verified children | Less relay CPU work on the forwarding critical path; no backward flood | Non-Opus PCM still has high bandwidth; codec negotiation remains protected |
| Clock requests go to one parent, replies follow a per-request child return route | Less control traffic in a multi-branch relay tree, faster chance to synchronize | Different phones' audio output hardware latency still needs measurement |
| PING rate reduced to ~3 seconds, replies best-effort | Less unnecessary radio traffic | Heartbeat remains 35 sec + join grace; not a guarantee against RF interference |
| Auto-reconnect exponential backoff with deterministic small jitter | Avoids simultaneous repeated SDP attempts affecting existing audio links | At higher failure counts, reconnect may take longer by design |
| Seek/stream reset clears queued outgoing Bluetooth audio at Host and relay | Limits pre-seek PCM leakage behind a reset command | Cannot change Android Media3 decoder timing, which is in locked files |
| One-line relay log append compatibility adjustment | Allows relay Kotlin source to type-check with the available Kotlin/JVM compiler | Not an Android APK build |

Opus is intentionally **not forced on**: the current per-device Opus encoder/decoder path has no negotiated compatibility contract and is in locked code. Enabling it automatically could make some listeners silent. Achieving consistently lower RF payload needs codec compatibility work and potentially a narrow lock exception, which has **not** been granted.

## Required real-phone verification (NOT executed here)

Use **the same newly compiled APK on every phone**, use earbuds or an external recording setup for latency measurements, and record Bluetooth radio state and phone models:

| Test | Setup | Pass criterion (target, not observed result) |
| --- | --- | --- |
| 1-direct relay | A Host → B Receiver → C Relay-joined Receiver | B keeps listening, C receives real audio; no A–B disconnect on C join |
| 2-direct relay | A → B,C then B → D | C unaffected when D joins; B forwards D in parallel |
| 3-direct relay | A → B,C,D; B → E | A's existing links remain and B forwards E without requiring a fourth direct peer |
| 4-direct relay | A → B,C,D,E; C → F | Both 4 direct links and relayed F remain stable when supported |
| Multi-hop | A → B → C → D | No routing loop or duplicate playback, clock sync can reach D |
| Wi-Fi coexistence | Bluetooth session playing, then toggle Wi-Fi on Host or Receiver | Observe underruns/drops; no avoidable software-induced socket teardown |
| Media seek | Shared music/movie, seek ±10 seconds repeatedly | Host and relayed listeners rejoin current stream epoch; no old PCM replay |
| Join/leave stress | Repeatedly add, drop, reconnect child during a 10-min stream | Existing peer links stay up; new join does not require manual restarting |

Recommended log fields to collect: per-peer pending audio/control queue, audio drops, control drops, RTT, receiver clock offset, decoded frames, underruns, and last disconnection reason. Compare Build15 baseline and this patch on the same exact phones and same 2.4/5 GHz network setting. External Wi-Fi interference and the practical 4-device RF capacity are hardware-dependent.

## Verification instructions

```
python tools/verify_nonrelay_lock.py
python tools/test_nonrelay_lock.py
python tools/relay_source_audit.py
kotlinc android/app/src/main/kotlin/com/x10think/wave/RelayLinkPolicy.kt tools/RelayLinkPolicyTest.kt -include-runtime -d relay_policy_test.jar
java -jar relay_policy_test.jar
```

The optional Kotlin/JVM compile check for `MeshEngine.kt` used **temporary Android and app-dependency stubs outside this archive**. It is a source type-check, **not** a Flutter/Gradle APK build or a hardware test. No confirmed 4-Receiver simultaneous audio, no latency measurement and no verified Bluetooth multi-hop playback are claimed.
