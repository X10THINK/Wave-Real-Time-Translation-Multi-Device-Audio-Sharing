# WAVE 6.3.2 — Audio Reliability + Relay QR + Focused UI Update

**Base:** User-uploaded `WAVE_6_3_1_Old_Glass_Nav_FINAL_UI_Updated_Source(1).zip`.  This is source code, not a tested APK. All phones must run the same new protocol version. Existing Sihan Translation, Sessions, Theater prototype, Wave old glass bottom navbar and other locked UI are carried forward.

## What changed (source implementation)

### Connectivity limits and relay QR
- **Bluetooth:** Host can admit at most **four directly connected receivers**. Four independent RFCOMM listener slots replace the prior three-slot hard limit. **This is a WAVE software limit, not a promise that every handset supports four simultaneous Classic RFCOMM audio paths.** Real-device verification required.
- A verified Receiver can accept additional downstream Bluetooth receivers on free slots and forward audio/clock sync. A new receiver scans that Receiver's **My Relay QR** and pairs/connects to the relay phone (rather than directly to Host). For platforms hiding the receiver Bluetooth MAC address, scan provides the authenticated room code, then select the relay phone manually from paired devices.
- Host Join Approval **ON** currently blocks delegated Bluetooth relay admission to avoid silently bypassing Host approvals. An authenticated, host-authorized multi-hop admission protocol is future work. Relay QR works only with Approval **OFF**.
- **Wi-Fi:** maximum **10 admitted listeners** per room; **Hotspot:** maximum **8 admitted listeners** per room. The Android hotspot owner's actual tethering limit might be smaller. The network admission logic clamps counts; host UI shows the relevant limit.
- Relay packets are encrypted using the existing group secret, but there is no complete per-device public-key identity/revocation system. Do not label this enterprise-secure.

### Playback and timing
- Host Music/Video **file open, ±10 second seek, and stop** trigger native stream discontinuities: sender PCM queue drained, a new stream origin/sequence issued, receiver jitter/decoder history cleared. Wi-Fi/Hotspot RRESET control is forwarded by approved relay routes; Bluetooth host commands now propagate across verified relay hops.
- Bluetooth Host target playout starts at **420 ms**, slowly adapts toward 360 ms in good RF conditions or at least 460 ms when Wi-Fi is concurrently enabled, and grows toward 600 ms if write queues, drops or RTT show congestion. This trades nominal latency for fewer audible gaps; it cannot solve physical RF contention.
- Lower priority subtitle traffic can no longer disconnect established Bluetooth audio links when queues are congested; key controls remain best-effort on these small bounded queues.
- Existing LAN per-room encrypted-frame fan-out, drift estimates and adaptive delay are preserved. Wi-Fi and Hotspot **10/8 simultaneous sample-accurate audio** require physical tests with the target phone mix. Currently PCM is **16 kHz mono**; do not call this high-fidelity stereo or guaranteed zero buffering.
- Repeated Play/Pause/Stop should preserve the session, but service/device lifecycle and Bluetooth radio reconnection must be tested.

### Focused UI updates
- Existing floating **Old Glass Navbar** is unchanged.
- The approved White/Turquoise/Pearl language is preserved on other screens; forward arrows removed from primary buttons and option/feature cards only (Back, Play, media-seek icons preserved).
- Refreshed Music Player features aqua hero/now-playing card, library/import, timeline, play/pause, ±10 s, previous/next library tracks, speed and local-volume controls. Volume slider responds immediately with short native command debounce.
- QR scanner uses actual `mobile_scanner` camera recognition plus animated aqua corner frame, sweeping scan line, torch, manual secure-code fallback.
- Generated replacement aqua WAVE app icon applied to in-app logo, launcher mipmaps and manifest. Installed app display name remains **Wave**.
- **Live Translation + Sihan gateway** retained (gateway still must be configured/tested independently).

## Important unverified / incomplete goals

- **No Flutter or Android SDK in this environment:** no `flutter analyze`, `flutter test`, `flutter build apk`, emulator or phone test has been executed against this combined source. New Dart/Kotlin Android-specific code is not compile-certified.
- Four **actual** simultaneous Bluetooth direct audio links and multi-hop relay physical link stability remain unverified. Hardware implementations may limit available parallel SDP/RFCOMM links.
- 10 Wi-Fi / 8 Hotspot **same-time, low-buffer** receivers are test goals not proven performance. Busy public access points can isolate clients or drop packets; hotspot device firmware limits total clients.
- Movie Host video-to-remote speaker precise lip-sync still lacks measured compensated video presentation timing; this patch does not solve it.
- Automatic discovery, handover/multi-path selection and relay topology fairness are incomplete. Bluetooth relay QR requires pairing and manual selected parent where address privacy prevents automatic dialing.
- Bluetooth mid-session Wi-Fi ON can still cause co-channel 2.4 GHz radio interference. Adaptive playout cannot eliminate RF contention or outpace bandwidth.
- Host per-receiver commands through **multi-hop** routes are not fully implemented. Global Pause/Resume and stream reset are forwarded through admitted relays.
- Multiple-phone session authorization / per-peer key rotation and Bluetooth relay Host approval (ON) still pending.
- Actual movie seek buffering also depends on **keyframes, source codec, and local device decoder**. Changing WAVE packet handling alone cannot eliminate decoder seek cost. Android Media3 documentation acknowledges seek rebuffering.

## Field test matrix (PASS/FAIL log per device)

| Case | Setup and pass condition |
|---|---|
| BT-01 | Host A + four directly paired receivers B,C,D,E; all four remain linked, share the same playable 2-minute track; log drop/underruns and perceived timing |
| BT-02 | Receiver B displays My Relay QR; F scans, pairs with B, joins; A↔B stays alive and B forwards audio to F. Approval OFF |
| BT-03 | Wi-Fi ON then OFF on A and receivers while Bluetooth audio plays; monitor buffer, queue, RTP-like clock RTT, and dropped frames |
| BT-04 | Press Play/Pause/Stop repeatedly 20 times; session/link stays alive; subsequent Play succeeds |
| WiFi-01 | 10 receivers same router, then repeat on occupied public Wi-Fi where allowed; measured RTT, stutter, isolation and clock spread |
| Hotspot-01 | 8 receivers *only when host hotspot actually permits*; compare otherwise fallbacks and enforce admission |
| Seek-01 | Music and Video ±10s seek repeatedly with multiple receivers; ensure old song fragments don't resume after a seek and everyone catches up |
| Movie-01 | Host watches video, receivers audio only; measure sync with external camera and flashing/beep test asset |
| UX-01 | Verify original 235×66 Old Glass Navbar, logo, no decorative forward arrows, Music Player and animated functional QR scanning |
| Regression | Audio Share, Translation, Sessions Hub, Theater placeholder and Host/Receiver approvals remain reachable |

## Run in local developer environment

```sh
cd WAVE_Flutter
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

Install the newly built APK on **every** device (protocol changes require same version). Use Android Logcat and in-app *Connection details* to collect traces when a case fails. The archive contains source and tests, not an already-compiled APK.
