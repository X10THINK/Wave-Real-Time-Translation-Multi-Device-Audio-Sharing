# WAVE Build 28 validation

## Fixed

- Build 27 disabled translated calls when the build had no WSS URL. Build 28 uses the deployed WAVE Calls endpoint by default and still accepts the existing compile-time override. The live gateway health endpoint returned HTTP 200 and reported configuration present.
- The Translation room's retained overlay obscured dialogs pushed by the root navigator. Room dialogs now use a navigator inside the room overlay. Android Back closes the QR first and the room stays active. The QR uses a sized box for dialog layout, and the consent checkbox now has a Material surface.
- Flutter analysis findings were cleared. The handoff added validation files and changed the README after the prior Audio Share lock was generated. The current lock recognizes the supplied handoff files and pins the updated protected files.
- The requested Calls wallet received a one-time 600-second grant in the linked production project. The grant record and a 600-second balance were returned by the database. The credit is stored server-side.

## Verification

| Check | Result |
|---|---|
| Flutter tests | PASS. 99 tests including the default call gateway and QR close, Back and reopen. |
| Flutter analyzer | PASS. No issues found. |
| Android 12+ splash source check | PASS. 14 checks. |
| Current Audio Share source lock | PASS. |
| Python source audits | 13/26 pass. The supplied handoff passed 12/26. The same 13 historical audits still fail. |
| Android debug APK | PASS. Version 6.3.7 with version code 28, v2 signature valid, ARM64/ARMv7/x86-64. Embedded Dart kernel matched the final assembly and contained the WSS endpoint. |
| Physical phone-to-phone call and audio verification | PENDING. No ADB device connected. |
| Physical Audio Share and splash qualification | PENDING. No ADB device connected. |
| Production release signing | NOT RUN. |

## Historical audits still failing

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

## Artifact

APK SHA-256 7efc1b6f221ae34c2bccd51b13a9c7fdfb0ca64840e882ba108c31016a6ce334

## Build 29 second-round addendum — 08 Dec 2026

The source candidate is now version `6.3.7+29`. See `WAVE_BUILD29_SECOND_ROUND_IMPLEMENTATION_REPORT.md` for the exact changes and issue-by-issue status.

- Added PCM player recovery/fallback, Bluetooth discovery/pairing race fixes, explicit source-stop pause propagation, secure Receiver leave/rejoin heartbeat, and stage-specific Translation startup diagnostics.
- New Build 29 source audit: 23/23 PASS.
- Current Audio Share hard-lock audit: PASS after advancing only the three native files explicitly authorized by the second-round review; all remaining protected hashes match.
- Direct-only Bluetooth audit: 21 PASS.
- Translation gateway Python tests: 131 PASS.
- Supabase Edge Function TypeScript syntax transpilation: 0 diagnostics.
- Flutter analyzer/tests and Android APK build: NOT RUN in the current environment because Flutter/Dart/Android SDK are absent.
- ADB/physical-device acceptance and Supabase deployment: NOT RUN.
- The uploaded Build 28 source ZIP contains no APK binary; the SHA-256 in the review PDF is not a substitute for the APK file.
- Smart Relay runtime and FIX-016 Calls/active-room arbitration remain open; see the implementation report.
