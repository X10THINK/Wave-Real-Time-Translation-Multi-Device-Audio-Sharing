# WAVE 6.3.7+26 — Notifications, Lock Screen and Floating Controls

Build 26 is based on the supplied WAVE Build 25 source ZIP. The Audio Share transport/audio engine, Live Translation processing/gateway and translated-call audio pipeline are intended to remain unchanged; this build adds Android notification, media-session, call lifecycle, floating-control and startup presentation work.

## Implemented source changes

### Feature-specific notifications
- Audio Share and Live Translation use separate ongoing notification channels, IDs, monochrome small icons and feature labels.
- Audio Share notification shows the room, Host/Receiver role, transport and connected-device count. Host actions include microphone mute, shared playback pause/resume, opening the room and stopping the session; Receiver actions include local pause/resume, opening the room and leaving.
- Live Translation keeps a basic ongoing notification with the language pair (when provided), role, transport and connected count. It does not get a custom floating UI or a custom media-player/lock-screen design.
- WAVE Calls has separate incoming and ongoing CallStyle notifications. Ongoing calls are one-to-one and expose mute, speaker and end actions. The notification is tied to a microphone foreground service while the call is accepted.

### Audio Share media / lock-screen experience
- The Media3 media session now uses a dedicated public lock-screen channel, WAVE notification icon and WAVE Audio Share branding while an Audio Share room is active.
- Embedded artwork is extracted asynchronously for WAVE-imported media when the media file contains artwork. Track title and artist remain metadata fields.
- Android MediaSession/MediaStyle is used for lock-screen media controls. When device-audio capture is shared, WAVE creates a lightweight media session for the WAVE share status; this does not read the third-party player's title/artwork.
- Media playback is not automatically stopped when the app task is swiped away while an active Host is sharing WAVE's imported media.

### Floating Quick Controls
- One shared native overlay controller provides a compact WAVE bubble and expanded controls for Audio Share and one-to-one Calls.
- Bubble/panel can be dragged, snaps to the nearest screen edge and persists its position.
- Tap expands/collapses; the close control hides the overlay only and does not stop the session.
- Audio Share Host: mic, pause/resume, devices and stop. Receiver: volume, devices and leave.
- Calls: mute, speaker and end.
- Live Translation's former custom floating overlay path is no longer registered or invoked.
- Overlay is shown on user backgrounding only when Android's `SYSTEM_ALERT_WINDOW` permission is already granted. Settings provides an explanation and route to the system permission page.

### Android lifecycle and settings
- Notification permission is requested before native room startup where Android supports runtime notification permission; declining it does not block the room engine.
- Active Audio Share and Calls keep their foreground service while the Flutter Activity is backgrounded. Returning to WAVE hides the overlay.
- Settings now links to notification permission, display-over-other-apps permission and Android battery optimization settings. WAVE does not request an automatic battery exemption and does not register an AccessibilityService.
- Overlay controls include content descriptions and accessible control labels; this is not a replacement for TalkBack/device testing.

### Splash
- The separate branded native splash is visually suppressed by a transparent Android 12+ system splash icon and a light background that blends into the retained Flutter WAVE splash.
- Android 12+ still requires an OS-controlled launch splash; it cannot be removed completely by an app. The intent is to avoid a second distinct branded splash screen.

## Platform limitations

- Android/OEM controls the status bar and lock-screen media presentation. A third-party app cannot draw an arbitrary persistent custom pill directly into the status bar. WAVE uses a MediaSession/MediaStyle notification so supported Android/OEM builds may surface the compact media activity/chip.
- For audio captured from another app, Android does not expose that app's song title/artist/artwork to WAVE by default. WAVE therefore shows its own Audio Share session identity unless WAVE itself owns the media item. No Notification Listener permission is requested.
- Lock-screen notification visibility is subject to the user's Android privacy settings and notification-channel settings.
- Overlay permission is special access controlled by Android. Without it, WAVE falls back to notifications; sessions must still work.
- Battery optimization settings are user-controlled and OEM-specific. Foreground services improve background continuity but cannot guarantee survival through force-stop, aggressive OEM process management, device shutdown or revoked permissions.

## Verification status

Source-level checks are included in `tools/verify_build26_notifications.py` and the combined source-check script. The current execution environment does not include Flutter/Dart SDK or Android SDK, so Flutter analysis, Android Gradle compilation, APK generation and physical-device validation have not been completed here. The new native overlay, notification permission flow, CallStyle actions, MediaSession behavior and OEM-specific status-bar presentation must be validated on Android devices before release.
