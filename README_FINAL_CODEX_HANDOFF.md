# WAVE 6.3.7+31 — Final Build 31 Source Candidate

**Baseline:** WAVE 6.3.7+30 source-only package  
**Candidate:** WAVE 6.3.7+31  
**Prepared:** 08 December 2026  
**Status:** Source implementation candidate; Android build, production deployment and physical-device acceptance remain pending.

## Package layout

- `WAVE_Flutter/` — updated Flutter/Android WAVE application.
- `wave-calling-gateway/` — separate WAVE Calls FastAPI gateway; retain it beside `WAVE_Flutter/`.
- `WAVE_Flutter/docs/reference/WAVE_Build30_Post_Test_Defect_Report_and_Developer_Work_Order.pdf` — exact 10-page user-supplied Build 30 work order.
- `WAVE_Flutter/docs/WAVE_BUILD31_IMPLEMENTATION_REPORT_2026-12-08.md` — issue-by-issue implementation and acceptance status.
- `CODEX_BUILD31_POST_TEST_FIXES.md` — concise deployment/build/acceptance instructions.
- `RUN_WAVE_BUILD31_SOURCE_CHECKS.sh` / `.bat` — source audits, gateway tests and (on Linux/macOS with kotlinc) Kotlin policy tests.
- `WAVE_Flutter/RUN_WAVE_BUILD31_FINAL_CHECKS.sh` / `.bat` — full Flutter analyze/test and debug APK build runner for a configured machine.

## Start here

1. Extract the complete ZIP.
2. Read `CODEX_BUILD31_POST_TEST_FIXES.md` and the implementation report.
3. Run `RUN_WAVE_BUILD31_SOURCE_CHECKS.sh` (or `.bat`) from the archive root.
4. Apply `WAVE_Flutter/supabase/migrations/20261208093000_wave_translation_host_rejoin_window.sql` to the test database.
5. Configure the private `WAVE_TRANSLATION_GATEWAY_ADMIN_SECRET` on the gateway and Edge Function, plus `WAVE_TRANSLATION_GATEWAY_ADMIN_URL` on the Edge Function. Never commit the secret.
6. On a machine with Flutter/Android SDK installed, run `WAVE_Flutter/RUN_WAVE_BUILD31_FINAL_CHECKS.sh` or `.bat`. Expected APK: `WAVE_Flutter/artifacts/WAVE_6.3.7+31-debug.apk`.
7. Complete the supplied physical-device matrix before calling the candidate accepted.

## Verified in this packaging environment

- Build 31 source audit: 28/28 PASS.
- Translation Gateway: 140 tests PASS.
- WAVE Calls Gateway: 29 tests PASS.
- Audio Share hard-lock audit: PASS.
- Existing source/UI/notification/Direct-Only audits: PASS.
- Pure Kotlin/JVM policy and Media3 PCM tests: PASS.

## Not verified here

Flutter/Dart SDK, Android SDK/Gradle and ADB are not installed in this environment. Therefore Flutter analyzer/tests, Android APK build/install, Supabase deployment and all physical phone/audio measurements remain pending. No APK is included and no latency or lip-sync pass is claimed.

## Important implementation boundary

Direct Host-to-Receiver Wi-Fi/Hotspot and Bluetooth packets now use per-peer playout targets. The existing LAN relay packet format does not identify source-timeline mode, so relay children still inherit their relay parent's already-scheduled frame timing; the report marks this limitation rather than making an unsafe wire-format change. Movie lip-sync, earbud route recovery, receiver isolation and all transport capacities still require physical acceptance.
