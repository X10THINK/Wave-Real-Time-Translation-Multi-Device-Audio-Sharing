# WAVE Build 32 build verification

## Changes
- Restored Build 31 Dart and Kotlin compile fixes missing from the candidate. The LAN engine matches the source compiled into the verified Build 31 APK.
- Synchronized Bluetooth decoder capability with per-receiver queue admission. A receiver without decoder support gets PCM, including if its capability changes during a send. Its stale queue is cleared without touching other receiver queues.
- Kept the three-receiver threshold, direct-only topology and negotiated PCM fallback.

## Verification
- Android debug APK built and verified with APK signature v2.
- Package com.x10think.wave, version 6.3.7, build 32, ARM64/ARMv7/x86-64.
- The APK contains the final compiled Flutter kernel.
- 20/20 Bluetooth source checks passed. The Audio Share hard lock passed.
- Flutter analysis. One existing unused diagnostics field warning. 1 issue found. (ran in 66.2s)
- Flutter tests. PASS. 01:21 +102: All tests passed!
- Kotlin JVM policy programs. PASS. WaveV7CompactInviteTest 0
- Translation gateway tests. PASS. 140 passed in 6.64s
- Calls gateway tests. PASS. 29 passed in 1.15s
- Physical Bluetooth and four-phone playback testing remains pending. No physical phones were connected to ADB.

## APK integrity
- Size 223022588 bytes.
- SHA-256 bda0d904bedf8766bdccfc3533f4e0b382265217f42dc82668cbe46148da263a.
