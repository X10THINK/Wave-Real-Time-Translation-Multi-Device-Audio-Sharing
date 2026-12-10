# WAVE 6.3.7+32 — Four-Phone Audio Share Source Candidate

This source package is based on the uploaded WAVE Build 31 package. Build 32 is narrowly scoped to Bluetooth Audio Share for one Host + three direct Receivers. Wi-Fi, Hotspot, Live Translation, WAVE Calls and the approved UI are preserved.

## Start here
1. Read `docs/WAVE_BUILD32_BLUETOOTH_AUDIO_SHARE_IMPLEMENTATION_REPORT_2026-12-08.md`.
2. Run `../RUN_WAVE_BUILD32_SOURCE_CHECKS.sh` from the archive root.
3. On a configured Flutter/Android machine, run `RUN_WAVE_BUILD32_FINAL_CHECKS.sh` (Linux/macOS) or `.bat` (Windows).
4. Install the same Build 32 APK on all four phones before Bluetooth codec negotiation tests.
5. Complete the four-phone physical acceptance matrix in `docs/WAVE_BUILD32_4_PHONE_ACCEPTANCE_MATRIX.csv`.

## Build 32 Bluetooth changes
- Host-direct Bluetooth remains capped at four Receivers; the user's four-phone target uses three Receivers.
- PCM remains the compatibility mode for one or two Receivers.
- From three direct Receivers, Opus is enabled only if the Host encoder and every active Receiver decoder are confirmed available.
- Legacy or codec-incompatible peers remain on PCM; repeated codec failures trigger a safe PCM fallback.
- Per-peer RFCOMM writer timing, byte/frame counts, slow-write counts and codec capability are exposed for diagnosis.
- No Bluetooth Receiver-to-Receiver relay is introduced.

## Verification status
Pure Kotlin policy/wire tests and source audits are run by the Build 32 source-check script. Flutter analyzer/tests, Android APK build, ADB installation and four-phone physical acceptance must still be run on a machine with the required SDKs and actual phones. This ZIP must not be treated as a physically accepted release until that matrix passes.
