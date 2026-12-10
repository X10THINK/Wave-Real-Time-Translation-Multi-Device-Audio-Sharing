# WAVE 6.3.7+32 — Four-Phone Audio Share Candidate

This archive contains the complete WAVE Flutter/Android application source and the separate WAVE Calls gateway. Build 32 is based on the uploaded Build 31 ZIP and is narrowly scoped to Bluetooth Audio Share for four total phones: one Host and three direct Receivers.

## Main changes
- Automatic Bluetooth Opus selection begins only with three direct Receivers and only when the Host encoder plus all active Receiver decoders are confirmed available.
- PCM remains the safe compatibility fallback for unsupported devices, legacy peers and repeated codec failures.
- Per-peer RFCOMM write diagnostics and a single framed socket write improve visibility and reduce per-frame transport overhead.
- Wi-Fi and Hotspot source paths, Live Translation, WAVE Calls and UI are preserved.

## Run source checks
From the archive root:

```bash
./RUN_WAVE_BUILD32_SOURCE_CHECKS.sh
```

On Windows, run `RUN_WAVE_BUILD32_SOURCE_CHECKS.bat`. For Flutter analysis/tests and Android APK creation, use `WAVE_Flutter/RUN_WAVE_BUILD32_FINAL_CHECKS.sh` or `.bat` on a configured development machine.

## Acceptance boundary
This is a source candidate, not a physically accepted release. Flutter/Android build and four-phone Bluetooth testing are pending in this packaging environment. Do not claim zero latency or guaranteed no-buffering until all physical acceptance tests pass.
