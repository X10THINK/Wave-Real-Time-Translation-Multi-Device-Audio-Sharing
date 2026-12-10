# CODEX MASTER TASK — WAVE Build 29 Final Implementation, Fixes, APK Build & Evidence ZIP

You are receiving a complete combined WAVE source package. Do not stop after writing a report or static checklist. Inspect, implement, test, build the APK, and produce the final evidence package.

## 0. Read these first

1. `WAVE_FINAL_DECISION_LOCKS_2026-12-08.md`
2. `WAVE_6.3.7+28_Second_Round_Error_and_Source_Audit.pdf`
3. `WAVE_APK_Fix_Scope_and_Smart_Relay_Architecture_Review.pdf`
4. `WAVE_Flutter/docs/WAVE_BUILD29_SECOND_ROUND_IMPLEMENTATION_REPORT.md`
5. `WAVE_Flutter/docs/WAVE_BUILD28_VALIDATION.md`
6. `WAVE_Flutter/docs/WAVE_BUILD27_AUDIO_SHARE_SYNC_IMPLEMENTATION_REPORT.md`
7. `WAVE_Flutter/docs/WAVE_BUILD27_AUDIO_SHARE_TEST_RESULTS.md`
8. `WAVE_Flutter/docs/WAVE_AUDIO_SHARE_HARD_LOCK_20261205.json`
9. `WAVE_Flutter/CODEX_FINAL_VALIDATION_AND_FIX_PROMPT.md`

The exact application project root is `WAVE_Flutter/`. The separate WAVE Calls gateway project is the sibling directory `wave-calling-gateway/`. Do not omit it, move it into the Flutter project, or assume `translation_gateway/` is the same service; they are separate services with separate responsibilities.

## 1. Approved product decisions — do not ask again

Follow `WAVE_FINAL_DECISION_LOCKS_2026-12-08.md`.

### FIX-016 — OPTION A LOCKED
- Outgoing call: explain and confirm; pause/hold the active Audio Share or Translation room before starting the call. Cancel preserves the room.
- Incoming call: decline preserves the room. Accept must pause/hold the active room first, then accept the call.
- Preserve Room ID, role, membership, QR/invite identity, selected language, transport metadata and billing state.
- Stop the conflicting local microphone/media/playback path. Preserve authorized room membership.
- Calls are one-to-one only.
- After the call ends/fails/disconnects, show a **Resume Session** button.
- User taps Resume. Never automatically restart microphone capture or shared-media playback.
- Resume the same room/membership, with fresh microphone consent where required.
- If pause fails, do not start/accept the call. If resume fails, preserve the room and show recovery; never create a new room.
- Make all transitions idempotent and safe across notifications, lock screen, app background and process recreation.
- Keep room notifications separate and label the room **Paused for WAVE Call** during the call.

### Bluetooth / Smart Relay locks
- Bluetooth Audio Share is Host-direct only, up to 4 Receivers. No Receiver-to-Receiver Bluetooth relay or multi-hop.
- Wi-Fi/Hotspot Audio Share relay may remain.
- Live Translation Smart Relay is a single authorized Wi-Fi/Hotspot local forwarding hop only, after sustained direct-cloud delivery failure.
- Healthy direct-cloud receivers remain direct.
- If every device loses gateway access, no new cloud translation is possible.
- Android owns native Bluetooth bond confirmation; do not bypass it.
- No Group Calls.

## 2. Baseline and source-integrity rules

- Treat this archive's `WAVE_Flutter/` and sibling `wave-calling-gateway/` as the full baseline.
- Keep root-level combined build/test scripts and documentation.
- Preserve the existing Audio Share legacy AudioTrack engine and existing separate WAVE Calls 24 kHz path.
- Do not replace engines or change codecs/protocols wholesale.
- Keep `tools/verify_audio_share_hard_lock.py` enabled. The lock protects unrelated Audio Share code, not against the user's explicit request to fix the listed Audio Share defects. If a protected file must be changed for a specific PDF issue, make only the smallest evidence-backed change, update that file's expected hash in `docs/WAVE_AUDIO_SHARE_HARD_LOCK_20261205.json`, and append an auditable entry to the manifest's `approved_change_log` with issue ID, reason, before/after SHA-256 and tests. Never disable the audit, broadly add engine directories to mutable prefixes, or delete protected entries.
- Do not weaken authentication, Host approval, membership, consent, credits, RLS, token handling, encryption, or server-side authorization.
- Do not commit real secrets, `.env` values, signing keys or provider credentials.
- Inspect exact code before modifying; provide a file-level plan first in the report, then proceed without asking for already-locked product decisions.
- Preserve the approved UI system: white/light surfaces, teal/aqua accents, separate notifications, Audio Share media/lock-screen controls and single Flutter splash.
- Do not add Group Calls or Bluetooth multi-hop.

## 3. Fix every item in the 18-page second-round PDF

Do not merely mark source checks as passed. For each issue, inspect the code, identify the actual failure path, implement the smallest correct fix, add regression tests, and record evidence.

### Previous scope
- FIX-001 Bluetooth Audio Share up to 4 direct Receivers.
- FIX-002 Wi-Fi Audio Share up to 10 Receivers.
- FIX-003 Hotspot Audio Share up to 8 Receivers.
- FIX-004 Translation QR/session join, QR dismissal, Stop Session independence, gateway and rejoin behavior.
- ARCH-001 Smart Relay: policy helper alone is not implementation; add the live translated-audio forwarding consumer described below.

### New issue register
- WAVE-FIX-005 — Bluetooth radio coexistence with Wi-Fi/Hotspot toggles on Host and Receiver. Detect radio/route changes, recover the existing Bluetooth path where Android permits, and report unsupported hardware combinations honestly. Never silently toggle radios.
- WAVE-FIX-006 — external Bluetooth headphone/earbud/speaker latency. Measure transport delay separately from downstream output-route delay; add route-aware compensation only when supported by measurements. Do not promise universal zero delay.
- WAVE-FIX-007 — Bluetooth 1–4 direct Receiver stability. Isolate per-peer queues, prevent slow-peer blocking, preserve the measured one-Receiver baseline.
- WAVE-FIX-008 — cross-transport silent-but-connected sessions. Separate room, transport and playback health; add sequence/heartbeat and playback watchdogs; recover the affected stream without ending/recreating the room. Test foreground/background/screen lock and 30-minute soak.
- WAVE-FIX-009 — Hotspot audio becoming silent after 1–2 minutes. Inspect LAN heartbeat/parent-child state, sequence progress, playback thread and queue age. Recover without a new room.
- WAVE-FIX-010 — in-app Bluetooth discovery/pairing. Fix callback ordering and handle already-bonded, first-pair, permission denial, timeout and cancellation. Android bond confirmation remains OS-owned.
- WAVE-FIX-011 — Bluetooth 1:1 intermittent buffering. Inspect one-peer timing, AudioTrack state, partial writes, queue age, packet deadlines and route changes. Do not shrink buffers blindly.
- WAVE-FIX-012 — Live captions and translated voice continuity. Preserve caption order; bounded PCM buffering; never let caption TTS compete with successful server PCM.
- WAVE-ARCH-001 — Automatic Smart Relay update. Implement actual authorized translated-audio forwarding, not only a policy helper.
- WAVE-FIX-015 — fix the exact “Live voice playback unavailable; captions still work” warning path. Expose safe failure stages, dispose/recreate failed native PCM player with bounded retry, then one caption-to-device-TTS fallback; prevent duplicate speech when PCM returns.
- WAVE-FIX-016 — implement the locked Option A Call/Active-Session Conflict Manager.

Keep FIX-014 unused as in the supplied PDF.

## 4. Smart Relay implementation requirements

- Direct cloud is primary. Activate relay only after sustained delivery failure based on packet arrival/loss, queue age and gateway health, not signal bars alone.
- Single-hop Wi-Fi/Hotspot local forwarding only. No Bluetooth Receiver-to-Receiver forwarding.
- Same authenticated room, same target language, same source stream and epoch.
- Branch already-generated translated PCM/captions before local speaker playback; do not recapture speaker output or create another AI job.
- Preserve direct playback for healthy receivers.
- Reuse compatible Audio Share transport, packet splitting, bounded buffering and recovery through an isolated Translation adapter; do not replace Audio Share.
- Carry stream ID, sequence, timestamps and epoch; deduplicate; reject stale packets; prevent loops and backwards playback.
- Bounded nonblocking forwarding queue; receiver's own playback has priority.
- Choose healthy authorized same-room peers based on local reachability, freshness, load and battery; handle donor departure and re-election.
- Use bounded retries and hysteresis; return to direct cloud only after stable recovery.
- Preserve login, Host approval, consent, membership, encrypted scoped forwarding, authorization expiry/revocation and server-side metering.
- No peer API keys, no offline-auth bypass, no duplicate AI job or duplicate wallet charge.
- If no authorized local peer exists, report relay unavailable.
- If every device loses gateway access, do not claim new translation can be generated.
- Add unit/integration tests for eligibility, language change, epoch changes, deduplication, stale packets, loop prevention, overload, donor departure, failover/recovery, auth expiry and billing idempotency.

The PDF's relay latency values are proposed targets, not existing measurements. Measure steady-state forwarding delay and failover gap separately.

## 5. FIX-016 implementation detail — Option A

Build a dedicated Call/Active-Session Conflict Manager rather than leaving the raw `WaveNative.instance.running` exception.

Required state model:
- `idle`
- `pause_requested`
- `room_held_for_call`
- `call_starting`
- `call_active`
- `resume_available`
- `resuming`
- `resume_failed`

The exact enum names may follow existing architecture, but transitions must be explicit and idempotent.

Outgoing:
1. User taps Call.
2. If no active room, use the existing flow.
3. If a room is active, show a confirmation identifying Audio Share/Translation and Host/Receiver role.
4. Cancel leaves the room untouched.
5. Confirm requests a safe hold; verify local media/mic is actually paused and room membership remains authorized.
6. Only then place/start the one-to-one call.
7. If hold fails, do not place the call.

Incoming:
1. Keep normal incoming call notification/lock-screen controls.
2. Decline leaves the active room untouched.
3. Accept with an active room opens/executes the hold confirmation path.
4. Pause the conflicting resource first; only then send accept to the call backend.
5. If hold fails, do not accept the call and keep the incoming-call state consistent.

After call:
1. Detect actual call termination, failure or disconnect.
2. Show `Resume Session`.
3. Resume only on user tap.
4. Restore the exact prior room and role, not a new room.
5. Ask for microphone consent again when required.
6. Restore the separate room notification and controls.
7. Test notification/lock-screen answer, in-app answer, app background, process recreation, cancellation, call failure and duplicate end events.

## 6. Translation room leave/rejoin and diagnostics

- Keep authenticated `leave` and `heartbeat` semantics.
- Same account rejoin refreshes the existing membership row; no duplicate membership or capacity slot.
- Expire disconnected/stale members safely.
- Do not terminate the room when QR card/dialog closes.
- QR open/close/Back must be independent from Stop Session.
- Distinguish account/session, Supabase authorization, credits and secure gateway failures without logging tokens, transcripts, raw PCM or secure URLs.
- Test three repeated leave/rejoin cycles, capacity, billing and gateway reconnect.

## 7. Build and verification — mandatory

Run from the full archive root first:
- `RUN_WAVE_COMBINED_CHECKS.bat` on Windows or `bash RUN_WAVE_COMBINED_CHECKS.sh` on Linux/macOS.

Then from `WAVE_Flutter/`:
- `flutter pub get`
- `flutter analyze`
- `flutter test`
- every existing Python source audit
- `python tools/verify_build29_second_round_fixes.py`
- `python tools/verify_android12_splash.py`
- `python tools/direct_only_source_audit.py`
- `python tools/verify_audio_share_hard_lock.py`
- `python tools/verify_build26_notifications.py`
- `python tools/verify_dual_audio_engine_merge.py`
- `python tools/verify_locked_ui_20261201.py`
- `python -m pytest -q translation_gateway/gateway`
- the sibling `wave-calling-gateway/RUN_CALL_GATEWAY_TESTS` suite
- all available Kotlin/JVM tests and Android lint/compile checks.

Do not hide, delete, weaken or relabel historical failing audits. If an old audit references a retired path, update the audit with a justified migration and keep a record of the original finding.

Increment the app build version to `6.3.7+30` for the completed implementation. Run `WAVE_Flutter/RUN_WAVE_BUILD30_FINAL_CHECKS.bat` on Windows or `WAVE_Flutter/RUN_WAVE_BUILD30_FINAL_CHECKS.sh` on Linux/macOS. These runners execute the source checks, both gateway test suites, Flutter analyze/tests and `flutter build apk --debug`. Expected output: `WAVE_Flutter/artifacts/WAVE_6.3.7+30-debug.apk`.
- record SHA-256, APK size, package/application ID and build log.

If release signing is not configured, do not claim a release APK. A debug APK is acceptable for user/device testing.

## 8. Physical-device acceptance

Do not claim these PASS without real evidence:
- Bluetooth 1, 2, 3, 4 direct receivers.
- Wi-Fi 1, 2, 3, 5, 10 receivers on peer-capable networks.
- Hotspot current limit up to 8 where supported.
- Host/Receiver Wi-Fi and Hotspot toggle while Bluetooth is active.
- External Bluetooth output on Host and Receiver.
- 30-minute continuous audio and video soak for all transfer methods.
- 1:1 Bluetooth repeat sessions.
- Movie flash/beep lip-sync on WAVE's built-in Video Player.
- Home/background/screen lock/reconnect.
- Translation PCM audible recovery and caption fallback without duplicate speech.
- same-room QR leave/rejoin.
- incoming/outgoing WAVE Calls with active Audio Share/Translation Host and Receiver; microphone exclusivity; explicit Resume Session.

Record P50/P95/P99 latency, receiver skew, lip-sync offset, underruns, dropouts, queue age, reconnect duration, battery and thermal state. If physical phones are not connected, label these tests PENDING and give the exact test steps.

## 9. Final deliverables required from Codex

Do not stop at code edits. When all possible source/build tasks are complete, create:
1. `WAVE_6.3.7+30_Final_Source_and_APK.zip` containing the full source, sibling WAVE Calls gateway, updated Supabase functions/migrations, debug APK, logs, test evidence and final report.
2. `WAVE_6.3.7+30_Final_Engineering_Report.pdf` containing every issue from the supplied PDF, exact source files changed, root cause evidence, tests run, tests not run, physical results and PASS/PARTIAL/BLOCKED/PENDING status.
3. APK SHA-256 and build metadata.
4. A concise list of anything blocked by credentials, deployment access or unavailable physical devices.

Never include a fake APK, placeholder test result, secret credential or fabricated physical measurement. Never claim all issues are complete while any required acceptance item remains pending.
