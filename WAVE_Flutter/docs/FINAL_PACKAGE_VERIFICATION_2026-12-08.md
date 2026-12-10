# Final Codex Package Verification — 08 December 2026

## Package identity
- Base source: WAVE_6.3.7+28_Source.zip
- Overlay: WAVE_6.3.7+29_Second_Round_Source_Candidate.zip
- Flutter project: `WAVE_Flutter/`
- Separate WAVE Calls gateway: `wave-calling-gateway/`
- Current app version in source: `6.3.7+29`
- Next implementation/build version requested for Codex: `6.3.7+30`

## User decisions
- FIX-016 Option A approved and locked: pause/hold active room, call, then user-tapped Resume Session.
- Bluetooth Audio Share stays Host-direct only; no Bluetooth multi-hop.
- Translation Smart Relay local forwarding is Wi-Fi/Hotspot single-hop only.
- No Group Calls.
- Android native Bluetooth bond confirmation remains OS-controlled.

## Source-level checks actually run
- Build 29 source checks: 23/23 PASS.
- Android 12+ splash static checks: 14/14 PASS.
- Bluetooth direct-only source audit: 21 PASS.
- WAVE final source audit: 28 PASS.
- Audio Share hard-lock audit: PASS (225 protected files, 98 translation-owned baseline files, 35 approved UI hashes).
- Notification/overlay/splash source audit: PASS.
- Locked UI source audit: PASS.
- `translation_gateway/gateway` pytest: 131 passed.
- `wave-calling-gateway` pytest: 28 passed.
- Root `RUN_WAVE_COMBINED_CHECKS.sh`: EXIT 0; includes source audits, translation tests, WAVE Calls gateway tests and available Kotlin/JVM policy tests.
- Available Kotlin/JVM policy tests: all eight test programs passed.

## Not run / pending
- Flutter `pub get`, `analyze`, `test`: Flutter/Dart SDK unavailable in packaging environment.
- Android Gradle/debug APK build: Android SDK/Gradle unavailable.
- ADB install and physical-device tests: ADB/device unavailable.
- Audio latency, receiver skew, external Bluetooth delay and movie lip-sync: physical measurement pending.
- Supabase Edge Function/SQL deployment and live gateway acceptance: not performed.
- Live Smart Relay runtime and FIX-016 Call/Active-Session Conflict Manager: Codex implementation tasks, not claimed as complete.

## Packaging checks
- Complete sibling `wave-calling-gateway/` restored from original Build 28 archive.
- Root-level combined check scripts retained.
- Source verifier updated to locate the sibling gateway.
- Build 30 Windows/Linux build runners included.
- No APK binary is included because neither supplied source ZIP contained one and no APK build was possible here.
