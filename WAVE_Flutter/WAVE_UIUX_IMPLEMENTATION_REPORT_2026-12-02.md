# WAVE UI/UX & Functional Changes — Implementation Report

**Source baseline:** `WAVE_6.3.7+21_Calls_Aqua_Exact_Reference_UI_Source_2026-12-01.zip`  
**Implementation date:** 2026-12-02  
**Product:** WAVE — ZAEROX / X10 THINK  
**Rule:** Preserve the existing WAVE aqua theme, shared components, assets, navigation structure and working audio/network/translation/calling engines. Do not replace the app with a new design system.


> **Combined-source note (2026-12-02):** This report is now included in the combined WAVE archive together with the translated-calling latency patch. The merged `MainActivity.kt` retains both the Android UI/notification/share channels and the native translated-audio player channel. The Host QR lobby's connected-device panel is also hidden per CHANGE 15B. See `docs/WAVE_COMBINED_IMPLEMENTATION_REPORT_2026-12-02.md` and `docs/WAVE_COMBINED_TEST_RESULTS_2026-12-02.txt` for final combined scope and verification.

## Change status

| Change | Source implementation status | Notes |
|---|---|---|
| 01 — Navigation replacement | Carried forward | Left navigation destination is WAVE Calls; Home and Sessions remain. |
| 01A — WAVE Calls aqua UI | Carried forward | Existing Calls history, dial pad, incoming and in-call screens retained. |
| 02 V2 — Greeting-area audio player | Cancelled and removed | Home greeting is static again; playback controls belong only in the Music Player card. |
| 03 — Remove information cards | Carried forward | Approved information-card cleanup retained. |
| 04 — Remove Theater setup | Carried forward | Theater setup UI/flow remains removed. |
| 05 — Live Translation UI | Implemented in source | Receiver join copy simplified; in-room screen uses a shared Host/Receiver chat layout, status card, QR action, consent and audio/caption controls. Existing translation controller is retained. |
| 06 — Video upload progress | **Blocked by missing upload flow** | The baseline source has local video file selection and Media3 playback, but no video uploader or byte-transfer operation. No fake percentage is shown. See the blocker note below. |
| 07 — Fixed Live Preview | Implemented in source | Preview stays fixed; theme and display controls scroll independently below it. |
| 08 — Smart Music Player card | Implemented in source | Home card is full-width, reflects actual Media3 playback state and offers previous/play/pause/next/stop. Stop clears the active media item and returns the card to idle. |
| 09 — Home simplification | Implemented in source | Removed Home “No active session” card; greeting remains visible during playback; no player hero in greeting area. |
| 10 — Smart Back Navigation | Implemented in source | Calls/Sessions main tabs return to Home; Home is the exit root; session setup pages can return directly Home; ordinary nested routes pop step-by-step. |
| 11 — Background notifications & floating controls | Implemented in source with OS permission requirements | MediaSession metadata/queue, Audio Share/Translation foreground notification, session quick-controls entry, translation overlay bubble and microphone foreground-service promotion added. |
| 12 — Android external file sharing | Implemented in source | Android `ACTION_SEND` filters for `audio/*` and `video/*`; audio opens Play Now / Audio Share choices; video opens WAVE Video Player. Uses content URIs without broad storage permission. |
| 13 — Background & lock-screen incoming calls | Partially implemented; FCM setup required | Android CallStyle, lock-screen/heads-up notification, accept/decline intents and background watcher integration added. Calls can be surfaced while the app process and watcher remain alive. A server push is still required to wake a process that Android has killed or the user has force-stopped. |
| 14 — Splash & animations | Implemented in source | Android launch splash now matches WAVE aqua branding; Flutter splash-to-Home transition shortened; shared route and card-press transitions added. Native Android controls the final app-exit transition. |
| 15A — Translation refinements | Implemented in source | Host/Receiver use the same message-bubble layout; connection mode and translation status remain. |
| 15B — Audio Share refinements | Implemented in source | Removed Room ID / Host Network labels from Host QR card and connected-device lists from the relevant Host/Receiver panels. QR and network logic remain. |
| 15C — Host & Media refinements | Implemented in source | Session Details retains only End/Leave Session; connected-device row removed; Albums/Folders now group real device-library tracks; Music Player Audio Share card removed; Video Player speed control removed. |
| 15D — Receiver refinements | Implemented in source | Removed Adaptive Relay explanation and local pause/volume explanatory text; suppresses routine buffering notices while preserving Audio Listening, actual controls, relay behavior, recovery and critical alerts. |

## Explicit implementation blockers

### CHANGE 06 — Video upload percentage

The supplied source has no upload API, uploader state, upload task, or `bytesTransferred / totalBytes` callback for videos. It only opens local media through the Android Media3 service. Showing a percentage based on player buffering or file-open time would be misleading, so no fake upload percentage was added. Once the real video upload/transfer operation is identified or supplied, its actual byte progress can be wired to the approved compact progress UI.

### CHANGE 13 — Calls when the process is dead

The Android CallStyle notification and intent actions are implemented for calls detected by WAVE's signed-in incoming-call monitor. That monitor still depends on the app process running. To receive calls after Android kills the process or the user removes/force-stops the app, WAVE needs a push path (normally high-priority FCM data messages), a Firebase Android app configuration (`google-services.json` / Firebase project), a registered device token, and a trusted backend sender (for example a Supabase Edge Function with Firebase service-account credentials). Those credentials/configuration were not present in the supplied source, so true process-dead delivery is not claimed. Android force-stop also blocks push delivery until the user launches the app again.

## Verification

- Source archive integrity was checked before editing.
- XML manifest/style resources and source-level references were reviewed.
- A Flutter APK build / `flutter analyze` could not be run in this execution environment because the Flutter/Dart SDK and Android SDK toolchain are not installed here.
- Native Android changes therefore still require Gradle/Kotlin compilation and real-device verification.
- Required device checks: Android 13–15 notification permission, Android 14 full-screen intent behavior, overlay permission granted/denied, background Audio Share, background Live Translation microphone, lock-screen CallStyle, external audio/video sharing from at least two file managers, media notification previous/next, and back/gesture behavior across all main flows.

## Safe build steps on the project PC

From `WAVE_Flutter`:

```powershell
flutter pub get
flutter analyze
flutter build apk --debug
```

Then install the debug APK on physical Android devices and run the device checks above. Do not publish a release until the two blockers (real video uploader and FCM backend/configuration) are resolved or explicitly deferred.
