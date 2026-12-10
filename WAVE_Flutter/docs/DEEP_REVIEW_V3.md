# WAVE — Deep Code Review V3 (2026-11-14)

## Scope and honest status

Reviewed the **exact WAVE_RealProduct_Host_Session_Fix_V2.zip** source tree and modified it as V3. The reference UI/assets and approved navigation sequence were preserved. This is an Android/Flutter **source-code revision**. Flutter/Android SDK were not available in the audit runtime; therefore **no APK, emulator test, complete Kotlin Android compilation, or physical-device throughput/latency test was performed**. Source checks are not proof of runtime correctness.

### Changes applied in V3

| Component | Before (V2) | V3 change |
|---|---|---|
| Android foreground service | `connectedDevice` with no guaranteed eligible normal permission | Added `CHANGE_WIFI_STATE`; Receiver FGS does not unnecessarily request microphone type |
| Role-based permission prompts | `RECORD_AUDIO` requested even for ordinary receiver | Receiver can join with Bluetooth permission only (if Bluetooth is selected); Host requests microphone permission |
| Start/Stop concurrency | Native rejected second start but Flutter operations could overlap | Flutter operation guard; explicit native `SESSION_ACTIVE` handling retained |
| Notification Stop | Native state stored in Android preferences could remain stale | Clears persisted active session metadata and updates Flutter observer |
| Flutter current session | Screen metadata stale after native service stopped | UI session list reconciles with native events; actual running engine is source of truth |
| LAN admission | Denied receivers kept automatically re-requesting | Denied state blocks auto-rejoin until explicit Retry |
| LAN clients | Stale peers and stale pending approvals could persist | Timed-out direct peers removed; pending requests expire; bounded pending table |
| LAN control messages | Repeated JOIN with same ID could overwrite peer endpoint | Existing peer ID must come from recorded address (not authentication!) |
| LAN stream restart | Same source identifier used for repeated Host starts | New source identifier per session; clear receiver history/resynchronize on retry |
| Bluetooth connection UI | Any connected peer could be treated as a joined receiver | Joined requires a clock-sync path to a Host, rather than just a verified peer |
| Bluetooth stream restart | Reused stream source ID with sequence reset could collide with old frames | New stream origin per session |
| Audio jitter buffer | A duplicate could replace a queued frame | First valid queued frame wins |
| Player navigation | VideoPlayerController disposed when page closed | Singleton in-process owner; no disposal merely due to route change |
| Media capture status | Success flag kept by a widget instead of checking native capture state | UI reads active source from the native engine; Stop triggers player pause |
| Start/stop session counters | Audio stats could carry across sessions | Restart clears local audio counters and timing state |
| UI failure handling | Stop/join failures could be unhandled | Failure cleanup and clearer errors/retry actions |

### Verified without Android SDK

- `python tools/source_audit.py` — 13 source structure checks.
- `python tools/session_lifecycle_audit.py` — 8 source lifecycle checks.
- `python tools/deep_regression_audit.py` — 21 focused regression source checks.
- `kotlinc MeshProtocol.kt ProtocolSelfTest.kt ...; java -jar ...` — pure Kotlin packet tests, including framing, timestamps, dedup, and malformed framing.
- ZIP CRC/inventory can be verified with `python -m zipfile -t <archive>`.

**These checks DO NOT compile Android classes or verify the native Flutter plugin.** A Windows/Android build may reveal further issues; never claim compile success without `flutter analyze`, `flutter test`, and `flutter build apk` completing successfully.

### Remaining engineering gaps — DO NOT mislabel as complete

1. **Security blocker:** raw LAN UDP frames and Bluetooth session handshake lack end-to-end authenticated encryption; room code is not a security key. Never deploy publicly or send private audio on untrusted local networks.
2. **Dynamic Host election and Host/Relay/Receiver transfer:** not implemented as automatic multi-device consensus; this code retains the UI-level Host/Receiver entry and receiver relay forwarding on manually established links.
3. **Self-healing many-to-many mesh:** limited Bluetooth reconnect for manually selected peers and limited LAN parent recovery. Automatic multi-peer route election across networks, seamless switching Wi-Fi/Hotspot/Bluetooth, and reliable multi-hop route repair are not complete.
4. **Video lip-sync:** Host movie + Receiver audio-only path is implemented at source level, but automatic compensation aligning Host video to receiver playback is not complete. Actual low-millisecond delay is NOT guaranteed.
5. **Audio quality:** current audio frames are 16 kHz mono uncompressed PCM (640 bytes per 20 ms), not Opus. MediaProjection playback capture depends on Android 10+, live user consent and other app capture policies. Android process kill can end Flutter-owned local media playback even though routing is in a foreground service.
6. **Receiver/relay permissions and admissions:** initial LAN approval only, not cryptographically authenticated. Relay descendants/capacity counts across every hop, distributed leader agreement, and secure moderator controls are not complete.
7. **Live Translation API, ASR, MT, TTS, multilingual streams and captions** intentionally not implemented per user request. Original speech streaming is distinct from translated speech.
8. Full Flutter/Android compile, device compatibility, QR scan, battery/screen-off, realistic audio synchronization, loss/congestion and prolonged stability tests must be performed on actual phones.

### Reproducible Windows build

Open PowerShell in `WAVE_Flutter`:

```powershell
.\BUILD_WAVE_APK.bat
```

The script runs `flutter doctor`, bootstrap if required, `pub get`, `flutter analyze`, `flutter test`, then `flutter build apk --debug`; **if a command fails, resolve that failure instead of ignoring it**. Debug APK normally appears at `build\app\outputs\flutter-apk\app-debug.apk`.

Optional source audit:

```powershell
.\RUN_SOURCE_AUDITS.bat
```

### Debugging original Host active-session error

- `SESSION_ACTIVE` means native engine is still running and must be resumed or ended. It is not evidence of a broken Wi-Fi connection.
- If a stale session is reported, use WAVE ongoing notification **Stop session**, then reopen WAVE and use Sessions tab.
- If fresh install still has a crash, capture Android logs:

```powershell
adb logcat -c
adb logcat -v time -s AndroidRuntime:E flutter:I WAVE:D *:S
```

Capture the error **immediately** after repeating the action. Include phone model, Android version, whether Host or Receiver, and network mode.

### Product UX unchanged

Two primary features Audio Share and Live Translation. Bottom tabs Audio Share | Home | Sessions. Entry: feature -> Wi-Fi/Bluetooth/Hotspot -> Host/Receiver -> Create/Join. Host imported movie shows **video + audio on Host**; receivers get **audio only**. Network relay can forward audio where connected. Live Translation AI is deliberately unavailable, not faked.
