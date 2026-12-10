# WAVE 6.3.7 build 21 — Combined Approved UI/UX + Translated Calling Latency Source Update

**Date:** 2026-12-02  
**Source baseline:** `WAVE_6.3.7+21_Calls_Aqua_Exact_Reference_UI_Source_2026-12-01(1).zip`  
**Combined with:** translated-calling latency patch prepared from the matching WAVE 6.3.7+21 source archive.  
**Product:** WAVE — ZAEROX / X10 THINK.

## Scope

This archive combines the user's approved WAVE UI/UX and functional changes (CHANGE 01–15) with the translated-calling audio latency source fixes. It retains the existing Flutter project, WAVE aqua theme, reusable components, original assets, local-network Audio Share, Live Translation, WAVE Calls, media playback and billing/provider code. It is a source update only.

- No APK was built.
- No gateway was deployed.
- No release signing or publishing was performed.
- The supplied Windows `D:\app\...` paths and APK were not directly accessible; the uploaded source archives were used.

## Approved UI/UX changes

| Change | Source status | Notes |
|---|---|---|
| 01 — Navigation replacement | Carried forward | WAVE Calls replaces the left Audio Share tab; Home and Sessions remain. |
| 01A — WAVE Calls aqua UI | Carried forward | Existing aqua Calls screens and approved components retained. |
| 02 V2 — Greeting-area audio player | Cancelled | Greeting remains static; player controls are in the Music Player card. |
| 03 — Remove information cards | Carried forward | Static device-limit information card removed. |
| 04 — Remove Theater setup | Carried forward | Theater setup UI/native bridge references removed. |
| 05 — Live Translation UI | Implemented in source | Shared Host/Receiver room/chat presentation and text cleanup; translation controller/provider retained. |
| 06 — Video upload progress | **Blocked** | The source has local file selection and Media3 playback but no video upload/transfer operation or byte-progress callback. No fake percentage was added. |
| 07 — Fixed Live Preview | Implemented in source | Preview stays fixed while customization controls scroll below it. |
| 08 — Smart Music Player card | Implemented in source | Home card reflects real Media3 playback and offers previous/play-pause/next/stop when a library queue is available. |
| 09 — Home simplification | Implemented in source | No-active-session card removed; greeting remains visible and static during playback. |
| 10 — Smart Back Navigation | Implemented in source | Main Calls/Sessions tabs return Home; Home is root; nested flow screens use their route-specific back handling. Device gesture verification remains pending. |
| 11 — Background notifications/floating controls | Implemented with Android permission/OS requirements | MediaSession, Audio Share/Translation ongoing notification, and optional translation overlay controls added. OS/OEM background restrictions still apply. |
| 12 — Android external file sharing | Implemented in source | Single-file `ACTION_SEND` audio/video MIME handlers added; content URI passed to WAVE media flow without broad storage permission. |
| 13 — Background/lock-screen incoming calls | **Partially implemented; FCM setup required** | CallStyle/lock-screen/heads-up notification path and accept/decline handling are added for calls detected while the app process/watcher is alive. Process-dead wake requires Firebase/FCM config and a trusted backend sender not supplied in the source. Android force-stop blocks push delivery until the app is manually opened. |
| 14 — Splash/animations | Implemented in source | Android splash branding aligned with WAVE; duplicate visual launch effect reduced; splash-to-Home and route/tab/control animations refined. Native exit animation remains OS-controlled. |
| 15A — Live Translation refinements | Implemented in source | Receiver chat/message presentation follows Host structure; text cleanup; Wi-Fi/Bluetooth/Hotspot mode labels remain. |
| 15B — Audio Share refinements | Implemented in source | Host QR page hides Room ID/network detail labels and connected-device list; secure QR/invite payload and join/network logic remain. Receiver live screen hides connected-device list and unnecessary explanatory content. |
| 15C — Host & Media refinements | Implemented in source | Host media screen hides Connected Devices while retaining Participants and Session Details entry points; Session Details retains only End/Leave action; Albums/Folders use actual device-library grouping; Music Player Audio Share panel removed; Video Player speed control removed. |
| 15D — Receiver refinements | Implemented in source | Adaptive Relay explanatory panel, local pause/volume explanatory text and routine buffering messages removed. Audio Listening, local controls, relay behavior, buffering recovery and critical connection alerts remain. |

## Translated calling latency changes

- Caller and callee Gemini Live sessions are opened concurrently. `peer_ready` and initial billing wait until both are ready; failed/timeout/cancelled setup cleans up both sessions.
- Persistent direction-specific Gemini Live sessions are retained for the call lifetime.
- 16 kHz mono PCM16 mic audio is assembled into 20 ms (640-byte) frames and streamed continuously; no fixed sentence timer or per-frame new translation request is introduced.
- Gemini 24 kHz mono PCM output is split into 20 ms frames. First output is forwarded immediately; later provider bursts are paced by PCM duration with bounded gateway backpressure.
- One native 24 kHz mono PCM16 AudioTrack player is initialized per call and reused. Initial startup prebuffer is 140 ms; native pending audio is duration-bounded.
- Dart and native queue logic is bounded, preserves frame order and exposes queue/underrun metrics. Queue-full is retried without silently dropping accepted frames.
- Setup, mic frame, first Gemini output, relay, playback queue, AudioTrack timestamp, peak queue and underrun metrics are separated. AudioTrack command acceptance is not reported as actual speaker playback time.
- Existing Audio Share LAN/Mesh transport is not used for translated-call audio. Provider selection, billing, consent, mute/speaker controls and translated-only receiver audio are retained.

## Verification completed in this environment

- Bundled call gateway test suite: **127 passed**.
- Standalone `wave-calling-gateway` targeted tests: run separately; result is recorded in the combined test-results file.
- Kotlin `CallPcmQueuePolicyTest`: passed.
- Source-level UI/UX acceptance checks: passed.
- General WAVE source audit: passed.
- Python syntax checks for changed call-gateway modules: passed.
- XML parsing for Android manifest/style resources: passed.
- ZIP integrity check: performed on final archive.

## Not verified / remaining work

- Flutter/Dart SDK and Android SDK were not available here: `flutter analyze`, Flutter widget tests, Gradle/Kotlin Android app compilation and APK generation were not run.
- No two physical phones were available. Real call setup time, mic-to-first-Gemini-audio, first-packet-to-speaker timing, peak live queue duration and actual device underrun counts remain unmeasured.
- CHANGE 06 cannot display a truthful upload percentage until a real video upload/transfer pipeline exposes `bytesTransferred` and `totalBytes`.
- CHANGE 13 requires Firebase project configuration, Android `google-services.json`, Firebase Messaging dependency/plugin, authenticated device-token registration, and a trusted server-side FCM sender with credentials stored as server secrets. No credentials were invented or embedded.
- Android 13+ notification permission, Android 14+ full-screen intent eligibility, overlay permission, foreground microphone restrictions and OEM battery policies require real-device verification.

## Developer-PC verification

From `WAVE_Flutter`:

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

The APK build is deliberately left to the user/team. Gateway deployment is also deliberately not performed.
