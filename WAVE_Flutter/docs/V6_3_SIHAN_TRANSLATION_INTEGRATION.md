# WAVE 6.3 — Sihan Member 3 Translation Integration

**Integration baseline:** `Wave-6.2.0-source.zip` (latest source supplied by user).  
**Contributor input:** `BT-SHARE-Sihan-Member-3.zip`, `experiments/ai-translation/`.  
**Work type:** source integration and prototype protocol, **not a verified APK or production translation release**.

## What was genuinely merged

1. Replaced WAVE's former `lib/features/translation/presentation/translation_screens.dart` "original-audio only / no AI" placeholder, retaining its **existing Host/Receiver routes, room lifecycle, sessions, network method and participant controls**.
2. Imported Sihan's actual `lib/translation/*.dart` as `lib/features/translation/engine/*.dart` with his existing translation session controller, microphone streaming, gateway WebSocket provider, PCM voice output, TTS and optional explicitly marked mock provider. Imported his Python FastAPI gateway and 54 server tests in `translation_gateway/`.
3. Built WAVE-themed Host translation controls for Tamil↔English, explicit cloud MIC consent, original/translated caption display, gateway error conditions. Translation MIC uses **one Sihan `record` capture**, and the old WAVE native MIC stream is **not** started concurrently by this translation screen.
4. Added a Host Flutter/native `translationCaption` command, including feature/role validation. Translated **text** is delivered over the existing group-encrypted WAVE local room transport: Wi-Fi/Hotspot via authenticated UDP with relay-forwarded bounded fragments; Bluetooth Classic via verified direct Host links only. Packet assemblies reject invalid UTF-8, oversize captions, out-of-order old sequence, and missing fragments.
5. Added Receiver caption UI, selected language display, and optional receiver-local Android text-to-speech (TTS). **Receiver voice is synthesized locally from translated text; Sihan's gateway-produced MP3/WAV bytes are not distributed over WAVE room links**.
6. Imported Sihan unit tests with adjusted WAVE package imports; added native `tools/TranslationCaptionWireTest.kt` and update scripts. WAVE's Audio Share, Theater, navigation shell, media player, and existing native audio protocol were left intact.
7. Added Flutter package dependencies, debug-only private-LAN `ws://` manifest override and production TLS-only restriction. API provider secrets remain on the **server**. Mock examples are **not broadcast as authentic translated speech**.

## Translation is not the same as a verified production release

- **Actual OpenAI service:** requires your own running Python gateway, internet access, valid OpenAI API account and a short-lived developer gateway token. No live cloud request was run in this environment. Models/prices/availability must be verified at deployment time. Do not embed `OPENAI_API_KEY` in APK.
- **Authentication & payments:** previously decided product rule requires **both Live Translation Host and Receivers to log in**, and Host paid entitlement verification. Neither ZIP included a real auth/payment backend. This merge does **not** fake it. **Mandatory release blocker.** The development UI is an integration prototype; restrict use to trusted testing until authentication and server-side entitlement enforcement exist.
- **Multiple languages:** the integrated Sihan engine translates **one Tamil↔English pair per Host**, not independent target languages per receiver or four-language simultaneous translation. Receivers choosing another language are warned.
- **Voice distribution:** gateway-generated voice is NOT streamed to receivers; receiver-local TTS reads caption messages if enabled, which depends on Android-installed Tamil/English voices. Host playback is intentionally muted to prevent microphone feedback. Not synchronized low-latency AI voice.
- **Original audio:** WAVE native MIC capture is disabled during the Sihan MIC-only pipeline to prevent simultaneous recorder conflicts. Original microphone audio is therefore **not** relayed concurrently on the WAVE audio stream by this translation mode. If a future product needs original plus translated audio, implement a single native PCM capture fan-out with appropriate lifecycle/audio focus; don't run two recorders.
- **Background/screen-off capture:** Sihan's microphone recorder has not been integrated with a dedicated reliable Android foreground recording service. App and transport may survive, but translation recording is **not proven** across app process deaths/screen-off/OEM restrictions.
- **Transport:** Wi-Fi/Hotspot captions are best effort encrypted datagrams, direct Bluetooth uses a small bounded queue. Multi-hop Bluetooth caption/voice routing, delivery acknowledgments, ordering/retransmit/QoS, precise audio synchronization and cross-network translation handover remain pending.
- **Privacy/security:** existing WAVE group key is shared across room members and does not prove per-device identity; production requires trusted accounts, device identity, key rotation, abuse prevention, gateway quotas, consent and transcript retention policy. Voice/captions are not recorded by this WAVE caption bridge; the gateway handles MIC data as described in Sihan's own README.

## Windows dev integration test (not production login)

Minimum supported Dart SDK **3.12**. Use a recent compatible Flutter/Android SDK installation:

```powershell
cd WAVE_Flutter
flutter doctor -v
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

To bring up the **Sihan** development gateway, in a second terminal:

```powershell
cd WAVE_Flutter\translation_gateway
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
$env:OPENAI_API_KEY = "<your-own-server-side-key>"
$env:BT_DEV_GATEWAY_TOKEN = "<throwaway-random-dev-session-token>"
python -m uvicorn gateway.app:app --host 0.0.0.0 --port 8098
```

Use a developer-owned `wss://` endpoint in normal operation. **For debug-only local private LAN** (never ship this token in a published APK) substitute the PC's LAN address and start Wave with:

```powershell
flutter run --debug `
  --dart-define=WAVE_AI_PROVIDER=gateway `
  --dart-define=WAVE_AI_GATEWAY_URL=ws://192.168.1.10:8098/v1/stream `
  --dart-define=WAVE_AI_DEV_SESSION_TOKEN=<throwaway-random-dev-session-token> `
  --dart-define=WAVE_AI_ALLOW_PRIVATE_DEV_WS=true
```

`localhost` on a **physical phone** means that phone, not the PC. For Android Emulator with gateway on development PC, use `ws://10.0.2.2:8098/v1/stream` instead. Network accessibility and host firewall need testing; an API key on the gateway/server is required to do real translation.

**Explicit debug fixture, Host only (NOT real translation):**

```powershell
flutter run --debug --dart-define=WAVE_AI_PROVIDER=mock
```

Host screen labels this as mock and **does not send fixtures to receivers**. Default provider is `gateway` and a missing URL shows gateway not configured; it never silently pretends a cloud translation occurred.

## Manual physical-device validation requirements

1. Build/install identical **new integrated Wave APK** on two Android phones. Both join the same secured Wave *Live Translation* session over Wi-Fi. Confirm the WAVE session remains active, not an independent Sihan app.
2. Start an actual gateway (not mock), grant explicit MIC permission/consent only on Host, speak a short Tamil phrase and pause. Check Host original and English transcript, receiver English caption and optional English TTS.
3. Repeat English→Tamil. Verify Tamil TTS voice availability or show recoverable device TTS error; never label failure as a successful AI voice.
4. Test Hotspot with actual gateway internet reachability, then separately direct Bluetooth verified Host/Receiver caption delivery. Test long UTF-8 input bounds and dropped packets; direct Bluetooth limited to **360 UTF-8 bytes** per translation caption to protect audio queue.
5. With translation active, visit participants/room details then return; stop/leave room, revoke microphone permission, close/reopen app, fail gateway and disconnect link. Capture permission and lifecycle failures without storing speech or tokens.
6. Repeat whole Audio Share + Theater smoke test because baseline native networking was modified. Verify no duplicate microphone capture, no background memory leakage, no Android crash.
7. Before product launch, implement proper all-participant sign-in, Host paid entitlement, secure access tokens and quotas, true per-language distribution, real voice stream transport, reconnect and device latency measurements.

## Test evidence performed in this workspace

- Python gateway `pytest`: **54 passed**. Does **not** call real OpenAI or prove Android audio.
- Kotlin: `TranslationCaptionWireTest`, `ProtocolSelfTest`, `WaveV6ControlProtocolTest`, `RelayLinkPolicyTest`, `WaveV7CompactInviteTest`, `WaveV4CoreTest`, `WaveV5MediaPcmTest`, and encrypted UDP loopback: **passed**.
- Existing string-based Wave source audits may fail due to changed UX labels or their old "translation unavailable" assumptions, not because they compiled or ran the new app. These are not a substitute for `flutter analyze`.
- **Flutter SDK and Android SDK unavailable:** combined `flutter pub get/analyze/test/build apk` NOT RUN; physical Android/network/API tests NOT RUN. **No claim of production readiness.**
