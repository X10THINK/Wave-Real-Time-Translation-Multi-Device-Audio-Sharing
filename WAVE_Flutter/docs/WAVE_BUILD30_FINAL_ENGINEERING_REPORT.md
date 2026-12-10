# WAVE Build 30 final engineering report

## Implementation scope

The supplied Build 29 archive was the baseline. Changes targeted the native receiver watchdogs, call/room audio ownership, Live Translation gateway and local forwarding, and regression verification. FIX-014 is unused in the supplied issue register.

## Issues and evidence

| Item | Issue | Implementation | Acceptance |
|---|---|---|---|
| FIX-001 / 007 | Bluetooth receiver stability | Preserved four direct RFCOMM slots, per-peer bounded outboxes and adaptive buffering. Re-prime after a sustained media gap. | Physical 1–4 receiver stability pending. |
| FIX-002 | Wi-Fi 10 receivers | Kept LAN limits and relay topology. Reset the receiver clock/timeline after a sustained stall. | Peer isolation, 10 receivers and soak pending. |
| FIX-003 / 009 | Hotspot silence and capacity | Re-prime within the same LAN room after prior audio stalls. Kept 8-receiver limit and parent recovery. | 1–8 receivers, repeat 1–2 minute failure and soak pending. |
| FIX-004 / 013 | QR, join and membership | Retained room-local QR dialogs and same-row rejoin. Gateway authorization and fan-out exclude disconnected members. | QR widget regression passed. Edge/SQL rollout and three real rejoin cycles pending. |
| FIX-005 | Wi-Fi/Hotspot coexistence with Bluetooth | Audited existing Host listener retry and receiver reconnect. No Android radio is enabled automatically. | Switch radios on each role to classify the phone combination. |
| FIX-006 | Headphone/speaker output delay | Retained AudioTrack presentation-time and output-route diagnostics. Compensation requires comparison measurements by route. | Actual route delay and compensation pending measurement. |
| FIX-008 | Silent but connected | Added packet-age diagnostic and once-per-gap clock/queue recovery alongside bounded AudioTrack recovery. | Physical background, lock-screen and 30-minute soak pending. |
| FIX-010 | Bluetooth discovery and pairing | Re-audited Build 29 callback order, native confirmation and cleanup handlers. | First bond, denial, cancel, timeouts and reconnect pending on devices. |
| FIX-011 | Bluetooth one-to-one buffering | Kept the adaptive starting target and bounded partial writes. Re-prime on a sustained packet stall. | Repeat controlled 1:1 route and buffer tests pending. |
| FIX-012 / 015 | Captions and PCM recovery | Bounded pending live PCM work. Retained one native player recovery attempt and single caption TTS fallback. A new speech epoch can restore PCM. | Flutter and gateway tests passed. Audible Android and fallback transitions pending. |
| ARCH-001 | Smart Relay runtime | Implemented authenticated short-lived LAN leases and encrypted single-hop packet forwarding for same-language Broadcast receivers. Direct cloud is primary. | Policy and grant tests passed. Gateway/SQL deployment and physical relay/range acceptance pending. |
| FIX-016 | Option A call/room hold | Confirmation and native hold precede call start/accept. Room identity stays live. Only the user can resume. Translation capture needs fresh consent. | Flutter hold/resume and Kotlin state tests passed. Lock-screen, exclusive audio and process recreation acceptance pending. |

## Relay range and authorization

When a listener moves away from a relay, direct cloud remains available anywhere both ends have internet and a valid room session. Local fallback requires usable Wi-Fi or hotspot coverage and an online same-language donor. With neither path, no new speech arrives. A lease expires at the end of its 30-second slot, so a receiver that has lost internet can borrow the LAN path only for the remaining lease time on this implementation. No distance, interruption or delay guarantee was measured.

Gateway authentication issues a same-room, stream and language grant after membership verification. AES-GCM protects local packets. The receiver consumes only fresh frames and deduplicates them on the same sequence timeline as direct delivery. Relay requests never start a provider job or charge credits. Deploy the Build 29 room integrity migration, the Build 30 relay transport migration, the room-access function and the updated Translation gateway together.

## Active room handling

A held room remains in the original native service during a call. The app restores a finished hold that survived Activity recreation. A killed Android process also loses its in-memory room engine. Process-death continuity was not verified. When Android capture approval is required again, the host selects the capture source after tapping Resume. The host microphone never restarts as part of Resume.

## Verification

- **Flutter dependencies.** PASS. Offline lockfile resolution.
- **Flutter tests.** PASS. 102 tests.
- **Flutter analyzer.** PASS. No issues found.
- **Android debug build.** PASS. Debug-signed, version 6.3.7+30, com.x10think.wave, ARM64/ARMv7/x86-64.
- **Kotlin/JVM policy programs.** PASS. 17 programs, including room hold.
- **Translation and Calls gateways.** PASS. 133 translation and 28 Calls tests.
- **Static source audits.** 14/27 passed. Same pass/fail set as the input.
- **Android 12+ splash.** PASS. 14 static checks. Device presentation pending.
- **Bundled Windows runner.** Combined runner reached the original Python 3.7 missing-pytest failure. Equivalent checks ran individually with Python 3.13 and the installed Flutter/Gradle toolchain.
- **Android lint.** BLOCKED. mobile_scanner lint could not resolve paths across the C: and D: drives. Android debug assembly passed.
- **Production signing.** Debug signing verified. Production release signing was not configured.
- **Physical / production acceptance.** PENDING. No ADB devices. Updated Edge Function, migration and Translation gateway packaged for deployment.

The source checks below also failed on the exact Build 29 handoff.

- deep_regression_audit.py
- session_lifecycle_audit.py
- test_translation_integration_lock.py
- v5_regression_audit.py
- v63_1_bugs_txt_audit.py
- v63_translation_source_audit.py
- v7_bugfix_source_audit.py
- verify_b_auth_translation_gate.py
- verify_lt_20261124_source.py
- verify_translation_deep_fix.py
- verify_translation_integration_lock.py
- wave_6_3_2_source_audit.py
- wave_6_3_3_source_audit.py

## Device acceptance still pending

1. Use two Android phones with working internet to establish direct translation. Add two same-language Wi-Fi receivers, let both receive their leases, and remove WAN access from one phone while retaining Wi-Fi access. Verify only that receiver selects relay and that playback has no repeated fragments.
2. Restore the receiver WAN, physically move it beyond relay range and verify steady direct recovery. Repeat across Wi-Fi and hotspot, remove one donor, then revoke a receiver and verify playback ceases at lease expiry. Test room and language changes and full WAN loss.
3. On Bluetooth 1–4, Wi-Fi 1–10 and hotspot 1–8, compare built-in, wired and Bluetooth routes. Record P50/P95/P99 latency, skew, flash-to-beep timing, output underruns, queue age and recovery in a 30-minute run.
4. Try outgoing and incoming calls while holding each room role. Include Cancel/Decline, lock-screen Accept, call failure, background, user Resume, room-ID retention and no duplicate credit charges.

## File inventory

- Updated WAVE_Flutter/RUN_WAVE_BUILD30_FINAL_CHECKS.bat
- Updated WAVE_Flutter/android/app/src/main/kotlin/com/x10think/wave/AudioPipeline.kt
- Updated WAVE_Flutter/android/app/src/main/kotlin/com/x10think/wave/LanEngine.kt
- Updated WAVE_Flutter/android/app/src/main/kotlin/com/x10think/wave/MainActivity.kt
- Updated WAVE_Flutter/android/app/src/main/kotlin/com/x10think/wave/MeshEngine.kt
- Updated WAVE_Flutter/android/app/src/main/kotlin/com/x10think/wave/MeshForegroundService.kt
- Updated WAVE_Flutter/android/app/src/main/kotlin/com/x10think/wave/WaveMediaService.kt
- Updated WAVE_Flutter/docs/WAVE_AUDIO_SHARE_HARD_LOCK_20261205.json
- Updated WAVE_Flutter/lib/app.dart
- Updated WAVE_Flutter/lib/core/native/wave_native.dart
- Updated WAVE_Flutter/lib/features/translation_broadcast/group_media_controller.dart
- Updated WAVE_Flutter/lib/features/translation_broadcast/translation_group_room_screen.dart
- Updated WAVE_Flutter/lib/features/wave_call/wave_call_incoming_monitor.dart
- Updated WAVE_Flutter/lib/features/wave_call/wave_call_pages.dart
- Updated WAVE_Flutter/pubspec.lock
- Updated WAVE_Flutter/pubspec.yaml
- Updated WAVE_Flutter/supabase/functions/translation-room-access/index.ts
- Updated WAVE_Flutter/translation_gateway/gateway/group_media.py
- Updated WAVE_Flutter/translation_gateway/gateway/room_live_s2s.py
- Updated WAVE_Flutter/translation_gateway/gateway/test_call_translate_app.py
- Updated wave-calling-gateway/gateway/test_call_translate_app.py
- Added WAVE_Flutter/android/app/src/main/kotlin/com/x10think/wave/RoomCallHold.kt
- Added WAVE_Flutter/lib/features/wave_call/call_room_conflict.dart
- Added WAVE_Flutter/lib/features/translation_broadcast/smart_translation_relay.dart
- Added WAVE_Flutter/test/call_room_conflict_test.dart
- Added WAVE_Flutter/test/smart_translation_relay_test.dart
- Added WAVE_Flutter/tools/RoomCallHoldTest.kt
- Added WAVE_Flutter/supabase/migrations/20261208000000_translation_relay_transport.sql
- Added WAVE_Flutter/translation_gateway/gateway/test_relay_grants.py
- Added WAVE_Flutter/docs/WAVE_BUILD30_FINAL_ENGINEERING_REPORT.md

## APK identity

SHA-256 8356d6a0083e4cf850edbe339e387653ef1fc6c4662cf0c23cf16e74390f655e

Size 248584696 bytes.
