> SUPERSEDED for Build 6.3.7+24: this document records the prior Oboe/native-libopus experiment. The current build deliberately restores the legacy AudioTrack + Android MediaCodec/PCM engine. See WAVE_FINAL_AUDIO_ARCHITECTURE_2026-12-05.md.

# WAVE Audio Share V3 — Native Playback, Opus and Translated Voice

Date: 2026-12-03  
Baseline: WAVE 6.3.7+21 Direct-Only Adaptive Audio V2  
Source changes: Audio Share only; WAVE Calls source is preserved.

## 1. Implemented in this source revision

### 1.1 Oboe output prototype

- Adds Google Oboe 1.11.0 through the Android Prefab package.
- Adds an Android CMake native library at `android/app/src/main/cpp`.
- Uses an Oboe output callback with a bounded, preallocated SPSC PCM ring.
- Requests 48 kHz mono output, low-latency mode and exclusive sharing first; retries shared mode if exclusive cannot open.
- Uses a two-burst hardware buffer request and resamples the existing 16 kHz mono Audio Share frames to the actual output sample rate in the callback.
- Applies a small bounded ring-occupancy rate correction (±1000 ppm) to compensate for source-clock/device-clock drift without growing a large software buffer.
- The callback does not allocate, perform JNI calls, perform network I/O or wait on a mutex.
- If native loading/open/write fails, Audio Share falls back to its existing AudioTrack path for the remainder of that session.
- Capturing remains on the existing AudioRecord / MediaProjection paths in this first prototype. This deliberately preserves existing microphone processing and system-audio capture while output is evaluated.

### 1.2 Native Opus

- Adds bundled-at-build native libopus 1.6.1 through a SHA-256-pinned CMake FetchContent source archive.
- `OpusFrameCodec` prefers JNI libopus for encode/decode and retains Android MediaCodec as a compatibility fallback.
- Existing Audio Share wire PCM remains 16 kHz, mono, 20 ms (640 bytes). Opus is configured at 16 kHz mono, 48 kbps, 20 ms.
- Host engines automatically enable Opus when an encoder can be created. If encoding fails for an individual frame, that frame falls back to PCM.
- Receivers initialize an Opus decoder when available.
- Native Opus packet-loss concealment is used for missing scheduled frames; PCM streams continue to use silence for missing frames.
- WAVE Calls does not use this codec class and is unchanged.

### 1.3 Adaptive playout and diagnostics

- Bluetooth initial target reduced from the V2 300 ms to 180 ms.
- Minimum target is 120 ms; maximum remains 600 ms.
- Congestion (new drops, queue depth, or high RTT) increases delay quickly; clean intervals reduce it gradually.
- Adds Oboe sample rate, hardware buffer size, XRun count, software underrun count, queue age and Opus PLC counters to Audio Share diagnostics.
- LAN receiver playback gets the same bounded output recovery path when a playback thread fails.
- Translated live PCM startup prebuffer is reduced from 320 ms to 180 ms and adaptive startup is enabled, with a 100 ms minimum and 700 ms maximum.

## 2. Translation text-without-voice fix

### Source diagnosis

The supplied V2 source contained multiple reasons a receiver could show translated text without speaking it:

1. `TranslationChatRoom` initialized `_receiverSpeech` to `false`, so incoming Host captions were not spoken unless the user manually enabled the switch.
2. `LiveTranslationReceiverScreen` initialized `_voiceEnabled` to `false`.
3. The Supabase Realtime translation provider intentionally uses caption-only mode and disables the remote translated audio track. The encrypted local room link carries caption text, not a server-generated voice track.
4. `TranslationSessionViewModel.autoSpeak` defaulted to `false`, and a caption-only segment with no `voiceBytes` was not considered playable.
5. The Audio Share speaker mute state was also being used to gate translated TTS on the receiver screen, even though those are separate outputs.

### Changes

- Receiver role defaults incoming-caption Android TTS to ON; Host remains OFF to avoid microphone feedback.
- Incoming caption snapshots are diffed so only newly appended text is spoken, rather than replaying the entire caption on every update.
- Speech phrases are coalesced briefly and queued in order; stale queue growth is bounded.
- The receiver checks whether the selected Android TTS language voice is installed and displays an actionable warning if it is not.
- Audio Share speaker mute/volume no longer mutes translated-caption TTS. The translated voice switch is independent.
- `LiveTranslationReceiverScreen` now enables local voice by default and reports missing language voice data.
- `GroupMediaController` falls back to receiver-local TTS when the gateway announces captions-only output or advertises audio but no PCM arrives within the fallback window. If PCM audio is flowing, it remains the sole playback path to avoid double speech.
- `TranslationSessionViewModel` enables auto-speak by default for the receiver role and can speak caption-only segments through `LocalTextVoiceOutput` when no server audio bytes are supplied.
- Host microphone capture and Host local playback remain separated to avoid echo.

**Important:** This is device-local Android Text-to-Speech, not an AI-generated voice track. The receiver phone must have the selected language's TTS voice data installed (for example Tamil `ta-IN`, English `en-US`, Sinhala `si-LK` where supported). Server-generated realtime voice remains a separate opt-in backend configuration and may incur provider usage costs.

## 3. Deliberately not claimed as implemented

- WebRTC NetEQ is not linked into Audio Share. The project has Flutter WebRTC for WAVE Calls, but that does not expose NetEQ as a generic Audio Share packet decoder. The existing WAVE deadline/jitter scheduler plus Opus PLC is retained for this revision. NetEQ remains a separate UDP/RTP prototype candidate.
- LE Audio / LC3 BIS broadcast is not enabled. Third-party Android app access to broadcast-source control is restricted by the public SDK surface and device/OS support varies. This remains a hardware/OEM feasibility track.
- Automatic Wi-Fi/Bluetooth session handover is not implemented. Wi-Fi UDP and direct Bluetooth remain their existing separate session transports.
- The current Audio Share wire profile is still 16 kHz mono. Oboe outputs at the device rate, but this does not restore high-frequency detail or stereo already removed by the current Media3 downmix. A versioned 48 kHz stereo media profile is a separate compatibility change and is not claimed in this patch.
- Oboe capture has not replaced AudioRecord in this revision. Microphone AEC/NS/AGC and MediaProjection behavior need separate device tests before changing the capture path.

## 4. Build requirements

1. Flutter SDK compatible with `pubspec.yaml` (Dart >=3.12).
2. Android SDK and NDK installed through Android Studio SDK Manager.
3. CMake 3.22.1 installed through SDK Manager.
4. Internet access on the first native build so CMake can fetch the pinned Opus 1.6.1 source archive. The archive hash is verified by CMake.
5. Google Maven access for `com.google.oboe:oboe:1.11.0`.

For an offline/fallback source build (no native Oboe/Opus acceleration), use `gradlew.bat :app:assembleDebug -PwaveNativeAudio=false`. This builds the JNI stub so the app uses AudioTrack and MediaCodec/PCM. It is a compatibility build, not the V3 native-performance build.

Windows commands from `WAVE_Flutter`:

```bat
flutter pub get
flutter analyze
flutter test
cd android
gradlew.bat :app:assembleDebug
```

If CMake/NDK are missing, install them before running the Gradle build. The native library is optional at runtime, but it must compile as part of this app build; if Oboe cannot open on a particular device, the app falls back to AudioTrack.

## 5. Required physical verification

- One, two, three and four Bluetooth receivers.
- Four Wi-Fi receivers and four Hotspot receivers.
- 3-to-4 receiver join while existing receivers are playing.
- Microphone speech and Media3 music/movie sessions separately.
- Screen lock/background playback, earphones and speaker output.
- Oboe vs AudioTrack on the same device; record P50/P95/P99 capture-to-audible latency, Oboe XRuns, software underruns, Opus encode/decode time, PLC count, queue age and four-receiver playback skew.
- Translation receiver: Tamil and English TTS voice installed/not installed; caption-only provider; gateway PCM voice; gateway announces audio but sends no PCM; mute/voice toggle; Host must not play its own translation while capturing microphone.
- Verify WAVE Calls outgoing/incoming, translated PCM, mute, speaker, end-call and gateway behavior.

## 6. Verification status for this package

Source-level checks can verify Kotlin policy logic, Python gateway tests, direct-only topology and Call-source hashes. This environment does not contain Flutter/Dart or Android SDK/NDK/CMake, so Flutter analysis, Flutter tests, Gradle/ APK build and physical-device latency measurements must be run on the Android development PC. No latency improvement is claimed until those measurements are recorded.
