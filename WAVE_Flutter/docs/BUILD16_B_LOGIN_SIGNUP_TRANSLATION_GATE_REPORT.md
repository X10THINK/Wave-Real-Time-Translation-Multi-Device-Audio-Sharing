# WAVE Build16 A UI + B Account Sign-in / Translation Gate (6.3.5+17)

## User-approved changes

- **Source A is the starting project.** The original Home, Glass navbar, Music/Video Player, Audio Share/Wi-Fi/Hotspot/Bluetooth native engine, QR and Account/Payments preview Dart code and branding are preserved byte-for-byte.
- **B-style real Supabase authentication is now wired into A.** Google OAuth and passwordless Email OTP/magic-link sign-in support account creation (`shouldCreateUser: true`). Both authentication repository and view model were already identical in A and B; B's WaveLoginScreen layout is reused with contextual sign-in language.
- **On tapping Live Translate**, a user who is not signed in with a **full non-anonymous account** sees WAVE sign-in/create-account before entering the Transport/Role/Translation flow. On success the intended flow continues. Cancelling or failing sign-in does not enter Translation. Host and Receiver follow the same gate. Returning to an active Translation room also checks sign-in.
- **Audio Share has no sign-in requirement.** The app still starts with A's splash/onboarding → Home. There is **no B-style mandatory global login at app launch**, since it would conflict with free Audio Share.
- **Settings → My Account** now uses the same actual Supabase auth state, gives Google/Email sign-in when signed out, and offers account status + Sign Out when signed in. A's Payments/Credits preview and underlying preview account widgets are still present and unchanged, but Settings no longer presents fake preview login as real login.
- **B's Supabase-first Translation provider setting** is adopted. B's existing models, chat/room flow, speech helpers and auth repositories were substantially shared with A. A's newer secure room-access check, Host-only native captions and cloud reply authorization are retained: removing those safeguards to copy B literally would break security or falsely suggest native receiver-to-host captions work.

## Actual modified existing source files

1. `lib/app.dart` — optional application-wide auth state, without app-start login gate
2. `lib/features/auth/presentation/views/login_screen.dart` — B look and Google/Email actions, full-account authorization and contextual text; no anonymous pass-through
3. `lib/features/session_flow/flow_coordinator.dart` — Translation-only sign-up/login gate before start/re-entry/resume
4. `lib/features/settings/presentation/settings_screen.dart` — real account/sign-out entry preserving A settings styling and billing
5. `lib/features/translation/data/config/translation_configuration.dart` — B's default Supabase translation provider
6. `pubspec.yaml` — source version 6.3.5+17

All other existing Source A files have exact SHA-256 baselines stored in `docs/BUILD16_A_UI_B_AUTH_MERGE_MANIFEST.json`. No Kotlin files changed.

## Backend configuration required for actual authentication

Compile with non-secret public Supabase project URL and publishable key, for example:

```sh
flutter pub get
flutter run --dart-define=WAVE_SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=WAVE_SUPABASE_PUBLISHABLE_KEY=sb_publishable_YOUR_KEY \
  --dart-define=WAVE_AI_PROVIDER=supabase
```

For actual Google sign-in, configure Google OAuth in Supabase Authentication. For email links, configure the email provider/templates and allowed redirect URL `com.x10think.wave://login-callback/` in Supabase. The Android Manifest already defines the matching callback intent filter. **Never put an OpenAI API key or Supabase service-role key in the Flutter app.** Cloud Translation also requires the `openai-realtime-token` and `translation-room-access` Supabase functions, verified room membership/RLS, and OpenAI credentials in server-side secrets.

The B screen does **not** implement a real email/password signup. It uses **Google OAuth and passwordless email link**, where unknown emails can create an account. Original A password/login/signup layouts are previews only and were not relabeled as working backend signup.

If Supabase is not configured, Home/Audio Share still work, but tapping Translate explains that real sign-in is unavailable; no unauthorized translation session is opened.

## Verification done

- Python translation gateway tests: 62/62 passed.
- Preserved-A-source SHA-256 manifest and static login/navigation/source checks performed.
- ZIP CRC/integrity check performed.
- **NOT RUN**: Flutter analyze/test, Android/Gradle/APK build, actual Google OAuth callback, email links, Supabase production deployment or real-device translation (Flutter/Android SDK not available here). Do not claim production-ready auth.

## Test matrix to execute on Android

1. Fresh install with Supabase configured: Home opens without mandatory login; Audio Share Host/Receiver still accessible as guest/signed out.
2. Tap Live Translate while signed out: B-style WAVE sign-in/create-account page opens before Wi-Fi/Bluetooth/Hotspot/Role; back/cancel does not enter Translation.
3. Tap Google sign in: browser OAuth flow returns via Android `com.x10think.wave://login-callback/`; view-model transitions to `hasFullAccount`, next Translation screen opens.
4. Tap Email: send link to new and existing address; new-user signup and existing-user login return to app and continue to Translation.
5. Anonymous account is **not** considered authenticated for Translation; both Host and Receiver are gated.
6. Settings My Account: sign in, show email, sign out; Audio Share still works; Translation re-prompts afterward.
7. Once signed in, start/stop/rejoin Translation, verify `translation-room-access`, real backend captions, receiver reply permissions and cancellation.
8. Compare approved A Home/Glass Navbar and Music/Video screenshots and verify no visual regressions.
