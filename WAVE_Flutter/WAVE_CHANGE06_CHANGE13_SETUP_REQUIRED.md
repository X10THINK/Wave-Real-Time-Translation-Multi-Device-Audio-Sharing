# Additional setup required for two approved WAVE changes

## CHANGE 06 — Video upload progress

No video upload pipeline exists in the supplied WAVE 6.3.7+21 source. The Video Player selects and opens local media through Media3; this is not an upload. Do not derive a percentage from buffering or metadata preparation. The approved UI should be connected when a real uploader/transfer task exposes `bytesTransferred` and `totalBytes`.

## CHANGE 13 — Process-dead incoming WAVE calls

The source now contains Android CallStyle notifications and accept/decline intent handling for calls detected by the existing WAVE incoming-call watcher. This covers the background state while the process and watcher remain alive. To wake a process that Android has killed, add:

1. A Firebase project with the Android package `com.x10think.wave` registered.
2. `android/app/google-services.json` from that Firebase project.
3. The Google Services Gradle plugin and Firebase Messaging SDK in the Android build.
4. FCM token registration and secure refresh/removal tied to the authenticated WAVE account/device.
5. A trusted server sender (e.g. Supabase Edge Function) using Firebase service-account credentials stored as server secrets, never in the app.
6. High-priority data messages containing a call ID and minimal caller metadata; the app must authenticate and fetch the call from the existing WAVE call backend before showing CallStyle.
7. Expiry, deduplication, accept/decline acknowledgement, missed-call handling and token invalidation.

Android 13+ notification permission and Android 14+ full-screen intent eligibility must be handled. Heads-up notification is the fallback when full-screen intent is not allowed. Android force-stop prevents FCM delivery until the user manually opens WAVE again.
