# WAVE 6.3.7+29 — Second-Round Source Fix & Verification Report

**Baseline source:** `WAVE_6.3.7+28_Source.zip`  
**Review source:** `WAVE_6.3.7+28_Second_Round_Error_and_Source_Audit.pdf`  
**New source candidate:** `6.3.7+29`  
**Date:** 08 December 2026  
**Status:** Source changes applied; full Flutter/Android build and physical acceptance blocked in this environment. **Not a release certification.**

## 1. Baseline integrity and APK finding

The uploaded source ZIP SHA-256 matches the SHA-256 printed in the supplied 18-page review PDF:

`66ce00c68e8b9599a5818ccf742e0cf646f8a95df106fbb59911d14a0345baa9`

The ZIP contains 414 entries and passes ZIP integrity validation. It contains **no `.apk` file**. The PDF records a Build 28 debug APK SHA-256 of `7efc1b6f221ae34c2bccd51b13a9c7fdfb0ca64840e882ba108c31016a6ce334`, but the APK binary itself is not present in the uploaded archive or the available working files. Therefore it cannot be extracted, installed, re-signed, or copied into the new ZIP.

The working environment also has no Flutter SDK, Dart SDK, Android SDK, Gradle executable or ADB device. The source version is advanced to `6.3.7+29`, and Windows/Linux build scripts are included, but a Build 29 APK has **not** been produced here. No placeholder APK is included.

## 2. Second-round issue status

The review's issue descriptions and acceptance criteria are preserved. Source implementation status is kept separate from runtime/device acceptance.

| PDF issue | Source work in this update | Current status / evidence still required |
|---|---|---|
| Previous FIX-001 — Bluetooth 4 | Preserved the 4-direct-receiver architecture, per-peer queues and direct-only lock. Host source stop now broadcasts an intentional pause to receivers. | **PARTIAL.** 1–4 receiver music/video, Wi-Fi/Hotspot coexistence and external-Bluetooth route tests remain unrun. |
| Previous FIX-002 — Wi-Fi 10 | Preserved 10-receiver LAN capacity. Host source stop now broadcasts pause instead of leaving receivers waiting as if playback were live. | **PARTIAL.** 1–10 receiver tests, peer-isolation behavior, video stability and 30-minute soak remain unrun. |
| Previous FIX-003 — Hotspot 8 | Preserved 8-receiver Hotspot capacity. Host source stop now broadcasts pause. | **PARTIAL.** Hotspot 1–8 stability, silent-session recovery and external-Bluetooth measurements remain unrun. |
| Previous FIX-004 — QR/session | Build 28's room-navigator QR close/Back/reopen behavior and its widget regression test are retained. | **PARTIAL.** Real secure Receiver join, Gateway connection and reconnect still need device/backend verification. |
| Previous ARCH-001 — Smart Relay | Kept the existing policy helper and Bluetooth direct-only architecture. No unsafe receiver-to-receiver Bluetooth path was added. | **NOT IMPLEMENTED.** Runtime translated-audio forwarding is still absent. Wi-Fi/Hotspot local translation relay requires a separate implementation and acceptance. |
| FIX-005 — Bluetooth radio coexistence | No speculative radio toggling or restart behavior added; the existing direct RFCOMM path is preserved. | **PENDING DEVICE TEST.** Android/OEM 2.4 GHz coexistence cannot be proven by source inspection. |
| FIX-006 — External Bluetooth delay | Existing output-route and AudioTrack timing diagnostics are preserved. No unmeasured fixed compensation was introduced. | **PENDING DEVICE TEST.** Measure built-in speaker, wired and Bluetooth outputs separately before applying route compensation. |
| FIX-007 — Bluetooth 1–4 receivers | Preserved four Host-direct RFCOMM slots, per-peer bounded outboxes and adaptive peer playout. | **PARTIAL.** Physical 1/2/3/4 receiver tests are required; a capacity constant is not a four-phone pass. |
| FIX-008 — Cross-transport silent playback | Bluetooth and LAN Host source-stop paths now explicitly publish a room-preserving playback pause. | **PARTIAL.** Spontaneous connected-but-silent failures still require the 30-minute Bluetooth/Wi-Fi/Hotspot soak and runtime evidence. |
| FIX-009 — Hotspot silent after 1–2 minutes | Hotspot source stop now publishes pause; the existing LAN heartbeat/recovery path is preserved. | **PARTIAL.** Real Hotspot silent-stream recovery remains unverified. |
| FIX-010 — In-app Bluetooth pairing | Fixed the scan-result race by installing the callback before `startDiscovery()`. Fixed the bond-result race by storing the pending callback/address before `createBond()`. | **SOURCE FIX APPLIED.** First-pair, already-bonded reconnect, permission denial and Android bond-confirmation tests remain pending on phones. |
| FIX-011 — Bluetooth one-to-one buffering | Kept bounded queue admission, stale-frame expiry and adaptive per-peer playout. No blind buffer reduction was made. | **PENDING MEASUREMENT.** Repeat 1:1 sessions, headset attach/detach and 30-minute soak required. |
| FIX-012 — Captions and translated voice | Added native playback-failure events, stale-player disposal, one bounded PCM recreate/re-feed attempt and a single caption-to-device-TTS fallback. Future PCM is ignored after fallback to avoid duplicate speech. | **SOURCE FIX APPLIED.** Flutter tests, supported Tamil/English/Sinhala device voice tests and audible acceptance remain pending. |
| FIX-013 — Leave/rejoin same QR room | Added authenticated Receiver `leave`, 30-second membership heartbeat, reconnecting/online state updates, same-row rejoin refresh and a 90-second inactive-slot expiry rule. | **SOURCE + MIGRATION UPDATED.** Deploy the Edge Function and SQL migration, then test at least three leave/rejoin cycles and capacity/billing behavior. |
| FIX-015 — “Live voice playback unavailable” | The failed native player is now disposed; the group controller retries once and then switches to one caption-TTS path. Failure stage is surfaced without logging transcripts, PCM or tokens. | **SOURCE FIX APPLIED.** Flutter analyzer/tests and audible Android acceptance remain pending. |
| FIX-016 — WAVE Calls blocked by active room | No call/room ownership behavior changed pending the product decision below. | **BLOCKED — USER DECISION REQUIRED.** See section 5. |

## 3. Additional screenshot A diagnostics

The Translation room screen previously replaced all setup errors with one generic message. It now tracks whether failure occurred during account/session validation, Supabase room authorization or secure live-media gateway connection. Safe local error codes/status are shown without exposing access tokens, request headers or secure WebSocket URLs.

This improves diagnosis but does not itself repair an unavailable Supabase deployment, membership RPC, wallet balance, gateway URL or remote provider.

## 4. Files changed

- `pubspec.yaml` — version advanced to `6.3.7+29`.
- `lib/features/translation/data/services/voice_output.dart` — playback-failure event, failed-player cleanup and idempotent disposal.
- `lib/features/translation_broadcast/group_media_controller.dart` — one bounded PCM recovery attempt and caption-TTS fallback.
- `lib/features/translation/presentation/viewmodels/translation_session_view_model.dart` — handles playback-failure event.
- `lib/features/translation_broadcast/translation_group_room_screen.dart` — stage-specific safe errors, membership heartbeat and Receiver leave action.
- `android/app/src/main/kotlin/com/x10think/wave/WaveBluetoothDiscovery.kt` — discovery and bond callback race fixes.
- `android/app/src/main/kotlin/com/x10think/wave/MeshEngine.kt` — intentional Bluetooth source stop/pause propagation.
- `android/app/src/main/kotlin/com/x10think/wave/LanEngine.kt` — intentional Wi-Fi/Hotspot source stop/pause propagation.
- `supabase/functions/translation-room-access/index.ts` — authenticated `leave` and `heartbeat` actions.
- `supabase/migrations/20261124010000_translation_room_integrity.sql` — membership refresh, active-slot count and heartbeat timestamp.
- `docs/WAVE_AUDIO_SHARE_HARD_LOCK_20261205.json` — advanced only for the explicitly authorized second-round native fixes; all remaining locked hashes still verify.
- `tools/verify_build29_second_round_fixes.py` — new 23-check source audit.
- `RUN_WAVE_BUILD29_CHECKS.sh` and `.bat` — repeatable local Flutter/Android build and verification commands.

The supplied second-round review PDF and previous Smart Relay architecture PDF are included under `docs/reference/`. The complete sibling `wave-calling-gateway/` project is preserved at the archive root.

## 5. Approved product decision — FIX-016 (08 December 2026)

**OPTION A — APPROVED & LOCKED.** When an active Audio Share or Live Translation room conflicts with a one-to-one WAVE Call, pause/hold the active room without ending it, preserve its Room ID and authorized membership, allow the call to own the microphone/audio focus, and show a **Resume Session** action after the call. The user must tap Resume. Microphone capture and shared-media playback must never restart automatically. Incoming-call decline leaves the room untouched; incoming-call accept must hold the room before the call is accepted. If hold fails, do not start/accept the call. Resume the same room and role, with fresh microphone consent where required.

The full acceptance rules are in `WAVE_FINAL_DECISION_LOCKS_2026-12-08.md`. This is a locked product decision; the Call/Active-Session Conflict Manager is still a Codex implementation task and is not falsely marked as implemented in Build 29.

## 6. Verification actually run in this environment

| Check | Result |
|---|---|
| Uploaded Build 28 ZIP integrity | PASS — 414 entries; no corrupt ZIP member |
| Uploaded source ZIP hash vs PDF | PASS — exact match |
| APK presence in uploaded ZIP | FAIL / ABSENT — no `.apk` entry |
| Build 29 second-round source audit | PASS — 23/23 |
| Current Audio Share hard-lock audit | PASS — 225 protected files, 98 mutable translation files, 35 approved UI files |
| Direct-only Bluetooth architecture audit | PASS — 21 checks |
| Android 12+ splash static audit | PASS — 14 checks |
| Build 26 notifications / overlay / splash audit | PASS |
| Dual-audio-engine merge source audit | PASS — 28 checks |
| Locked UI source audit | PASS |
| Translation gateway Python tests | PASS — 131 tests |
| Supabase Edge Function TypeScript syntax transpilation | PASS — 0 syntax diagnostics |
| Flutter analyzer | NOT RUN — Flutter/Dart SDK absent |
| Flutter tests | NOT RUN — Flutter/Dart SDK absent |
| Android debug APK build | NOT RUN — Flutter/Android build toolchain absent |
| ADB install / physical phone tests | NOT RUN — ADB and connected device absent |
| Supabase migration / Edge Function deployment | NOT RUN — no deployment performed |
| Acoustic latency / receiver skew / movie lip-sync | NOT RUN — no physical measurement rig/devices |

The 13 historical source-audit failures listed in the Build 28 validation report were not suppressed or relabelled as passes. Several reference retired source paths or older lock manifests; the new Build 29 audit is additive and does not claim those legacy scripts were repaired.

## 7. Release gate

This is a **Build 29 source candidate**, not a tested APK or production release. Run `RUN_WAVE_BUILD29_CHECKS.bat` on Windows or `RUN_WAVE_BUILD29_CHECKS.sh` on Linux/macOS with Flutter, Android SDK and JDK configured. Then deploy the updated Supabase Edge Function/migration and complete the device acceptance matrix from the supplied review before closing the remaining issues.

No APK is included because none was built or supplied. No physical-device result is invented.


## 8. Final Codex handoff update — 08 December 2026

- FIX-016 Option A is now **APPROVED & LOCKED**; no further product decision is pending.
- Bluetooth Smart Relay remains prohibited by the previously approved Host-direct-only Bluetooth architecture. Live Translation Smart Relay is scoped to one authorized Wi-Fi/Hotspot hop only.
- The final Codex package restores the separate root `wave-calling-gateway/` project and top-level combined check scripts from the original Build 28 archive.
- `tools/verify_wave_final_source.py` now checks the actual sibling WAVE Calls gateway path, while retaining compatibility with the older nested path.
- The Build 29 check scripts now run both the Translation gateway and the separate WAVE Calls gateway test suites.
- Current environment checks: 23/23 Build 29 source checks, 14/14 Android splash checks, 21 direct-only checks, 28 WAVE final source checks, 131 Translation gateway tests and 28 WAVE Calls gateway tests passed. Flutter/Dart/Android build and physical-device tests remain unavailable here.
- The archive is a **Codex input package**, not a completed APK/release. Codex must implement the still-open runtime work, build the APK and create the final source+APK ZIP.

- Added `RUN_WAVE_BUILD30_FINAL_CHECKS.bat` and `.sh` so Codex can run the full suite and produce a correctly named Build 30 debug APK after incrementing the app version.
