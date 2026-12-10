# WAVE Build16 — Live Translation Deep-Audit Fix Report (24 November 2026)

**Base:** `WAVE_Build16_Live_Translation_Conversation_Broadcast_Group_20261124_Source.zip`. This update modifies **only Translation source files** and adds two Translation-only source/test files; Android native Audio Share, Bluetooth Relay, Music/Video, logo, theme and old glass navbar remain binary-identical to the base source.

**Scope of verification:** offline Python tests with mock services, TypeScript syntax parsing, source integrity hashes. **NOT run:** Flutter/Dart analyzer, Gradle/APK build, Supabase migration/Edge deploy, real Google login, paid OpenAI translation, multi-phone audio/sync tests. The original source ZIP does not contain `android/gradle/wrapper/gradle-wrapper.jar`; this known build-blocking omission remains unresolved. We did **not** manufacture a fake wrapper JAR.

## Before → after (actual source changes)

| ID | Before (audited bug) | After (source fix) | Evidence/limitations |
| --- | --- | --- | --- |
| C01 | `asyncio.CancelledError` escaped settlement → reserved credit stuck | Cancellation-safe refund task, drained before room HTTP client closes; persistent SQL reconciliation RPC for >10-minute stale reservations | Python regression PASS. Network partitions and process crashes need scheduled/admin reconciliation; debit service still needs deployment |
| C02 | Speaker authorization only checked before STT/TTS; revoked speaker output could leak | Revalidate speaker and room-membership snapshot after STT/TTS and before fan-out; revoked speaker invalidates output and refunds | Adversarial revoked-Host test PASS; no cross-service atomic delivery guarantee |
| C03 | Host leave during STT still sent in-flight translated audio | Host removal increments room epoch and clears queued voice; in-flight processing checks the epoch, refunds on invalidation | Adversarial Host-leave test PASS |
| H01 | Temporary Supabase outage ejected legitimate Receiver | `RoomAccessUnavailable` distinguished from revoked identity; media pauses without removing room members | Mock 503/outage tests PASS |
| H02 | Edge accepted 21-person rooms, gateway refused >20 | Gateway limit unified to 21 participants including Host | Mock 21-member authorization PASS; throughput not certified |
| H03 | Rejected approval still occupied capacity | Edge Host rejection deletes receiver membership row (and frees slot) | Code-level verified; Supabase deployment pending |
| H04 | Read count → insert not atomic across concurrent joins | New `wave_join_translation_member` Postgres RPC locks the room row for capacity/role/approval atomically | SQL source inspected; real Postgres concurrency test pending |
| H05 | Roughly O(members) × 3 Supabase REST calls per segment | Two room+approved-membership snapshots per segment instead of per-receiver HTTP requests; user JWT verified on join/token refresh | 11-member mock test shows 4 REST calls instead of ~63; actual rate/latency needs profiling |
| H06 | Languages translated/TTS serially | Independent language targets generated concurrently with `asyncio.gather`, once per language not receiver | Parallel barrier test PASS, provider latency unmeasured |
| H07 | Settles credit before potential delivery | Checks speaker + eligible receiver(s) before settlement, sends only if at least one authorized recipient. Still bills **processed** time, not audio actually heard | Product billing semantics remain processed-minute, cannot guarantee playback receipt |
| H08 | No stale credit recovery | Durable idempotent SQL stale reservation reaper + gateway periodically triggers on new join | Requires SQL migration and operations scheduling for inactive/no-join periods |
| H09 | 45-minute room expires mid-session | Host-only `renew` action and periodic 10-minute room renewal while live | Flutter background timer behavior not device-tested |
| H10 | Repeated mic start resets rate counters | Repeated `mic_start` ignored and input byte-budget tracked over socket lifetime | Source invariant checked |
| H11 | Server error could show Connected/MIC active | Sets `connected=false`, stops mic/audio, clears queue, blocks automatic reconnect pending explicit retry | Dart source changed; no Flutter runtime test |
| H12 | WebSocket connects can overlap | Single `_connecting` future serializes connect attempts, closes stale sockets, checks callback identity | Dart source changed; no live network test |
| H13 | Server sequence reset after reconnect gets discarded | Backend `stream_id` on ready/segments; client clears previous sequence and playback on each ready, ignores other epochs | Dart/Python source; integration test pending |
| H14 | Playback could wait up to 35 sec after Stop | Interruptible player-completion wait with per-playback completer + stream subscription cleanup | Dart source; device testing pending |
| H15 | In-memory per-process room state only | **Not solved:** requires shared state/worker affinity architecture; deploy one worker until redesigned | Release limitation |
| H16 | Offline Receiver has no translated audio local relay | **Not solved:** needs authenticated native Bluetooth/Wi-Fi media transport and device testing | Release blocker for LT-08 |
| H17 | No calibrated cross-phone voice/lip-sync | **Not solved:** requires native audio timestamps/latency measurement & scheduling | Release blocker for exact sync |
| H18 | Audio backlog disconnects callers | Saturated mic-segment queue drops oldest stale segment and reports `media_paused`, preserves connection; target languages parallel | Low-latency performance target not certified |
| H19 | Legacy translation path could bypass group room approval/credit | Both create/resume routes require secure WSS and use `TranslationGroupRoomScreen`; legacy UI code kept but no automatic fallback | Translation only, A's other UI untouched |
| H20 | Edge membership and in-flight voice not atomic | Room-row lock in SQL admission + pre/post processing snapshots + epoch invalidation; **cannot claim total cross-service atomicity** | Residual narrowly timed cloud mutation race needs server pub/sub/epoch |
| M01 | Original ZIP lacks Gradle wrapper JAR | **Not solved:** official matching Gradle 8.14.3 wrapper could not be verified in this environment. Do not claim compile-ready | Blocker for standalone Gradle wrapper |
| M02 | No Flutter/API/device validation | **Not solved:** requires Android/Flutter tooling and user-owned Supabase/OpenAI deployment | Release gate |
| M03 | No wallet purchase/top-up | **Not solved:** only server-funded prepaid wallet/ledger; needs payment integration and refunds policy | Release gate for paid launch |
| M04 | Sinhala voice, echo, simultaneous duplex untested | **Not solved:** use turn-based mic until AEC/full-duplex and voice coverage verified | Release gate |

## Safety and release notes

- Supabase publishable keys belong on client; **service-role and OpenAI secrets stay server-side**. New RPCs restrict execution to `service_role` and use `security invoker`. Database and Edge migration must be deployed together; do not deploy only the Flutter changes.
- The old `20261122000000_multilanguage_rooms_and_relays.sql` **already removes** the single-receiver unique constraint. The new migration is for **atomic concurrent joins and recovery**, not for re-removing that constraint.
- WebSocket `stream_id` provides client-side epoch separation; it is not a cryptographic authorization token.
- A translated segment is charged by processed milliseconds, **not** by guaranteed audible delivery or precise provider cost. Crediting/refunding rules need product/legal review.
- One-to-many 10 participants is a design scenario, **not** proven reliable radio throughput. Native audio transport and physical phone tests were not done.
- Inactive rooms/long server outage may strand reservations until the reconciliation RPC runs. Schedule it securely via database cron or a trusted server operator, not a public endpoint.
- For actual multi-worker deployment, the in-memory hub needs sticky routing/shared transport state. Single-worker deployment is a temporary constraint.

## Tests and reproduction

```sh
cd WAVE_Flutter/translation_gateway
python -m pytest -q gateway
cd ..
python tools/verify_translation_deep_fix.py
```

For real release additionally run: Flutter `pub get`, `analyze`, `test`, APK compile; apply Supabase migration `20261124010000_translation_room_integrity.sql`, deploy `translation-room-access`, configure WSS with valid certificates/keys, verify auth refresh and 21-member room concurrency, test credit reserves/refunds in a real nonproduction database, and execute PDF acceptance cases T01–T12 on actual phones.

**Source status:** substantial security/reliability fixes implemented. **Product status:** NOT production-ready; H15–H17, M01–M04 and live deployment/performance evidence remain open.
