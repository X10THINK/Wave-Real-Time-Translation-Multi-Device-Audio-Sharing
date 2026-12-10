# Final Package Manifest — WAVE 6.3.7+27

## Package identity

- Source baseline: `WAVE_6.3.7+27_Source.zip`
- Flutter package version: `6.3.7+27`
- Android application ID: `com.x10think.wave`
- This archive is a source + validation + Codex handoff package.
- The app version was not incremented because this task did not make runtime application-code changes.

## Changes made while preparing this package

1. Inspected Android 12+ `values-v31/styles.xml`, base `styles.xml`, launcher `AndroidManifest.xml`, splash color and transparent PNG.
2. Added a reusable static checker: `tools/verify_android12_splash.py`.
3. Ran the checker: **14 PASS / 0 FAIL**.
4. Added the Android 12+ source review and explicitly recorded the remaining physical transition test.
5. Added the real-device Audio Share latency / receiver-skew / movie lip-sync test plan.
6. Added an empty CSV template for actual measured device results.
7. Included the user's 9-page APK Fix Scope & Smart Relay review PDF.
8. Added a Codex handoff that preserves the PDF's FIX-001–FIX-004 and ARCH-001 boundaries.

## Application code changes

**None.** The inspected splash configuration already matches the intended single Flutter splash arrangement at source level. No speculative AndroidX `postSplashScreenTheme` attribute or second splash implementation was added. The existing app source, Audio Share engine, Calls engine and translation implementation were preserved.

## Verified

| Check | Result |
|---|---|
| Android 12+ launch / normal theme XML parses | PASS |
| `LaunchTheme` / `NormalTheme` resources exist | PASS |
| Android 12+ splash background references WAVE pale-white color | PASS |
| Transparent 1×1 icon asset is RGBA with alpha 0 | PASS |
| System icon animation duration is 0 ms | PASS |
| Launcher Activity uses `LaunchTheme` | PASS |
| Flutter `NormalTheme` manifest metadata is wired | PASS |
| Flutter app configures one `WaveSplashScreen` home entry | PASS |
| Static splash checker | 14 PASS / 0 FAIL |
| ZIP archive integrity | Verified during packaging |

## Not verified / still pending

- Android 12+ physical cold launch, warm launch, first-run and upgrade transition.
- Physical Bluetooth 1–4 receiver audio measurements.
- Physical Wi-Fi 1–10 receiver audio measurements on peer-capable networks.
- Hotspot testing at the actual supported capacity.
- Built-in WAVE Video Player flash/beep lip-sync measurement.
- External Bluetooth route latency.
- 30-minute multi-device soak, battery and thermal qualification.
- FIX-001–FIX-004 implementation and acceptance.
- ARCH-001 Smart Relay implementation and acceptance.
- Production release signing.

## Existing Build 27 evidence (from its source report)

The supplied Build 27 report records 97 Flutter tests passed, 16 Kotlin/JVM test programs passed, 100/100 encrypted localhost UDP frames delivered/decoded, and a debug Android build passed. It also records 8 Flutter analyzer findings (2 warnings, 6 informational; zero errors), release signing not run, and hardware tests not run. These are the original Build 27 report's results, not newly re-run by this packaging step.

## Release statement

This archive is **not a device-certified release APK**. It is the preserved Build 27 source plus a validated splash-source check, a physical test protocol, and the supplied APK-fix / Smart Relay implementation handoff.
