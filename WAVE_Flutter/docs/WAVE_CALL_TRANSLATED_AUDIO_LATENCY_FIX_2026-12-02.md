# WAVE 6.3.7+21 — Translated Calling Audio Latency Fix

Date: 2026-12-02  
Scope: translated WAVE Calls source changes and targeted tests only. No APK build and no gateway deployment were performed.

## Source locations

The uploaded archive contains the call gateway under `WAVE_Flutter/translation_gateway/` (including `gateway/call_translate_app.py`) but did not contain the separate top-level `wave-calling-gateway/` folder named in the user's local path. The bundled gateway copy was updated in place, and a standalone `wave-calling-gateway/` source folder was assembled from those exact bundled gateway modules and tests so it can be reviewed/deployed separately after approval. The external `D:\app\wave-calling-gateway` directory itself was not directly accessible in this session.

## Changes

### 1. Call setup and Gemini Live sessions

- Caller-to-callee and callee-to-caller Gemini Live provider sessions are created and opened concurrently.
- `peer_ready` is sent only after both persistent sessions have opened successfully.
- Initial call billing is charged only after both sessions are ready.
- If either provider open fails, times out, or the parent setup task is cancelled, the sibling open task is cancelled and both provider objects are closed.
- The existing per-direction persistent Gemini Live session remains in use for the entire call; no new model request is created for each microphone frame.

### 2. Continuous microphone frames

- Flutter microphone callback buffers are accumulated into exact 640-byte frames: 16 kHz, mono, PCM16, 20 ms.
- A monotonically increasing frame sequence is sent for diagnostics.
- The gateway validates the 20 ms frame contract and sends every accepted frame to the already-open direction-specific Gemini Live session.
- The server microphone token bucket retains at most a one-second network-jitter allowance, limiting multi-second stale-input bursts.
- There is no fixed sentence timer or sentence segmentation in the translated-call path.

### 3. Generated output pacing

- Gemini 24 kHz mono PCM deltas are split into 960-byte (20 ms) frames, with a shorter final frame where needed.
- A duration-bounded 600 ms gateway relay queue applies backpressure rather than discarding accepted PCM.
- The first output frame is forwarded immediately. Following frames are paced at their PCM duration, preventing provider burst delivery from flooding the phone queue.
- Each output frame carries its sequence and duration metadata.

### 4. Native call playback

- A call-specific native 24 kHz mono PCM16 `AudioTrack` is initialized before the first translated output and reused for the call lifetime.
- Startup prebuffer is 140 ms (within the requested 120–160 ms test range).
- Native pending duration includes Dart-to-native handoff, in-flight write bytes, and estimated AudioTrack frames not yet played; native capacity is bounded to 600 ms.
- If the native queue is full, the method channel reports `QUEUE_FULL`; Dart retries without dropping or reordering the frame.
- AudioTrack underruns do not pause/flush/recreate the player. The same track continues when PCM resumes.
- Audio Share's `AudioPipeline` and translated calling share the low-latency PCM16 mono AudioTrack factory and complete-write helper. The call still uses its own output queue and voice-communication track; Audio Share LAN/Mesh packet transport is not used by calls.
- Existing call mute and speakerphone controls remain in the translated-call media class.

### 5. Metrics

Gateway logs use `WAVE_CALL_AUDIO_METRIC` and report:

- call setup duration;
- server-received first microphone frame to first Gemini audio delta (gateway-side measurement, not phone microphone capture time);
- first Gemini audio delta to first WebSocket packet send;
- peak/current gateway pending PCM duration;
- sent audio duration, microphone frame count, and sequence gaps.

Flutter/native diagnostics report:

- Dart peak pending queue duration;
- native peak/current pending duration;
- native queue underrun and AudioTrack underrun counts;
- first translated packet to estimated speaker presentation.

The speaker timing uses Android `AudioTimestamp` and is not inferred from `AudioTrack.play()` acceptance. If Android does not provide a usable timestamp, speaker timing remains unavailable rather than being reported as a successful playback latency.

## Targeted checks run

- Targeted call/Gemini/pacing tests — **28 passed** in the bundled gateway and **28 passed** in the standalone `wave-calling-gateway` folder.
- Full bundled gateway suite — **127 passed**.
- `kotlinc .../CallPcmQueuePolicy.kt tools/CallPcmQueuePolicyTest.kt ...` and JVM execution — **CallPcmQueuePolicyTest OK**.
- Python syntax compilation for the changed gateway modules — passed.
- New native Kotlin call-player / AudioTrack helper classes compiled against temporary Android API stubs — syntax/type check passed; this is not a real Android SDK build.

Added but not executed in this environment:

- `test/wave_call_pcm_buffer_test.dart` — microphone frame assembly, duration-bounded queue capacity, and PCM order.

## Not verified / not performed

- Flutter SDK and Dart SDK were unavailable in this environment, so `flutter analyze`, Flutter tests, Android/Kotlin app compilation, and APK generation were not run.
- No two-phone test devices were available. Real call setup time, microphone-to-Gemini latency, first-packet-to-speaker timing, peak live queue duration, and actual device underrun counts remain unmeasured.
- The supplied APK path was a reference only; the APK was not rebuilt or modified.
- The gateway was not deployed. Deployment requires separate approval and the configured Gemini/Supabase credentials.

## Preserved behavior

- Audio Share LAN/Mesh transport and session flow are not connected to translated calls.
- Existing provider selection/configuration, Gemini key handling, Supabase authentication, caller-minute billing rules, translated-only recipient audio, mute control, and speakerphone control are retained.

## Input archive notes

- The APK at `D:\\app\\WAVE_6.3.7+21_Calling_Ringtone_Debug.apk` was referenced by the request but was not present as an uploaded file, so it was not inspected or modified.
- The separate local path `D:\\app\\wave-calling-0b2afbd3\\wave-calling-gateway` was not directly accessible. The uploaded Flutter archive contained the matching `call_translate_app.py` gateway implementation, which was updated and copied into the new standalone `wave-calling-gateway/` folder in the result ZIP.
