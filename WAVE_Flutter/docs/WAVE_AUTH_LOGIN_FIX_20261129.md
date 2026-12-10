# WAVE Auth Screen Fix — 29 Nov 2026

## Requested behavior
1. Settings > My Account: open WAVE Google / Email Sign In screen (no configuration-error toast).
2. Home > Live Translate: open the same Sign In / Sign Up screen when not logged in (no unavailable-error dialog).
3. After real Google/email authentication, return and continue the intended flow.
4. Audio Share stays available without authentication.

## Root cause and fix
The preceding merged source omitted the public Supabase client configuration
from ZIP A. WAVE had no AuthScope and showed the screenshot messages.
This fix restores ZIP A's public project URL + publishable key as built-in
app defaults (overridable by --dart-define). They are PUBLIC client values,
not server-side secrets. Supabase auth initializes during app startup.

AuthScope is now always present, including deliberately unconfigured builds.
For the unconfigured case, the login screen is still visible, but the
sign-in buttons are disabled and an inline setup explanation is shown.
There is no guest bypass for Live Translate.

## Dashboard requirements
- Enable Google provider and/or Email OTP in Supabase Authentication.
- Add the redirect URL:
  com.x10think.wave://login-callback/
  to Authentication > URL Configuration > Additional Redirect URLs.
- Add correct OAuth provider credentials to the server-side Supabase
  Dashboard. NEVER put OAuth client secret, service_role, sb_secret_,
  or a model provider API key in Flutter.

## Verification
- Flutter/Dart grammar parse and static source checks are possible here.
- Live login still requires Google/Email provider setup and a device test.
- No Android APK build from this environment.
- Wi-Fi, Bluetooth, Hotspot, native engine, Original Theme, Navbar,
  Music and Video Players are not touched by this fix.
