# WAVE Tamil Speech → Live English Voice + Captions — source implementation

**Date:** 25 Nov 2026 · **Base:** `WAVE_Build16_DeepFix_AudioShare_HardLocked_OpenAI_V1_1_Source.zip`

## Requested behavior

A signed-in Host speaking Tamil should be able to leave the microphone ON while the Receiver sees incremental English captions **and hears translated English audio**, without waiting for the Host to toggle MIC OFF. Preserve every locked Audio Share/native/UI file.

## Implemented in this source package

1. `translation_gateway/gateway/openai_live_s2s.py` — NEW OpenAI dedicated `/v1/realtime/translations` WebSocket adapter, `gpt-realtime-translate`, target `en`. Uses documented `session.update`, continuously appends PCM audio (including silence), consumes `session.output_audio.delta` and `session.output_transcript.delta` without utterance chunking. Stateful conversion 16 kHz → 24 kHz reuses existing `gateway/audio.py`. Provider key remains on gateway, never APK. Error/backpressure limits and account-hashed safety identifier.
2. `translation_gateway/gateway/room_live_s2s.py` — NEW authenticated `/v1/room-live` media backend with Supabase JWT/approved-room checks, Host mic permission, one OpenAI session per `(speaker, target language, epoch)` independent of receiver count, per-receiver fan-out, source/room epoch checks, bounded receive queues and 200 ms PCM16 voice-frame packets. No raw speech is written to disk or database. Temporary upstream/auth outages fail closed. Provider errors use bounded retry backoff.
3. `translation_gateway/gateway/app.py` — registers `/v1/room-live` as a **separate** translation-only route; existing `/v1/room-stream` and legacy gateway tests unchanged.
4. `lib/features/translation_broadcast/group_media_controller.dart` — routes existing room-media URL to the live endpoint, handles `caption_delta` and `audio_delta` packets and resets epoch/sequence on reconnect/language switch. Reuses **existing Translation-owned** `DeviceTranslatedVoiceOutput` (`audio_stream_player`, native low-latency 24-kHz PCM). No Audio Share Kotlin or Flutter screens outside translation were edited.
5. `lib/features/translation_broadcast/translation_group_room_screen.dart` — live rolling English caption panel, using existing turquoise/pearl styling.
6. `supabase/migrations/20261125000000_translation_live_stream_settlement.sql` — service-role-only, idempotent settlement RPC with partial-second credit refunds. Separate charge per **active provider language stream**, not per Receiver. **Deploy required**.
7. `translation_gateway/gateway/test_openai_live_s2s.py` — mock WebSocket/provider contract tests for no MIC-OFF dependency, PCM+caption outputs, exact provider reuse, credit settlement, authorization and source-language constraints.

### Before → after

| Area | Before | New source behavior |
|---|---|---|
| Host MIC | `SpeechChunker` emits after pause or 5s; MIC OFF flush | PCM frames appended to provider continuously; no silence-end or MIC-OFF gate |
| Output | Serial STT → translate → complete MP3 TTS | OpenAI streaming PCM16 output deltas and separate rolling caption deltas |
| Receiver audio | `AudioPlayer` queues complete audio files | Existing Translation PCM AudioTrack plugin accepts small ordered 24k frames |
| Multiple English listeners | Segment grouping via complete voice assets | Singleflight long-lived per-speaker/target OpenAI session; same voice frames go to each eligible receiver |
| Short tail/credit | Whole-segment reserve/settle | Per-provider-stream 1s reservation, SQL adjusts to actual PCM milliseconds on stop; idempotent RPC |
| Audio Share | Existing engine | 172 hash-protected source files UNCHANGED |

## Backend and build setup (deployment not performed)

Prerequisite: Supabase schema/Edge Function from the existing source must already be deployed and work. Review/deploy the new SQL migration against the actual DB; use authenticated room memberships and fund the Host wallet securely. **Never** place service-role or OpenAI keys in an APK.

```bash
cd translation_gateway
python -m pip install -r requirements.txt
export OPENAI_API_KEY='server-only-secret'
export SUPABASE_URL='https://YOUR_PROJECT.supabase.co'
export SUPABASE_PUBLISHABLE_KEY='YOUR_PUBLISHABLE_KEY'
export SUPABASE_SERVICE_ROLE_KEY='SERVER_ONLY_SECRET'
python -m uvicorn gateway.app:app --host 127.0.0.1 --port 8000
```

Expose through a TLS-terminating reverse proxy over **wss**; clients need a valid certificate. The Flutter source accepts `--dart-define=WAVE_LIVE_ROOM_MEDIA_URL=wss://YOUR_HOST/v1/room-live`. Existing `WAVE_ROOM_MEDIA_URL` ending `/v1/room-stream` is routed to `/v1/room-live` for this Translation screen. Supabase Flutter defines from the original project are separately required.

```bash
python tools/verify_audio_share_hard_lock.py
cd translation_gateway && python -m pytest -q
```

## Critical limitations / release gates (not concealed)

- **Tamil input is NOT on OpenAI's currently published confirmed language list.** English target output is supported, but this account's real Tamil speech recognition, interpretation quality and latency **must** be tested using the actual OpenAI model. No API key or deployed provider connectivity was available in this environment. There is NO guarantee of reliable Tamil→English voice today.
- Although this implements a separate streaming PCM+caption gateway and Flutter receiver path, **the current Receiver uses a secure WebSocket to the cloud gateway**, not the locked Wave native local packet/relay path. Internet-off Receiver and Bluetooth relay delivery are **NOT implemented** by these changes. Modifying the native Audio Share engine requires explicit permission; a Translation-only native adapter remains a separate task.
- English output is the supported proof target. Reverse `English → Tamil` voice and Sinhala output are **not enabled** on this OpenAI-specific live adapter; the client shows an honest unsupported-language state rather than fake audio.
- No actual Android APK compilation, OpenAI request, Supabase deployment, microphone hardware, speaker measurements or physical phone testing were possible here. Real simultaneity, PCM playback stability, provider speech quality and P50/P95 lag remain **UNVERIFIED**.
- Billing gateway counts actually forwarded input PCM time per output-language provider stream and refunds unused reservation capacity. Provider invoice reconciliation/idle metering and distributed process crash recovery need production verification.
- Stream snapshot authorization has up to ~0.5s recheck interval, and gateway rooms remain single-process in memory. These are NOT production-grade instant revocation or multi-instance coordination guarantees.
- Source path for legacy `SpeechChunker` remains for backwards compatibility but it is **not** the new live route. The approved WAVE V1.1 S2S acceptance tests (S2S-A through F) have **not** been passed on real devices.

## Tests and non-translation lock

Run pytest in `translation_gateway`: 96 tests pass (84 preexisting + 12 new mocked streaming tests), no network and no real vendor access. The hard-lock verifier confirms 172 protected original files unchanged. Flutter and Kotlin builds were not run because Flutter/Android toolchain is unavailable in this container. The original Gradle wrapper limitation may also block an APK build.

### OpenAI references checked 25 November 2026

- https://developers.openai.com/api/docs/guides/realtime-translation
- https://developers.openai.com/cookbook/examples/voice_solutions/realtime_translation_guide

**Scope:** translation-only source changes. No Audio Share, Bluetooth Mesh, LAN, media player, auth UI, Home, or glass navbar file touched.
