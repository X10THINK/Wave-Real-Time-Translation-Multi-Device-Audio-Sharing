# WAVE V5 – 2026-11-15 phone-test defect remediation

**Evidence basis:** handwritten two-photo report provided by tester on Nov 15. The observations are user-reported; hardware / Android versions and captured logcat were not provided. No actual phone/APK build was executed in this working environment.

## Expected product behaviour (unchanged)
- Features: **Audio Share** and **Live Translation** (no AI/translation API yet).
- All three advertised network modes remain selectable: Wi-Fi, Bluetooth Classic and local Hotspot LAN.
- Dynamic app-role goals Host ↔ Relay ↔ Receiver remain. V4 limits in physical Bluetooth mesh/cross-mode roaming still apply.
- Host imports a movie and sees **video + audio on Host**. Receivers get **audio only**; relay-capable clients may forward it. No receiver-video streaming.
- Source persists across Flutter route navigation using native Media3 service; force-stop is not recoverable.

## Source-level changes in V5

| Test report issue | Code change | What is actually verified |
| --- | --- | --- |
| WAVE Music/Movie normally silent at receivers | `WaveMediaService` uses `TeeAudioProcessor` to tap decoded **own-app PCM**, `MediaPcmBridge` resamples 44.1/48k mono/stereo to 16k mono 20ms frames; `MainActivity` routes directly to `LanEngine` or `MeshEngine` on import/play | PCM converter JVM tests. Android Media3-to-transport hookup **requires compilation and device tests** |
| User needed entire-screen capture for a local movie | Own WAVE player uses **no MediaProjection consent**. External Gallery/other apps still use explicit Android playback-capture consent when permitted | Source wiring + Android API documentation; device needed |
| Wi-Fi mic choppy/unclear, movie buffering | Sender capture/Media3 callbacks now enqueue to bounded dispatcher instead of synchronous networking; retain original capture time, drop >180ms-old untransmitted source frames; modify LAN cumulative quality feedback to avoid permanently ratcheting delay to 600ms | Source regression; not measured audio quality |
| Bluetooth mic clear but ~3 sec delayed | Drop >280ms-stale queued RFCOMM frames; 1700ms write-stall watchdog closes/reconnects socket; begin clock sync on verified peer connection; outbound queue bounded | Source regression; **does not guarantee any numeric delay or no audio gaps** |
| Hotspot repeated toggles / instability | Prefer actual Wi-Fi/hotspot interface addresses instead of mobile data/VPN; preserve recovery logic; expose diagnostics | Source regression. Underlying network owner/mode switching still OS-dependent and unverified |
| Imported movie size can't adjust | Fit / Fill / Zoom plus Host fullscreen native video viewer | UI source changes; on-device PlayerView attachment unverified |
| Translation mode mic brief/unclear | Separate sender callback from network, capture read-error detection and resource cleanup; source state exposed. **No translated voice or caption** | Static/source checks. Mic one-second interruption not proven fixed without logs |
| Unable to tell audio actually streaming | Host/Receiver network panel shows captured source, media PCM frames, sent/received, sender queue drops, jitter-related counters, clock RTT | Static/source checks; counters must be checked on phones |

## Engineering limitations that remain

1. **Audio fidelity:** the current shared transport is **16 kHz mono PCM** with experimental per-device Opus. It is useful for speech testing, but not stereo/high-fidelity movie/music. Interoperable 48 kHz stereo Opus, resampler anti-aliasing, robust codec negotiation and PLC need engineering and device measurement.
2. **Latency:** low-latency queue policy prevents accumulation but trades late frames for possible gaps. The 3-second Bluetooth delay is **not proven fixed** until sender/receiver logs, Bluetooth link quality and physical-device playout are measured.
3. **End-to-end A/V sync:** Media3 Host video is not automatically delayed relative to remote receiver playout. True lip-sync compensation remains incomplete.
4. **LAN physical connectivity:** both phones must really be on the same Wi-Fi/Hotspot LAN; no app can bypass Android hotspot capacity restrictions. Automatic cross-transport Bluetooth↔Wi-Fi↔Hotspot migration and full unrestricted Bluetooth multi-hop aren't solved here.
5. **Security:** group AES-GCM session-key transport implemented in V4 is not an audited identity/security design. All group members share a key; insider impersonation, revocation, replay state across process death remain release blockers.
6. **Host election:** V4 fixed-view LAN quorum is not general dynamic consensus / automatic audio-source migration.
7. **Background:** ongoing foreground service may support background streaming, but OS user force-stop, revoked permissions and some OEM battery policies can terminate it.
8. **Azure Speech Translation:** **NO SDK, NO service key, NO integration**. Translation screens continue to label live translation unavailable rather than fabricate AI content.

## Source checks executed in this sandbox

- V4 AES-GCM/packet/election JVM core test: PASS.
- V4 protocol/clock/dedup JVM test: PASS.
- V5 PCM resampling tests at 16k/24k/44.1k/48k, 1-2 channels, irregular buffer boundaries: PASS.
- V5 encrypted localhost UDP 100-frame send/receive+decrypt+dedup: PASS.
- V5 source regression checks: PASS 15/15.
- Earlier source/lifecycle/regression checks: PASS 13/13, 8/8, 21/21.
- `flutter analyze`, `flutter test`, Android Gradle build, APK build, phone Wi-Fi/BT/Hotspot tests: **NOT RUN** (SDK/tools not available in sandbox).

**Never treat a source check or localhost loopback as phone verification.**

## Minimum user-side functional validation

1. Extract source; use the supplied build script in Windows with recent Flutter, Android SDK and JDK 17. All test phones must run **the same V5 APK**; old V3/V4 protocol compatibility isn't guaranteed.
2. Connect Host+Receiver to the SAME Wi-Fi router or Host's hotspot; use **full secure QR invitation** (not room code alone). Confirm `joined`, `clockSynced`, and received packet counters.
3. Host Audio Share → Movie/Music → import local file → Play. `captureSource` should read `internalMedia`; `mediaPcmFrames` and Host `sent` should increase; Receiver `received` should increase. No screen-recording prompt for imported WAVE files.
4. Test Mic separately with Play OFF and speakers or headphones. If audio glitches, note sender drops, received, underruns, targetDelay and RTT on **both** phones; provide model, OS, logcat and elapsed times.
5. Bluetooth: pair/connect phones inside WAVE, wait for verified Host clock; test Mic/movie, measure actual latency with simultaneous clap/recording. Watch peer pending frames and link drops.
6. Test movie Fit/Fill/Zoom/Fullscreen on Host only. Receiver should not see movie video.
7. Test background while another app is foreground and screen locked (allowed Android foreground service). Long-running stability remains unproven until real devices.

See `docs/V4_IMPLEMENTATION_AUDIT.md` for historical architecture issues still outstanding. This V5 package is **source work, not a signed production APK**.
