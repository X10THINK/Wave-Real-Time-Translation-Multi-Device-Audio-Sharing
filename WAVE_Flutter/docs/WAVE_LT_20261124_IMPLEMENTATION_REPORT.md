# WAVE — Live Translation Update, 24 November 2026

**Source implementation candidate** based on the uploaded *WAVE Live Translation Update Plan* (14 pages), starting from `WAVE_Build16_A_UI_B_Translation_Login_Signup_Gated_Source.zip`. The PDF defines proposed requirements, **not** an already working product. No Flutter/Android APK build, device/relay field test, deployed Supabase test or live OpenAI call was possible here.

## Implementation map against LT-01 to LT-10

| PDF ID | Source work in this update | Validation / limitation |
| --- | --- | --- |
| LT-01 One-to-one, both-way voice + captions | New authorized `wss://.../v1/room-stream` room pipeline permits Host and Receiver to speak, transcribes each utterance, translates to the other party's language, and streams synthesized voice + captions. Microphone capture is explicit and local playback is silenced while speaking to avoid feedback. | Backend behavior unit-tested with fakes; live microphones, OpenAI models, echo cancellation and speech quality **not tested**. Segmented/talk-turn design; **not simultaneous full duplex**. |
| LT-02 One-to-many broadcast | Translation Chat entry has Conversation/Broadcast mode; room gateway permits Host speech and rejects Receiver MIC in broadcast. | Source and Python fake tests; multi-device hardware **not tested**. |
| LT-03 Language selection | Host source + Receiver target Tamil/English/Sinhala in translation-only UI. | Sinhala speech/TTS quality, model availability not independently verified. |
| LT-04 Broadcast receiver MIC OFF | Receiver cannot start MIC in broadcast in both Flutter controller and backend, even if a malicious client requests it. | Unit test for backend policy; UI not compiled. |
| LT-05 Language-group reuse | Backend transcribes source audio once per speech segment, translates and generates one voice result per unique target language, then fans out to authorized listeners of that group. | Python test with 4 Tamil + 3 English + 3 Sinhala users proves 2 target translation jobs, not end-to-end timing. |
| LT-06 Same-language passthrough | Matching language gets the original 16k mono PCM wrapped as WAV with source caption (no AI translation/TTS). | Tested with fake processor; not a calibrated synchronized audio output. |
| LT-07 Supabase + secure API | New Edge room-access authorization with Host approval and pending polling, Supabase member/group metadata, server-side JWT check, gateway secret isolation, credit wallet/ledger migration (atomic reserve/settle/refund), translation pauses when credits run out while room stays open. Host closing room marks cloud room closed. | Database migration, Edge deployment, credits purchase/top-up/payment verification **not deployed or tested**. Requires a real Supabase project, funded wallet, and service credentials. Previous Build16 migration must already be applied. |
| LT-08 Offline receiver local relay | Existing native Audio Share relay/network code **left unchanged**. A transport-neutral relay metadata/policy prototype from Build16 remains, but arbitrary group-generated voice + caption streaming to a phone with no Internet is **NOT implemented**; would require local secure group-media codec/protocol support and real handset verification. | **PENDING — explicit release blocker.** QR alone is not an audio transport; the gateway requires receiver `wss://` access. |
| LT-09 Lifecycle/rejoin/language changes | Target-language change updates Supabase membership and WSS subscriptions, flushes queued old-language audio, bounded queues/reconnection/Host approval states, sign-out stops cloud media. | Source and backend unit tests; Android process death, background recording, mid-segment Wi-Fi/Bluetooth handover not verified. |
| LT-10 PC-originated source | Excluded per PDF. | Intentionally not implemented. |

## What has been preserved

- **Approved Build16 A Home UI, top/bottom navigation including original glass navbar, logo, Music and Video players, Audio Share and Theater code, BLE/RFCOMM relay, Wi-Fi and Hotspot Kotlin engines, Settings and Account/Payment preview UI** remain byte-for-byte unchanged.
- Existing Tamil/English legacy translation route remains for cases without a new configured group-media gateway. **Only the gateway-mode conversation and Broadcast code has the new two-way voice/grouped functionality**; do not confuse a legacy caption screen with this mode.
- Translation requires real authenticated (non-anonymous) Supabase accounts for all participants. **Audio Share still permits guest access**.
- Existing payment preview does not mean wallet top-up/payment transactions have been integrated. Source credit accounting is backend-only and requires wallet funding.

## Architecture

`Android Record microphone PCM16 16kHz → WSS authenticated media gateway → STT once per segment → target language grouping (same-language passthrough; otherwise translate once + TTS once per language) → signed-room recipient WSS connections → local voice playback + captions.`

Supabase Auth/Postgres/Realtime coordinate users, rooms, approvals, selected languages, wallet/usage metadata. **Supabase tables are not used for high-frequency audio transport**. Media packets are carried by `wss` separately. Every segment re-checks room membership/approval; secret API keys stay on the server.

## Operational limitations

The new group-media gateway keeps active rooms and fan-out queues **in process memory**. Deploy as a single instance or provide a shared routing layer/sticky room assignment before scaling across multiple replicas. Gateway restart disconnects media listeners; clients retry with a fresh authenticated session. This is not a background/foreground microphone service and Android power-management constraints still apply. These are not negligible production requirements.

## Deployment prerequisites (not included in source-only verification)

1. Apply current Supabase migrations in order, including `20261124000000_translation_group_credits.sql`, after reviewing existing live schema; deploy `supabase/functions/translation-room-access/index.ts` with `SUPABASE_URL`, anonymous/publishable key and **server-only** service role key. Configure real Google/Email login redirect URLs.
2. Deploy the Python Gateway (`translation_gateway/`) behind `wss://` with TLS, runtime `OPENAI_API_KEY`, `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` and **server-only** `SUPABASE_SERVICE_ROLE_KEY`. Do not ship server keys in APK. Runtime production controls such as quotas, WebSocket message limits at reverse proxy, secret rotation and privacy handling must be completed.
3. Fund Host wallet records explicitly as an administrator with valid prepaid credits. The wallet starts at 0 ms and there is **no production payment/top-up backend in this ZIP**. Reserve/settle/refund functions use processed 16k PCM duration (not provider billing dollars); reconcile actual provider usage before charging customers.
4. Build Android with `--dart-define=WAVE_SUPABASE_URL=https://... --dart-define=WAVE_SUPABASE_PUBLISHABLE_KEY=... --dart-define=WAVE_ROOM_MEDIA_URL=wss://your-private-media-domain/v1/room-stream` using the variable names actually referenced in `lib/core/config/wave_supabase.dart`. Configure Android OAuth callback and gateway CORS/origin restrictions for production.
5. Install the same APK on Host and Receivers and verify real cloud consent, permission prompts, voice/caption matches, Host approvals, credit pause/resume and join/revoke. **Never label the prototype as production-tested until on-device validation passes.**

## Tests performed here

- `python -m pytest translation_gateway/gateway -q`: **71 passed** (including **9** new language-group/auth/credit/receiver tests); no live paid API usage.
- `python tools/verify_lt_20261124_source.py`: source-boundary and configuration/static checks; not Flutter compilation.
- Changed Dart files have balanced punctuation in static token inspection. **Flutter SDK, Android SDK and Supabase CLI not installed**, so `flutter analyze`, `flutter test`, `flutter build apk`, `supabase db push` were **not run**.
- All original non-Translation application source/assets hash-preserved (except the Login const compile fix and the updated CI verification workflow). Checksums included in `docs/WAVE_LT_20261124_SOURCE_MANIFEST.json`.

## Device acceptance checklist

Use PDF T01–T12. In particular:

- **T01–T02:** Host Tamil speaks → Receiver English voice+caption; Receiver English speaks → Host Tamil voice+caption.
- **T03–T06:** 4 Tamil / 3 English / 3 Sinhala group; 2 translated output jobs; Receiver MIC OFF in broadcast; language-switch without cross-language playback.
- **T07–T08:** **FAIL / BLOCKED until local Internet-off voice relay exists**, plus fallback when local link dies.
- **T09–T10:** Host credits run out (no room disconnect), member revoked or room closed (future chunks denied).
- **T11:** Audio Share/Player, Wi-Fi/Hotspot/Bluetooth relay/native Kotlin regressions.
- **T12:** measure microphone→voice first-byte delay, output delay, jitter, packet drop, audio sync across 4/10/8 devices; no 0-ms latency claim.
