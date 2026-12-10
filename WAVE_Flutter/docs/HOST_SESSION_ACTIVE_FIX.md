# WAVE — Host error fix (2026-11-14)

## Symptom

`PlatformException(WAVE_NATIVE, Stop the current active session first, null, null)` when tapping **Start Network** for Host.

## Root cause in the prior source

`MainActivity.kt` rejects `start` while either of the native `MeshRuntime` / `LanRuntime` engines is active. Native engines can outlive an Activity or a Flutter UI navigation stack because the foreground service runs separately. Meanwhile `InMemorySessionRepository` was recreated and could lose the active room metadata. Returning to the setup screen or pressing Start twice then tried to create another native session.

## Fix included

1. Recover network mode and session metadata from the running native engine whenever Android recreates the Activity; persist original method and feature as metadata in Android SharedPreferences.
2. Reconstruct the active UI session from live native state when Flutter launches, rather than mistakenly showing no active rooms.
3. Check native engine state before entering the flow and again just before starting a new Host or Receiver. Resume an existing matching room. If an unrelated existing room occupies the engine, offer an explicit **Stop & Start New** confirmation. Never silently kill a live session.
4. Prevent a second rapid tap on **Start Network** during an asynchronous start operation.
5. Return a specific native `SESSION_ACTIVE` error if a second start still races past Flutter guards.

## Quick workaround on older build

- Pull down Android notifications and use **WAVE → Stop session** (or WAVE Sessions → End Session if available).
- Reopen the app, then create the Host session once.
- Do **not** clear app data unless you intentionally want to erase its preferences.

## Re-test on patched build

- Build and install a new APK. Reinstalling the *old* APK will not include the fix.
- Start Host A, press Start only once. Confirm Host Lobby appears.
- Back out through previous screens, return to Host setup, and press Start again: the existing session should open without a second native start.
- Force an Activity recreation or open the ongoing notification: the same active room should appear in Sessions (the native engine must still be running).
- Try creating a different room while one is running: the app should ask before stopping the existing one.
- End the current room explicitly, then start a new one.
- Repeat for Wi-Fi, Hotspot and Bluetooth; this patch is not a guarantee of successful radio linking or audio latency.

## Verification scope

Offline static source audit and standalone Kotlin protocol checks passed. Android APK build and physical-device testing have **not** been performed in this environment because Flutter and Android SDK tooling are unavailable.
