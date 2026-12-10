# WAVE Build 26 — Source Candidate

**Version:** `6.3.7+26`  
**Base:** Supplied `WAVE_Build_25_Download (1).zip`

Build 26 applies the user-approved Android notification, media/lock-screen, one-to-one call notification, floating quick-control and splash-transition requirements while preserving the existing Audio Share and translation/call audio pipelines.

## Main additions

- Separate Audio Share, Live Translation and WAVE Calls notification identities/channels.
- Audio Share MediaSession/MediaStyle lock-screen player, with embedded artwork when the WAVE-owned media file provides it.
- Incoming and ongoing one-to-one WAVE Calls notifications and a call foreground service.
- Draggable, edge-snapping, position-persisted floating controls for Audio Share Host/Receiver and WAVE Calls.
- Android overlay, notification and battery-settings guidance; no AccessibilityService is registered.
- Native Android splash is visually blended into the retained Flutter WAVE splash.

## Source checks

From `WAVE_Flutter/` run:

```bash
bash RUN_TRANSLATION_CHECKS.sh
```

The suite covers 131 translation-gateway tests, source audits, the Build 26 notification/overlay audit, protected audio-source hash verification and pure Kotlin policy tests. When Flutter and Android SDK are installed, the script also runs Flutter analysis/tests and builds a debug APK.

## Important validation limits

The packaging environment used for this source candidate did not have Flutter/Dart or Android SDK installed. Therefore no APK was built, and no physical-device tests were performed. Notification/CallStyle behavior, overlay permission, TalkBack, battery management, MediaSession and OEM status-bar/lock-screen presentation still require Android 12–16 device validation.

Android controls the actual status bar and lock-screen layout. WAVE uses MediaSession/MediaStyle so compatible Android/OEM builds may surface a compact media activity; a third-party app cannot draw an arbitrary persistent custom status-bar pill. External app song metadata/artwork is not readable by default, so WAVE shows generic Audio Share identity for device-audio capture.
