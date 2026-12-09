# WAVE Calls — 12-Digit Number + Encrypted Voice (MVP)

This ZIP uses the existing WAVE source as its base and adds **new** calling
modules. Existing WAVE Audio Share, translation engine, native Android
Kotlin, theme, audio/video players, assets and APIs are **not edited**.

## Included

- A stable 12-digit WAVE Number, assigned per registered Supabase user.
- Dial pad with copy/shareable WAVE Number.
- Supabase authenticated call setup, ringing, accept, decline and hangup.
- Server-side RPC authorization and RLS to limit user access to their calls.
- WebRTC microphone calls with DTLS-SRTP encrypted media.
- Mute, speaker and hangup controls.
- Foreground incoming call watcher while WAVE is open.
- Read-only native-running check to prevent WAVE Calls grabbing the mic
  while Audio Share/Translation is running.

## Exactly what changed

Existing files modified ONLY to add an optional calling feature entry:
1. lib/features/home/presentation/home_screen.dart
2. lib/core/navigation/main_shell.dart

All other existing source files retain their original bytes.

New module:
- lib/features/wave_call/wave_call_api.dart
- lib/features/wave_call/wave_call_media.dart
- lib/features/wave_call/wave_call_pages.dart
- lib/features/wave_call/wave_call_incoming_monitor.dart

New Supabase migration:
- supabase/migrations/20261130071337_wave_secure_number_calls.sql

New Flutter test:
- test/wave_call_numbers_test.dart

## Supabase deployment required

The new feature cannot work until the NEW SQL migration has been applied to
the corresponding Supabase project. It was NOT executed against your
production Supabase automatically.

From your project folder in VS Code, inspect the migration SQL and then
apply using your normal reviewed Supabase deployment process (Supabase CLI
linked project, or SQL editor). Do NOT deploy other unreviewed migrations.

This migration is **additive only**: three new tables, five new RPCs,
and row-level security policies. It does not modify your existing auth,
billing, Audio Share or Translation tables.

Sign in with Google or Email. The app automatically claims a 12-digit
number the first time its foreground incoming-call watcher runs. Each user
must have an active account and a number to receive WAVE Calls.

## Build (Windows)

1. Extract this ZIP.
2. Open WAVE_Flutter in VS Code.
3. Check that Flutter is installed under a path **without spaces**, e.g.
   C:\src\flutter (a previous build failed in a Flutter SDK path with spaces).
4. Run:

flutter pub get
flutter analyze
flutter test
flutter build apk --debug

APK: build\app\outputs\flutter-apk\app-debug.apk

## Calling / networking caveats

- These are **WAVE-to-WAVE internet calls**, not PSTN, SIM or emergency calls.
- Both phones need internet. The first-stage incoming watcher is active
  when WAVE is open; it does NOT support calls while the app is killed,
  background notifications, full Android Telecom integration, or ringtone.
- Voice transport uses standard WebRTC DTLS-SRTP. Server-side Supabase is
  trusted to deliver WebRTC signaling. No independent identity fingerprint
  verification or third-party cryptographic audit has been completed.
- A public STUN server is configured. On restrictive carrier NATs some calls
  will fail unless a TURN relay is provided.
- For a development test the calling module supports compile-time
  WAVE_TURN_URL, WAVE_TURN_USERNAME and WAVE_TURN_CREDENTIAL values.
  Do NOT hardcode long-lived TURN secrets into a production APK; provide
  short-lived credentials from a trusted authenticated server instead.
- No voice recording or media upload was implemented; SDP/ICE metadata is
  stored briefly in the new signaling table.
- Purging old signaling records, full notification handling, block lists,
  spam protection and production-scale rate limits need more engineering.
- The new code has not been built with the Flutter/Android SDK in this
  remote environment and has NOT been tested between actual phones.

## Verification performed

- 113/113 existing Python translation gateway unit tests passed.
- Dart/Kotlin grammar parsing passed with zero errors.
- New additive SQL migration parsed successfully (37 statements).
- All Kotlin native and all assets + Translation source were byte-identical
  to the previous supplied WAVE base; only 2 existing Flutter UI files edited.

WAVE Audio Share native engine is **completely unchanged**.

