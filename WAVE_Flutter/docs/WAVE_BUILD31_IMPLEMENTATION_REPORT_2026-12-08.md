# WAVE 6.3.7+31 — Build 30 Post-Test Implementation Report

**Baseline:** `WAVE_6.3.7+30_Source_Only.zip`  
**Candidate:** `6.3.7+31`  
**Source of requirements:** `reference/WAVE_Build30_Post_Test_Defect_Report_and_Developer_Work_Order.pdf`  
**Date:** 08 December 2026  
**Status:** Source changes implemented; physical-device and production acceptance remain open.

## 1. Core acceptance rule

A problem on one receiver or one device-local audio route must not degrade another receiver. Each receiver must own its own network recovery, playout target, output-route handling and playback health. Translation generation remains shared per unique target language; receiver count must not multiply AI usage or Host billing.

## 2. Build 30 baseline recorded in the supplied report

- Flutter tests: 102 passed.
- Flutter analyzer: passed.
- Android debug build: passed, `6.3.7+30`.
- Translation gateway tests: 133 passed.
- WAVE Calls gateway tests: 28 passed.
- Static source audits: 14/27 passed.
- Physical-device and production acceptance: pending.
- Smart Relay SQL migration, Edge Function and Translation Gateway deployment: pending.
- No ADB-connected physical devices were available during the recorded Build 30 validation.

## 3. Build 31 source changes

### WP-01 — Receiver-isolated adaptive playout

- Wi-Fi/Hotspot direct Host fan-out now stamps each direct peer's packet with that peer's own adaptive `playoutDelayMs`.
- The shared `targetDelayMs` is no longer derived from the slowest receiver and is not used as the adaptive target for every direct receiver.
- Bluetooth Host-direct fan-out now stamps each verified peer's packet with that peer's own delay instead of a group maximum.
- One capture and one encoded payload are retained; Bluetooth receiver-to-receiver forwarding remains prohibited.
- **Limitation:** the existing LAN relay wire packet does not carry a source-timeline mode bit. A relay forwards the already scheduled upstream packet unchanged to its downstream children. Full per-child adaptive timestamp rewriting needs a protocol-versioned change and mixed-version acceptance; this candidate deliberately avoids a risky packet-format break.

### WP-02 — Audio route lifecycle

- `AudioPipeline` observes Android input and output device additions/removals.
- Output-route changes re-prime only the local AudioTrack.
- Microphone input-route changes reopen only the local AudioRecord when the source is the microphone.
- The room, transport, membership, other receivers and Host billing are not restarted by this local recovery path.
- Translated WAVE Calls AudioTrack observes route changes and clears any preferred-device pin so Android can select the current route.
- Host Media3 service observes output-route changes for diagnostics while leaving route hand-off to Media3/Android; it does not seek or restart the shared media timeline.
- **Pending:** physical speaker/wired/Bluetooth route matrix and route-specific presentation-latency calibration.

### WP-03 — Wi-Fi/public Wi-Fi stability

- LAN discovery now emits an actionable diagnostic hint when no local peer is discovered after the join wait: the network may block device-to-device traffic/AP client isolation; use a private Wi-Fi or Host Hotspot.
- Existing selected transport is preserved; this does not silently switch the room to Bluetooth.
- **Pending:** real public-Wi-Fi peer-isolation acceptance across routers/carriers. A source-level hint cannot prove that a particular AP blocks peer traffic.

### WP-04 — Bluetooth direct-only stability

- Per-peer adaptive delay is used in Host-direct Bluetooth packet fan-out.
- First-audio watchdog re-primes the local receiver clock/playout path with a bounded maximum of three attempts before reporting the remaining no-audio state through diagnostics.
- Bluetooth capacity remains four direct Receivers; no Bluetooth mesh forwarding is introduced.
- **Pending:** 1–4 phone acceptance, 30–40 second pause reproduction, Wi-Fi radio toggle and 30-minute soak.

### WP-05 — Hotspot stability

- Hotspot uses the same LAN per-peer target and local route-recovery path.
- Host/Receiver Bluetooth earbud events do not request a transport switch.
- **Pending:** 1–8 Receiver physical acceptance, Host earbud 30–60 second soak and cross-receiver isolation.

### WP-06 — Music/Video continuity and lip-sync

- Existing Media3 and AudioTrack engines are preserved.
- Media3 PCM tap remains a bounded non-blocking producer/worker pipeline.
- Queue age, peak depth, processed buffers, stale drops and source drops are now measured.
- Source blocks older than 180 ms are discarded and the resampler partial state is reset so the stream returns to live media rather than playing a long stale backlog.
- Existing media epoch/seek reset behavior is retained.
- **Pending:** measured video/audio skew, route-specific delay and 30-minute movie playback on built-in, wired and Bluetooth routes. No lip-sync pass is claimed without phones and measurements.

### WP-07 — Live Translation voice continuity

- PCM future-feed backlog remains bounded to eight 40 ms frames (320 ms).
- Queue overflow and stale frames older than 280 ms now cause an explicit receiver-local caption/TTS fallback rather than silently skipping new audio frames or replaying stale speech.
- Added first-audio health state and a mid-stream starvation watchdog that triggers only when captions are still arriving but PCM has stalled.
- Fallback retains only captions newer than the last successful PCM frame to avoid repeating speech already heard.
- One provider stream per unique target language and existing Host-paid billing remain unchanged.
- **Pending:** real-device continuous speech, multilingual TTS availability and Smart Relay production recovery.

### WP-08 — Chat-style captions

- Gemini Live now emits a `caption_end` turn boundary.
- Translation Gateway flushes any final partial PCM tail before the caption boundary.
- Live Translation commits complete in-session caption messages into separate transcript items; the 80-item rolling removal and 1,600-character caption truncation are removed.
- WAVE Calls receives caption turn boundaries and renders separate scrollable chat bubbles; the 400-character rolling truncation is removed.
- Transcript remains in-memory/in-session only. No permanent recording, export or searchable history was added.

### WP-09 — WAVE Calls translated audio

- Call gateway forwards target-language metadata and explicit caption turn boundaries.
- Call client now has a first-audio health gate, a mid-call PCM starvation watchdog and a local Flutter TTS fallback when captions continue but translated PCM does not arrive.
- Fallback stops the native PCM path to avoid double playback; later PCM is ignored for that degraded stream.
- Call AudioTrack route changes are surfaced in diagnostics.
- **Pending:** caller-to-callee and callee-to-caller acoustic acceptance on real phones, including earbuds and TTS language availability.

### WP-10 — Session end, leave and reconnect

- Host UI now distinguishes **Leave for me** from **End for everyone**.
- Leave for me marks the Host membership reconnecting, persists `host_offline_until` in the room row, closes the Host socket locally and gives the Host a durable 30-second rejoin window. No Host transfer is performed.
- Host rejoin restores the same room coordinator and notifies connected Receivers with `host_resumed`.
- If the Host does not return within 30 seconds, the gateway expires the room and closes the durable room status.
- End for everyone closes the database room, calls a private gateway endpoint when configured, broadcasts `room_ended`, closes all sockets and stops provider/coordinator resources.
- The gateway verification loop remains a fallback if the private callback is not configured or temporarily unavailable.
- Receiver Leave removes only that Receiver. Repeated close is idempotent at the Edge Function boundary.
- Added migration `20261208093000_wave_translation_host_rejoin_window.sql` for the durable `host_offline_until` deadline. The Edge Function and Gateway Authorizer use it to deny new Receiver joins while the Host is away and reject Host rejoin after expiry, including after a gateway restart.
- **Deployment required:** apply the new migration, configure the same random `WAVE_TRANSLATION_GATEWAY_ADMIN_SECRET` in the Translation Gateway and Supabase Edge Function, and set `WAVE_TRANSLATION_GATEWAY_ADMIN_URL` in the Edge Function environment. Do not commit the secret.

## 4. Preserved product and architecture locks

- Wi-Fi: up to 10 Receivers; Host Hotspot: up to 8; Bluetooth: up to 4 direct Receivers, subject to device qualification.
- Bluetooth remains Host-direct only; no Bluetooth Receiver-to-Receiver relay or multi-hop.
- Existing Wi-Fi/Hotspot local relay topology is retained; Live Translation Smart Relay remains one authorized Wi-Fi/Hotspot hop only.
- Transport selection remains independent from local speaker/wired/Bluetooth output routing.
- No silent radio toggles or transport switching.
- Shared translation provider stream per unique target language; Host-paid group billing and existing credit settlement preserved.
- Existing Media3 player and AudioTrack engine preserved.
- WAVE Calls remain one-to-one; no Group Calls.
- Existing sign-in, room proof, Host approval, consent, encryption, membership and gateway authorization remain in place.
- FUT-01 fully on-device/offline ASR → translation → TTS remains future R&D.
- FUT-02 Receiver talk requests with Host authorization remain future/V2; One-to-Many V1 remains Host-speaks / Receivers-listen-only.

## 5. Verification run

| Check | Result |
|---|---:|
| Build 31 post-test source audit | 28/28 PASS |
| Translation Gateway pytest | 140 PASS |
| WAVE Calls Gateway pytest | 29 PASS |
| Python compileall for gateway/tools | PASS |
| Supabase Edge Function TypeScript syntax transpilation | PASS (Deno runtime/type-check and deployment still pending) |
| Audio Share hard-lock audit | PASS (225 protected, 98 translation-owned, 35 approved UI hashes) |
| Kotlin/JVM policy tests | PASS (caption wire, direct peer policy/queues, group rebalance, adaptive playout, LAN quality, Media3 PCM and sink ownership) |
| Flutter analyze / Flutter tests | NOT RUN — Flutter/Dart SDK unavailable in packaging environment |
| Android debug APK build | NOT RUN — Flutter/Android SDK/Gradle unavailable |
| ADB / physical phone acceptance | PENDING — no device connected |
| Supabase Edge Function / SQL / gateway deployment | NOT RUN |
| Acoustic latency / receiver skew / lip-sync | PENDING — requires physical measurement |

## 6. Definition of Done boundary

Build 31 is a source candidate, not a physically accepted release. A defect must not be marked fully PASS until source regression tests and the physical-device acceptance matrix in the supplied 10-page work order both pass. In particular, receiver isolation, external earbud route recovery, 1–10 Wi-Fi, 1–8 Hotspot, 1–4 direct Bluetooth, translated call audio in both directions, movie lip-sync and 30-minute soaks remain open until measured.
