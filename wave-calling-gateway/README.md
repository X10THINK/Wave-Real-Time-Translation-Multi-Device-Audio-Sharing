# WAVE Calls — Dedicated Translated-Call Gateway

This folder is the standalone call service source corresponding to the Flutter app's `WAVE_CALL_TRANSLATE_URL` endpoint. It is intentionally separate from the WAVE Audio Share LAN/Mesh transport and from the group-media `/v1/room-live` service.

## Install and configure

Use Python 3.12 or 3.13. From this folder:

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r requirements.txt
```

Set these environment variables on the gateway host (server-side only):

- `WAVE_TRANSLATION_PROVIDER=gemini`
- `GEMINI_API_KEY` (or `GOOGLE_CLOUD_PROJECT` for the supported ADC setup)
- `GOOGLE_CLOUD_LOCATION=global`
- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`
- `SUPABASE_SERVICE_ROLE_KEY`

See `.env.example` for the names. Never copy the service-role key or Gemini key into Flutter source or `--dart-define` values.

## Run

```powershell
.\start_call_gateway.ps1 -Port 8011
```

The app connects to `wss://YOUR_HOST/v1/call-translate/{call_id}`. Terminate TLS at a secured reverse proxy. Run exactly one Uvicorn worker because the active call rooms are held in process memory.

## Targeted tests

```bash
./RUN_CALL_GATEWAY_TESTS.sh
```

## Latency behavior in this source

- Two persistent Gemini Live direction sessions open concurrently.
- 16 kHz mono PCM16 microphone frames are 20 ms / 640 bytes.
- Gemini 24 kHz mono PCM16 output is relayed as 20 ms / 960-byte frames.
- The first generated output frame is forwarded immediately; subsequent frames are paced by PCM duration.
- Gateway output queue is bounded to 600 ms and applies backpressure instead of discarding accepted audio.

This folder contains source and tests only. No deployment was performed.
