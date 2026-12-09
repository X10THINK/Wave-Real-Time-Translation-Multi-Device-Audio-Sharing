# WAVE Build 27 — Real-Device Audio Latency & Movie Lip-Sync Qualification

**Build baseline:** WAVE 6.3.7+27  
**Status:** TEST PLAN READY — PHYSICAL DEVICE RESULTS PENDING  
**Important:** No real phones were attached during this packaging task. No acoustic latency, receiver skew or lip-sync values are claimed.

## 1. Purpose

Qualify the existing Build 27 Audio Share implementation on real Android phones. Preserve the current one-receiver quality while testing the documented receiver targets:

- Bluetooth Direct: 1–4 receivers.
- Wi-Fi: 1–10 receivers, only on networks that permit peer-to-peer communication.
- Hotspot: test the currently supported capacity. The earlier product target is 8 receivers; confirm this against the exact device/source configuration before treating it as a release limit.

Do not introduce Bluetooth multi-hop relay as part of this Audio Share test.

## 2. Device and environment record

For every run, record:

- Build number and APK SHA-256.
- Host and receiver manufacturer/model, Android version and security patch.
- Audio route: built-in speaker, wired headset, Bluetooth earbuds/headphones/speaker.
- Network mode, Wi-Fi band where applicable, hotspot band, peer-isolation status.
- Battery percentage, thermal state, volume level and power-saving state.
- Number of receivers and each receiver's selected output route.
- Test start/end time and whether the run was cold-started or resumed.

Use the same host, receiver devices, media files and physical layout for Build 26 and Build 27 comparisons wherever possible.

## 3. Test matrix

### A. Bluetooth Direct

Run host + 1, 2, 3 and 4 receivers.

For each receiver count:
1. Play a known music test file for at least 5 minutes.
2. Play the supplied `tools/fixtures/wave_flash_beep.mp4`.
3. Record host-to-receiver audio delay and receiver-to-receiver skew.
4. Repeat with external Bluetooth output enabled on the host and, separately, on a receiver.
5. Exercise pause, resume, seek, screen off/on, app backgrounding and reconnect.
6. Confirm no repeated reconnect loop, runaway queue growth or unexplained session termination.

Expected: four receivers should remain stable at a quality comparable to the measured one-receiver baseline. A four-receiver result is not assumed to pass until measured.

### B. Wi-Fi

Run host + 1, 2, 3, 5 and 10 receivers on a compatible LAN.

For each receiver count:
1. Confirm host/receiver peer reachability before playback.
2. Play music, then video, then music again.
3. Run the flash/beep lip-sync clip.
4. Repeat with supported external Bluetooth audio routes.
5. Trigger a temporary network interruption and record automatic recovery.
6. Run a 30-minute continuous music/video soak at the highest tested receiver count.
7. Record whether a public Wi-Fi network blocks peer traffic through client isolation, captive portal or firewall rules.

Expected: video trouble must not leave the audio session persistently degraded. Do not claim compatibility with networks that block peer-to-peer traffic.

### C. Hotspot

Test the current supported hotspot receiver limit. The earlier design target is 8, but verify the exact source/device limit first.

Repeat the Wi-Fi sequence: music, video, flash/beep, music-to-video-to-music transition, external Bluetooth route, interruption/reconnect and 30-minute soak.

Expected: preserve the existing working behavior while measuring improvement. Do not silently increase the supported receiver count based only on a successful partial test.

## 4. Measurement method

### Audio transport latency

Preferred method: use one external multichannel recorder or one recording device/microphone setup that captures the host and receiver outputs at the same time. Keep the phones at measured, fixed distances from the microphones.

- Use a 48 kHz WAV recording if the equipment supports it.
- Identify the same transient (click/beep) in host and receiver output.
- Correct for the difference in acoustic path length (approximately 2.9 ms per metre).
- Report host-to-receiver delay as well as receiver-to-receiver skew.
- Repeat at least 10 times per configuration and report P50, P95 and P99, not only the best run.

A phone's screen recording alone is not a reliable acoustic latency measurement.

### Movie lip-sync

Use the included `tools/fixtures/wave_flash_beep.mp4` on the WAVE built-in Video Player.

1. Record the receiver display and its speaker output together using a high-frame-rate external camera with audio, or a synchronized audio/video measurement setup.
2. Identify the visible flash frame and corresponding beep onset.
3. Measure the offset in milliseconds.
4. Measure the host and each receiver separately.
5. Repeat after seek, pause/resume, reconnect and route change.

Sign convention for the CSV:
- Negative lip-sync offset: audio occurs before the corresponding visible event (audio leads).
- Positive lip-sync offset: audio occurs after the visible event (audio lags).

Do not generalize this result to third-party video players; Build 27's media-PTS mapping applies to the WAVE built-in player.

### External Bluetooth output

Record this separately from transport latency. Compare the same device/route in local playback and WAVE receiver playback where possible. This helps distinguish downstream headphone/speaker latency from WAVE network/transport delay.

## 5. Metrics to record

- End-to-end audio latency: P50 / P95 / P99 (ms).
- Receiver-to-receiver skew: P50 / P95 / P99 (ms).
- Movie flash-to-beep offset: median / P95 (ms).
- Dropouts and underruns per 30 minutes.
- Maximum queue depth and late-frame count.
- Clock drift over the soak period.
- Reconnect duration and number of reconnect attempts.
- CPU, battery and thermal observations.
- External Bluetooth route latency.

## 6. Release gates

A run passes only when the evidence is attached and the agreed product tolerances are met. Do not invent numeric acceptance limits after seeing the results. First capture the Build 26/Build 27 baseline on the same devices, then agree the acceptable regression/improvement thresholds.

Release blockers:
- Four-receiver Bluetooth failure or quality materially below the one-receiver baseline.
- Ten-receiver Wi-Fi failure on a peer-capable network.
- Video playback causes persistent audio/session degradation.
- Unexplained disconnect loops, sustained queue growth or unrecoverable drift.
- Repeated lip-sync error outside the agreed product tolerance.
- External Bluetooth routing causes an unacceptable user-visible delay.

## 7. Current evidence status

| Evidence | Status |
|---|---|
| Build 27 Flutter automated tests | Reported PASS: 97 tests |
| Build 27 Kotlin/JVM test programs | Reported PASS: 16 programs |
| Local encrypted UDP test | Reported PASS: 100/100 frames |
| Android debug build | Reported PASS |
| Android 12+ splash static source check | Added to this pack; run result recorded separately |
| Android 12+ cold-start / upgrade transition on a phone | PENDING |
| Bluetooth 1–4 real-phone acoustic measurements | PENDING |
| Wi-Fi 1–10 real-phone acoustic measurements | PENDING |
| Hotspot real-phone acoustic measurements | PENDING |
| Built-in movie flash/beep lip-sync measurements | PENDING |
| External Bluetooth output latency measurements | PENDING |

## 8. Result template

Fill `docs/real_device_audio_test_results.csv` after each test. Attach raw recordings, screen captures and device/build metadata. Never replace `PENDING` with PASS unless the evidence exists.
