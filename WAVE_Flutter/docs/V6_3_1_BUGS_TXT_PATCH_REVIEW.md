# WAVE 6.3.1 — Bugs.txt source patch and verification

**Base:** `WAVE_6_3_Sihan_Translation_Integrated_Source.zip` (6.3.0+11).  
**New source version:** 6.3.1+12.  
**Input:** User-supplied `Bugs.txt` (17 November 2026).  
**Scope:** Audio Share LAN/BT playback, host controls, Media3 video. Existing WAVE 6.3 Sihan translation gateway remains unchanged.

## Issue-by-issue disposition

| Report | Source changes | Verification state |
| --- | --- | --- |
| 1. Audio buffers on crowded/public Wi-Fi but not on a small local hotspot | LAN broadcasts each audio frame with **one AES-GCM seal per unique packet**, reused for its recipient list; prior version performed encryption per receiver. Existing receiver quality reports, adaptive host playout delay, and bounded queues retained. | **Optimization only.** Public Wi-Fi airtime/congestion/AP/client-isolation cannot be solved by encrypting less. Actual end-to-end latency/buffering must be remeasured. |
| 2. Host video fullscreen and seek/forward glitch; player needs polish | Media3 `PlayerView.switchTargetView` hands the **single video surface** to fullscreen and back. Old code attached the same `ExoPlayer` to multiple player views. Fullscreen gets dark player controls, timeline, +/-10s, speed, fit/fill/zoom, buffering indicator. | **Source fix/UX update, not device tested.** Test landscape, fullscreen, repeated seeking, file reopen, rotation, background/foreground. |
| 3. Host UI participants/playback controls do not work | Added **Pause All / Resume All** controls inside Live Audio Host, bridging actual Media3 media controls for local files and network host pause state for external capture. Existing participant per-receiver sheet and commands retained. Bluetooth host paused state exposed for consistent UI status. | **Partially addressed.** Direct Bluetooth peer and LAN targeted control already existed but lack receiver delivery acknowledgments and actual 4-phone testing. Do not claim individual controls fixed on devices. |
| 4. Bluetooth sharing buffers heavily if Wi-Fi remains enabled | Added contextual warning when Bluetooth mode + Wi-Fi radio ON + observed audio underruns; no forced Wi-Fi toggle and no pretending both radios are independent. | **Hardware/airtime issue remains open.** Bluetooth Classic and 2.4 GHz Wi-Fi may share airtime/antenna resources; assess 5 GHz Wi-Fi, background transfers and device combinations on phones. |
| 5. General audio/video player improvements | Video player controls, exclusive native output ownership, shared Host media control, lower LAN per-frame crypto overhead. Kept Music library and internal PCM tap from 6.3. | Source-level improvements; music codec/latency and aesthetics not fully redesigned or proven. |

## Tests actually run

- `python tools/v63_1_bugs_txt_audit.py` — **11/11 source checks passed**. These are assertions about the source, not compiled/functional tests.
- `python -m pytest translation_gateway/gateway -q` — **54/54 passed**.
- Kotlin command-line protocol framing, Host receiver control packet, RelayLinkPolicy, AES-GCM/replay/election, and multi-sample-rate PCM tests — **passed**.
- Kotlin encrypted UDP loopback — **100/100 audio frames** when re-run alone.
- `flutter analyze`, Flutter tests, Android Gradle/APK build, and physical device tests — **NOT RUN**, as Flutter/Android SDK absent in this environment.
- Some **older name/text-based source-audit scripts fail** because their assertions expect V5–V7 labels or the translation placeholder that 6.3 replaced; do not report those legacy scripts as passing, and do not infer Android build success from them.

## Required real-device reproduction matrix

1. **Crowded Wi-Fi:** record router band (2.4/5 GHz), signal, number of busy clients, WAVE `underruns`, `audioDrops`, `senderDrops`, `clockRttMs`, `targetDelayMs` and audible gap counts for 4 WAVE phones during 5 minutes.
2. **Small Wi-Fi/hotspot:** same 4 phones connected to third-party hotspot, repeat same media/file and metrics as control.
3. **Bluetooth coexistence:** same Host/Receiver pair, repeat Wi-Fi OFF / Wi-Fi ON connected to 2.4 GHz / Wi-Fi ON connected to 5 GHz, with/without active downloads; compare audio drops and RF conditions.
4. **Video:** seek 10 times both directions, enter/leave fullscreen 10 times, fit/fill/zoom, rotate, minimize, restore; verify video + audio continue only where specification allows and Receiver audio-only timing.
5. **Host controls:** Host pauses whole room; each Receiver shows paused. Host resumes; all resume. Host pauses/changes gain for B; C continues unaffected; B as Relay still forwards. Test LAN, direct Bluetooth, and multi-hop separately (multi-hop direct-control not guaranteed).
6. Capture Android Logcat if a reproduction remains, with personal room-code secrets redacted.

## Important unresolved release blockers

- Crowded/public-router packet loss and buffering, radio coexistence, receiver synchronization, audio quality and jitter cannot be certified by a source audit alone.
- Host-to-Receiver per-device command acknowledgment/retry semantics, fully verified dynamic routing, and multi-hop control propagation are not complete.
- Exact custom final visual UI was not supplied as a separate source in this turn; this patch refines existing WAVE 6.3 UI, not a claim of pixel-exact final design integration.
- Full Sihan translation functionality still requires gateway/phone integration tests, authentication/billing and multi-device voice routing, as documented in V6.3.
