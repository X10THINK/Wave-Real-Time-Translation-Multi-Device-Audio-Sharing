/// Public Supabase client settings from the user's ZIP A.
////
//// This file intentionally contains only the project URL and publishable
//// client key. NEVER put service_role, sb_secret_, Google OAuth client
//// secrets, API provider keys, or other private credentials here.
////
//// --dart-define=WAVE_SUPABASE_URL=... and
//// --dart-define=WAVE_SUPABASE_PUBLISHABLE_KEY=... override these defaults.
abstract final class WavePublicAuthDefaults {
  static const url = "https://zmxsmzenmpyniwhsxhkj.supabase.co";
  static const publishableKey = "sb_publishable_b7FwLIAH_UHs19srvMeOnA_zxuCEnUH";
}
