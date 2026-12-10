# WAVE 6.3.7+31 Final Source Package Verification — 08 December 2026

## Package identity
- Baseline: `WAVE_6.3.7+30_Source_Only.zip`
- Candidate: WAVE `6.3.7+31`
- App source: `WAVE_Flutter/`
- Separate Calls service: `wave-calling-gateway/`
- User work order: `WAVE_Flutter/docs/reference/WAVE_Build30_Post_Test_Defect_Report_and_Developer_Work_Order.pdf`

## Source and test verification actually run
- Build 31 post-test source audit: 28/28 PASS.
- Translation Gateway pytest: 140 passed.
- WAVE Calls Gateway pytest: 29 passed.
- Python `compileall` for gateway/tools: PASS.
- Supabase Edge Function TypeScript syntax transpilation: PASS (Deno type-check/runtime and deployment not run).
- Audio Share hard-lock audit: PASS (225 protected baseline files, 98 translation-owned baseline files, 35 approved UI hashes).
- Locked UI audit: PASS.
- Build 26 notification/overlay/splash audit: PASS.
- Legacy source audit: PASS.
- Direct-only Bluetooth source audit: 21 checks PASS.
- V6 source audit: 20 checks PASS.
- UIUX source audit: 9 checks PASS.
- WAVE final source audit: 28 checks PASS.
- Pure Kotlin/JVM policy and Media3 PCM tests: PASS, including caption wire, direct-peer queue/policy, group rebalance, adaptive playout, LAN quality, PCM frame/timestamp and media sink ownership.

## Not run / pending
- Flutter `pub get`, `analyze`, `test`: Flutter/Dart SDK unavailable.
- Android debug APK build: Android SDK/Gradle unavailable.
- ADB install and physical phone tests: ADB/device unavailable.
- Supabase migration/Edge Function deployment and live gateway callback: not deployed.
- Acoustic latency percentiles, receiver skew, external earbud route stability, movie lip-sync and 30-minute soaks: pending physical measurement.
- Smart Relay production recovery and one-to-one translated call voice acceptance: pending live provider/device validation.

## Product decisions preserved
- Wi-Fi up to 10 receivers; Hotspot up to 8; Bluetooth up to 4 Host-direct receivers.
- No Bluetooth Receiver-to-Receiver relay.
- Existing Wi-Fi/Hotspot relay retained; Live Translation Smart Relay one authorized hop only.
- One translation provider stream per unique target language and Host-paid group billing.
- WAVE Calls one-to-one only; no Group Calls.
- FUT-01 on-device/offline ASR→translation→TTS and FUT-02 Host-authorized group Receiver talk remain future work.

## Important limitations
- Direct Host fan-out uses receiver-local delay. LAN relay downstream children still inherit the parent relay's already-scheduled frame timing because the existing packet format has no source-timeline mode bit. A versioned protocol change and mixed-version acceptance are required to remove that limitation safely.
- Public Wi-Fi isolation is surfaced as an actionable discovery warning, but must be verified on actual access points.
- The package is a source candidate, not a completed APK or physically accepted release. Do not mark any issue fully PASS until the supplied physical-device acceptance matrix passes.

## Included implementation report
- `WAVE_6.3.7+31_Implementation_Report.pdf` — generated Build 31 issue-by-issue implementation report.
