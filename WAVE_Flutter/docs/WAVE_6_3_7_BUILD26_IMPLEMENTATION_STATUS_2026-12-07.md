# WAVE Build 26 — Implementation and Test Status

## Source implementation

- [x] Separate Audio Share / Live Translation notification channels and icons.
- [x] Audio Share notification actions and Host/Receiver details.
- [x] Live Translation basic notification; no custom translation floating UI.
- [x] Media3 WAVE-branded media notification and asynchronous embedded-artwork lookup.
- [x] External device-audio MediaSession status for Audio Share (generic metadata only).
- [x] One-to-one incoming and ongoing WAVE Calls CallStyle notifications.
- [x] Call foreground service and active-call notification action bridge.
- [x] Shared draggable Audio Share / Calls floating overlay, edge snap and persisted position.
- [x] Overlay permission, notification permission and battery-settings entry points.
- [x] Android 12+ system splash visually blended into the retained Flutter WAVE splash.
- [x] Build version updated to `6.3.7+26`.

## Checks

- [x] Build 26 source acceptance audit.
- [x] Existing approved UI source acceptance audit.
- [x] Full combined source test suite: 131 Python tests passed; all Build 26, approved-UI, Direct-Only, V6, UIUX, hard-lock and pure Kotlin policy checks passed.
- [ ] Flutter `pub get`, `analyze`, and `test`.
- [ ] Android Gradle debug/release APK build.
- [ ] Android 13+ notification permission tests.
- [ ] Android 12–16 overlay permission, drag/snap and TalkBack tests.
- [ ] Audio Share: imported-media lock-screen controls and embedded artwork tests.
- [ ] Audio Share: device-audio capture media session tests across OEMs.
- [ ] Calls: incoming/ongoing notification actions, lock-screen and background microphone tests.
- [ ] 30–60 minute background, battery, thermal and reconnect tests.

The current build environment does not have Flutter/Dart or Android SDK installed. Therefore Flutter analysis/tests and Android Gradle/APK compilation could not run. The source changes are packaged as a Build 26 source candidate, not a device-verified APK or production release.
