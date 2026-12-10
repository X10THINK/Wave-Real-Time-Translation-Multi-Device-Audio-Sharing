# WAVE 6.3.7+31 — Build 30 Post-Test Defect Implementation

Use the exact `WAVE_Flutter/` source and the sibling `wave-calling-gateway/` service in this archive. The authoritative issue list is `WAVE_Build30_Post_Test_Defect_Report_and_Developer_Work_Order.pdf`.

## Build identity
- Baseline: 6.3.7+30
- Candidate: 6.3.7+31
- Build 31 source changes are included in this archive. Do not overwrite them with a fresh implementation.

## Required execution
1. Run `./RUN_WAVE_BUILD31_SOURCE_CHECKS.sh` from the archive root.
2. Run Flutter analyze and Flutter tests on a machine with Flutter/Android SDK installed.
3. Run `WAVE_Flutter/RUN_WAVE_BUILD31_FINAL_CHECKS.sh` (or `.bat`) to build the debug APK and record SHA-256.
4. Deploy the updated `translation_gateway` and `supabase/functions/translation-room-access` with the same randomly generated `WAVE_TRANSLATION_GATEWAY_ADMIN_SECRET` configured on the gateway and Supabase Edge Function. Set `WAVE_TRANSLATION_GATEWAY_ADMIN_URL` to the HTTPS base URL in the Edge Function environment. Never commit the secret.
5. Complete the physical-device matrix in the supplied work-order PDF, including 1–10 Wi-Fi, 1–8 Hotspot, 1–4 direct Bluetooth, route changes, receiver-isolation, video/audio sync and 30-minute soaks.
6. Record before/after logs, device/Android/network/route, latency percentiles, jitter, queue age, drops, underruns, output-route changes and first-audio timings.
7. Only then close each defect as PASS and produce the final source + APK archive.

## Locked constraints
- Wi-Fi up to 10 receivers; Hotspot up to 8; Bluetooth up to 4 Host-direct receivers.
- No Bluetooth receiver-to-receiver relay.
- Preserve existing Media3 and AudioTrack engines; make isolated fixes only.
- Preserve white/light + teal/aqua UI, sign-in, consent, room proof, Host approval, encryption, authorization and Host-paid billing.
- One provider stream per unique target language; do not multiply AI usage by receiver count.
- WAVE Calls remain one-to-one. No Group Calls.
- FUT-01 on-device/offline ASR→translation→TTS and FUT-02 Host-authorized group Receiver talk remain future work, not Build 31 bug fixes.

## Acceptance truth
Source tests and static audits are not physical acceptance. Do not claim zero latency, lip-sync success, public Wi-Fi compatibility or real-earbud stability until measured on real phones.
