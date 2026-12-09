# WAVE 6.3.3 — 19 November 2026 field bug follow-up

Base: user-provided WAVE 6.3.2 source. These are **source changes and hypotheses**, not claims that the bugs are solved on physical devices.

## Reported symptoms from handwritten notes

1. Crowded/public Wi-Fi: music skip forward/back 10 s sometimes buffers and fails to resynchronize until the user taps Play/Pause. The note says ordinary mobile hotspot Wi-Fi is not affected as strongly.
2. During a Wi-Fi session, enabling Bluetooth on Host or Receiver causes buffering; sometimes reconnection succeeds and sometimes the room is lost. User wants use of Bluetooth accessories while Wi-Fi Audio Share continues.
3. Bluetooth sharing is fine with mobile data enabled, but Wi-Fi enabled/connected simultaneously can cause severe buffering and crackling.
4. In the Video Player, fullscreen is black although audio keeps playing; returning to the regular embedded player shows the image again.
5. Direct Bluetooth audio Host → Receiver works, but a Receiver attempting to connect another Bluetooth device as a relay can cause buffering and the next device may fail to join.
6. Playback correction should occur automatically, without making the user manually toggle Play/Pause.

The `translate` note is too unclear and crossed out; no speculative Translation change was made.

## Changes in this source ZIP

- **Seek reset at decoder boundary:** `WaveMediaService` listens for `Player.onPositionDiscontinuity` (SEEK/AUTO_TRANSITION). It resets the Media3 tap and sends a fresh WAVE stream epoch then. `MainActivity.mediaSeek` no longer sends the epoch reset *before* the actual player seek, which could mix pre-seek packets into a new epoch.
- **Repeated Play/Pause idempotence:** `LanEngine.setInternalMedia(true)` and `MeshEngine.setInternalMedia(true)` no longer disconnect/reconnect the PCM tap and clear sender queues on every Play when the same internal media source is already attached. This addresses avoidable transient audio dropouts from repeated user controls.
- **Wi-Fi address stability:** `LanEngine.findLanIp()` keeps the current active LAN IPv4 address if it is still assigned to an up interface, instead of moving the session to a newly preferred virtual/interface address after radio changes.
- **Video fullscreen Surface:** Android native `PlayerView` is inflated from `res/layout/wave_native_video_surface.xml` with `app:surface_type="texture_view"` to avoid the extra nested Android `SurfaceView` under Flutter platform views. The existing single active player surface / `PlayerView.switchTargetView` logic remains.
- WAVE visual theme, navigation, QR and Translation, 4 Bluetooth direct / 10 Wi-Fi / 8 Hotspot software limits were not changed.

## Verification actually performed

- Python 6.3.3 focused static audit: 11/11 PASS (not a Kotlin/Android compilation).
- Updated inherited 6.3.2 static audit: 21/21 PASS. The original audit had an obsolete requirement that seek must reset *before* native seek; this test was updated to accept the new decoder-boundary reset.
- Kotlin/JVM: PCM conversion at 16/24/44.1/48 kHz (mono & stereo), WAVE protocol/clock/dedup, receiver control framing, RelayLinkPolicy and AdaptivePlayoutPolicy tests PASS.
- Flutter analyzer, Gradle/Android APK compilation, emulator tests, physical phone/radio tests: **NOT RUN** (SDK unavailable in execution environment).

## Not yet solved / cannot claim

- Wi-Fi/Bluetooth 2.4 GHz radio coexistence on each chipset: when 2.4 GHz Wi-Fi and Bluetooth run simultaneously they can compete for airtime. A software change cannot guarantee no interference; test 5 GHz Wi-Fi, signal strength, and device pairs.
- Crowded/public router packet loss and AP client isolation or QoS: must be measured; fixed bitrate + frame dropping cannot guarantee no gaps.
- Reliable multihop Bluetooth classic relay for arbitrary phones: hardware and simultaneous RFCOMM links must be tested. Additional relay join is still experimental.
- Sample-accurate playout and invisible audio/video lip sync: not established. AudioTrack hardware output latency and Bluetooth speaker latency are not currently calibrated.
- This zip is **not** a device-tested, release-certified product.

## Regression matrix (same source APK installed on all phones)

For each condition log the actual model, Android version, Wi-Fi band (2.4/5 GHz), packet/underrun counters, any disconnect message, number of receivers and a video of the screens.

| Test | Setup | Success criteria |
|---|---|---|
| W1 | 2 phones, shared public Wi-Fi, repeatedly seek ±10 s 20 times | Both receivers settle on new content without manual Play/Pause; record any audible gaps |
| W2 | Same 2 phones, toggle Host Bluetooth ON/OFF 10 times | No false LAN address migration or session recreation; note audible gaps |
| W3 | Same 2 phones, toggle Receiver Bluetooth ON/OFF and connect headphones | Wi-Fi session stays joined; note gap, drift and headset A2DP latency |
| W4 | Repeat W1-W3 with a less congested 5 GHz router and with hotspot | Compare against public router; isolate radio interference and AP congestion |
| V1 | Play supported MP4, enter/exit fullscreen 5 times on Host | Picture visible in both views; Host movie audio-only sharing continues according to video minimize policy |
| V2 | Seek/skip ±10 s in fullscreen, pause/resume 20 times | No black screen and receiver stream eventually aligns without Play/Pause workaround |
| B1 | Bluetooth Host A → Receiver B, then Wi-Fi enabled and connected | Record crackle, dropped frames and reconnection; compare cellular-only scenario |
| B2 | Bluetooth A → B, Receiver B accepts C via Relay QR | A–B remains connected and audio forwards to C; record if B radio link stalls |
| B3 | Add C and D gradually to Host (or relays), log each link | Failures are reported, not shown as successful sync |

Important: a source audit or a 2-phone smoke test does not establish simultaneous glitch-free 4/10/8 receiver performance. It requires 4/10/8 device tests with real routers/hotspots.
