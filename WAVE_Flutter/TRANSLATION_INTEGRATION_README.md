# ZIP B with ZIP A Translation — Integration source

This integration uses **B** as the application baseline and brings **A**'s Translation feature modules into B. This is **source code**, not a tested APK.

## Preserved without modification

- **All B Kotlin native engine files**, including `LanEngine.kt`, `MeshEngine.kt`, `MainActivity.kt`, `AdaptivePlayoutPolicy.kt`, `LanPlaybackTimeline.kt`, `LanQualityPolicy.kt`, `StreamEpochPolicy.kt`, and all others.
- The B Flutter bridge `lib/core/native/wave_native.dart`.
- B Audio Share source, native playback/synchronization and existing Home/Settings/Sessions, account/payment UI sources.
- The original Build15 lock manifest and lock tools remain available as **historical** checks, but cannot pass on an approved translation replacement. The integration-specific lock is now the CI gate.

## Replaced/added

- Deleted B's legacy `lib/features/translation/engine/`, old `presentation/translation_screens.dart`, and `translation_configuration.dart`.
- Installed A's `translation`, `translation_chat`, `translation_room`, and optional Supabase `auth` feature modules.
- Updated B translation-only navigation in `flow_coordinator.dart` to A's chat home, while leaving its Audio Share branch alone.
- Added optional Supabase translation-room-access server function; no production credentials included.
- Added cloud message insert idempotency fix and outgoing-message display; retained B native host-to-receiver caption fallback.
- Default AI provider is **gateway**, not realtime Supabase, to avoid unsupported English → Tamil voice output.

## Installation and checks

1. Install Flutter with Dart >=3.12 and Android toolchain; run `flutter pub get` (do not use old generated lock artefacts without regenerating), `flutter analyze`, `flutter test`, `flutter build apk --debug`.
2. Verify B's original engine: `python tools/verify_translation_integration_lock.py`.
3. Test gateway: `python -m pytest translation_gateway/gateway -q`.
4. Set `--dart-define=WAVE_AI_PROVIDER=gateway --dart-define=WAVE_AI_GATEWAY_URL=wss://YOUR_SECURE_ENDPOINT` when an actual secure gateway is deployed. No live translations occur without a reachable paid/configured gateway.
5. If using cloud-synced Receiver → Host captions, deploy SQL migrations in order and the `translation-room-access` Edge Function, set `WAVE_SUPABASE_URL`, `WAVE_SUPABASE_PUBLISHABLE_KEY`, and sign in from Translation Chat. Production credentials belong on the server, never in source.

## Deliberate limitations (do not claim the app is production verified)

- **Local native Receiver → Host captions are unsupported with B's frozen engine.** Receiver replies require the separate, configured, authenticated Supabase cloud route and an internet connection. Host → Receiver native captions still use B transport.
- B payment UI remains an unconnected preview. There is no actual translation credit consumption, purchase verification, or entitlement gating.
- A's 15-language catalog / room orchestration does not imply deployed group translation. The chat room currently admits only 2 participants.
- Android/Flutter compilation, real Supabase integration, cloud API access, and real device tests have **not** been performed in this environment; there is no Flutter SDK installed here.
- Some historical B `tools/v63*source_audit.py` scripts intentionally test the old deleted translation paths and will no longer pass. Use the new integration verifier instead.
