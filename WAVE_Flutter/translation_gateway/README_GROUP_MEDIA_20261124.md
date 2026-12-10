# Authenticated room-media gateway /v1/room-stream

This gateway is distinct from `/v1/stream`, the old MIC-only PoC. It is a **new source implementation requiring actual cloud setup**; 9 Python test cases exercise it with mock providers and mocked Supabase endpoints, not an actual paid API.

Run the same requirements bundled in `translation_gateway`:

```bash
cd translation_gateway
python -m pip install -r requirements.txt
export SUPABASE_URL='https://<your-project>.supabase.co'
```

Before starting the gateway, run the secret-safe preflight (it prints only
`OK`/`MISSING`, never credential values):

```powershell
cd translation_gateway
python -m pip install -r requirements.txt
$env:WAVE_TRANSLATION_PROVIDER = "gemini"
$env:GEMINI_API_KEY = "<AI-Studio-key>"
# GOOGLE_CLOUD_PROJECT is only needed for optional enterprise ADC auth.
$env:GOOGLE_CLOUD_LOCATION = "global"
$env:SUPABASE_URL = "https://<project>.supabase.co"
$env:SUPABASE_PUBLISHABLE_KEY = "sb_publishable_<value>"
$env:SUPABASE_SERVICE_ROLE_KEY = "<server-only>"
python -m gateway.config_check
.\start_gateway.ps1
```

Operational checks (no paid provider request is made):

- `GET /health/live` — process liveness only.
- `GET /health/ready` — environment readiness with boolean checks only; returns
  HTTP 503 while incomplete and never returns secret values.

For a physical Android phone, expose the gateway through an HTTPS/WSS endpoint
and configure only public connection values in Flutter:

```text
--dart-define=WAVE_ROOM_MEDIA_URL=wss://YOUR_GATEWAY/v1/room-live
--dart-define=WAVE_SUPABASE_URL=https://YOUR_PROJECT.supabase.co
--dart-define=WAVE_SUPABASE_PUBLISHABLE_KEY=sb_publishable_VALUE
--dart-define=WAVE_LOCAL_TRANSLATION_FANOUT=true
```

Never add `GOOGLE_APPLICATION_CREDENTIALS` or
`SUPABASE_SERVICE_ROLE_KEY` to Flutter arguments or source control.
export SUPABASE_PUBLISHABLE_KEY='<public-key>'
export SUPABASE_SERVICE_ROLE_KEY='<server-only>'
python -m uvicorn gateway.app:app --host 127.0.0.1 --port 8098
```

Terminate TLS at a secured reverse proxy to offer `wss://YOUR_HOST/v1/room-stream`; only `wss://` accepted by the Flutter client. Never use localhost or plain ws:// in a published APK. The Media WebSocket first packet must contain `{"type":"join","room_id":"WAVE1234","role":"host|receiver","access_token":"<current Supabase JWT>"}`. Only the gateway can call the server-side billing RPCs. The server revalidates Supabase membership/approval and language on every processed speech segment and before delivery.

**Not yet provided:** actual credit purchase/top-up provider; WebSocket per-IP admission at reverse proxy; high-fidelity device audio output sync; authenticated local/offline relay for generated speech; process-death-resistant microphone Foreground Service; live Gemini 3.5 and Android hardware tests.
