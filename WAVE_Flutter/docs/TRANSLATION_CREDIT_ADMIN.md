# Translation credit administration

Google Gemini billing and WAVE translation minutes are separate controls.
Gemini billing pays Google for provider usage; WAVE authorizes microphone
processing with `public.wave_translation_wallets.remaining_ms` in Supabase.

Grant test credit from a protected administrator machine only:

```powershell
.\translation_gateway\scripts\grant_translation_credit.ps1 `
  -UserId '<Supabase auth user UUID>' `
  -Minutes 60
```

The script reads `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` from the
Windows user environment. Never bundle the service key in Flutter, an APK,
source control, or a client-side payment flow.

Production purchases still require a verified payment webhook that credits
the wallet idempotently after payment confirmation. The current app checkout
screens are previews and do not post wallet credit.
