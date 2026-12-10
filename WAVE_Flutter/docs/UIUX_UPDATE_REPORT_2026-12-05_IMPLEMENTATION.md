# WAVE UI/UX Update Report — 05 December 2026

This implementation follows `WAVE_UIUX_Update_and_Implementation_Report.pdf` (Revision 01, 04 December 2026). The original PDF's 11 screenshots are pre-fix evidence; this document records source changes and remaining verification, not device-test results.

## Implementation status

| Requirement | Source change | Status / remaining validation |
|---|---|---|
| UIUX-001 — Direct Transfer Method navigation | Wi-Fi, Bluetooth and Hotspot cards now invoke the next step directly for Audio Share and Live Translation. The Live Translation Continue footer and selected-card staging state are removed. | Implemented in source; test each card and double-tap behavior on device. |
| UIUX-002 — Wi-Fi/Bluetooth popup revalidation | Transfer screen observes app lifecycle. After returning from Android Settings it rechecks the selected adapter; if enabled, it closes the prompt and proceeds. If still disabled, the prompt and Cancel remain. | Implemented in source; test Wi-Fi and Bluetooth ON/OFF/Cancel on Android versions supported by the app. |
| UIUX-003 — Adaptive Hotspot detection | The UI treats tethered Soft AP state as UNKNOWN when Android does not expose a supported status signal. It offers Settings plus explicit confirmation, and native session startup still checks for a usable local IPv4 interface. | Conservative fallback implemented. Verified ON/OFF detection is not claimed: Android documents that some Soft AP APIs are system/privileged-only. Test OEM-specific hotspot interfaces and host/receiver connectivity. |
| UIUX-004 — Dial Pad clipboard interaction | Long-press opens a contextual menu. Copy appears only when the dial field has a value. Paste appears only when clipboard content normalizes to a valid 12-digit WAVE number; Paste only fills the field and never starts a call. | Implemented in source; verify copy/paste and empty/invalid clipboard cases. |
| UIUX-005 — Receiver-side Translation QR scanner | Added QR scan action beside the Live Translation receiver secure-invitation field. A valid scanned invitation populates the existing field; normal Join flow performs the existing native secure-invite validation and Host approval. Manual entry remains, with an App Settings shortcut for denied camera permission. | Implemented in source; verify valid, malformed, inactive/expired-room, denied-camera and cancel cases on device. |
| UIUX-006 — Active session notification lifecycle | Foreground service removes its notification when the native room is no longer active, allows a short startup grace period, and no longer ends a real room just because the app task is swiped from Recents. Notification taps refresh native state, reopen the matching Translation entry/resume route, and refuse stale session sheets. Hosts can resume directly; receivers are asked to re-enter/scan the complete secure Host invitation and explicitly leave the old local connection before rejoining, so the invite secret is not stored in plaintext for automatic recovery. | Implemented in source; verify start failure, host end, receiver leave, app Recents swipe, lock screen and notification tap. Receiver rejoin intentionally requires the secure Host invitation again. |
| UIUX-007 — Overall application performance | Cloud/Supabase initialization no longer blocks `runApp` or first frame; auth repository is attached after SDK initialization. Added opt-in Flutter frame timing and first-frame diagnostics. | Optimization/instrumentation added; no before/after device measurements are available yet. Do not claim the proposed targets as achieved. |
| UIUX-008 — State-aware Back navigation | Transfer → Role → Create/Join setup routes now use normal route history for both app Back and Android Back. Existing successful session creation/join path clears setup routes and opens the active room; returning Home does not stop the session. Failed creation stays on the setup screen. | Implemented in source; verify each setup step, failed create and successful create on device. |
| UIUX-009 — Caller language selection | Caller sheet now contains only “My speaking language”. The receiver's language is selected on the incoming-call screen and saved before acceptance. Caller no longer sends a receiver-language preference; the database RPC receives a neutral initial value until receiver selection. | Implemented in source; verify caller and receiver language values in a real translated call. |

## Performance diagnostics

Enable diagnostics in a profile build:

```powershell
flutter run --profile --dart-define=WAVE_PERF_DIAGNOSTICS=true
```

The `WAVE.performance` log records first-rasterized-frame time and periodic frame totals, janky frames, slow UI-build frames and slow raster frames. Compare release/profile builds on the same low- and mid-range devices. Flutter's [`FrameTiming` documentation](https://api.flutter.dev/flutter/dart-ui/FrameTiming-class.html) recommends profile/release timing because debug timings can differ materially; [`SchedulerBinding.addTimingsCallback`](https://api.flutter.dev/flutter/scheduler/SchedulerBinding/addTimingsCallback.html) is the supported framework callback used here.

The PDF's proposed values (cold startup <= 2 s, touch feedback <= 100 ms, 60 FPS, navigation animation 300–350 ms) remain proposed targets, not measurements.

## Hotspot API constraint

Android's AOSP Soft AP documentation notes that some Soft AP APIs are system APIs restricted by permissions to Settings/system components; the tethered `registerSoftApCallback` route is marked `@SystemApi` and requires system-level permissions. The implementation therefore does not use hidden/reflection APIs or infer hotspot OFF from a missing interface. The manual UNKNOWN fallback is retained, while the actual session start checks for a usable local LAN address. Device-specific verification remains necessary. See [AOSP Wi-Fi hotspot / Soft AP API](https://source.android.com/docs/core/connect/wifi-softap) and [Android 35 WifiManager source](https://android.googlesource.com/platform/prebuilts/fullsdk/sources/+/refs/heads/main/android-35/android/net/wifi/WifiManager.java).

## Source validation still required

- `flutter pub get`, `flutter analyze`, `flutter test`, and `flutter build apk --release` on a machine with the required Flutter/Android SDK.
- Real-device tests for every acceptance check on pages 2–10 of the supplied PDF.
- Before/after cold/warm launch, frame timing, CPU/RAM, battery, thermal and long-session measurements.
- Camera permission, OEM hotspot behavior, foreground notification lifecycle and translated-call end-to-end checks.

## Source-check results for this revision

The combined source-check script completed successfully: 127 Translation Gateway tests, 28 Calling Gateway tests, 9/9 UIUX source checks, 21 Direct-Only checks, 20 V6 integration checks, 21 Build 24 architecture checks, Audio Share source-lock verification, and Kotlin policy checks passed. These are automated source/gateway checks only.

Flutter/Dart analysis, Flutter widget tests (including the added UIUX widget tests), Android APK compilation and physical-device validation were not run because the Flutter SDK/Android build environment is unavailable in this workspace.

No APK build or physical-device validation is claimed by this source-only package.
