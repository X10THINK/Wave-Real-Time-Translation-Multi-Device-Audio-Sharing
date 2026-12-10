# WAVE Final Audio Architecture — 2026-12-05

## 1. Product priorities

1. Audio Share: no audible buffering, no accumulating stale audio, minimum stable end-to-end latency.
2. Live Translation: translated speech must reach Receivers as clear voice with low delay; captions alone are not sufficient.
3. WAVE Calls: translated caller and translated receiver speech must both work continuously, with bounded latency and reliable reconnect behaviour.

## 2. Audio Share — retained legacy engine

### Capture and frame format

- Android `AudioRecord` captures 16 kHz mono PCM16.
- Each source frame is 20 ms / 640 bytes.
- Capture callback only queues the frame. The sender worker performs optional codec work, encryption and network delivery away from the audio-priority capture thread.
- Audio Share playback remains Android `AudioTrack` at the legacy 16 kHz mono PCM16 profile.
- The existing `Pcm16AudioTrackIO` helper creates a streaming low-latency `AudioTrack`; each 20 ms frame is written fully, including positive partial writes.

### Codec decision

- PCM is the default for compatibility and to avoid codec-capability mismatch.
- At 16 kHz mono PCM16, source bandwidth is 256 kbps per Receiver before transport overhead. Four direct Bluetooth Receivers therefore need about 1.024 Mbps aggregate Host uplink; this must be tested on actual phones/radios.
- The earlier Android `MediaCodec` Opus implementation remains optional.
- It is not automatically enabled because the current WAVE4 session greeting does not negotiate per-receiver Opus decoder capability. Enabling compression on the Host without knowing every Receiver's decoder support can produce silent Receivers on incompatible devices.
- Native libopus, JNI and Oboe are not part of this build.

### Buffering and recovery changes

- Bluetooth jitter queue remains bounded to 24 frames (480 ms maximum capacity, not a target queue depth).
- LAN/Hotspot uses the existing larger bounded jitter queue to tolerate relay/network variance.
- The playback scheduler uses the existing host-clock playout deadlines and skips expired frames instead of allowing latency to grow without bound.
- AudioTrack short writes are completed; repeated zero writes and negative write results are surfaced as errors.
- A failed playback thread now clears its `playbackRunning` state. The existing session watchdog can then recreate AudioTrack; previously the thread could exit while the state remained stuck as running.
- AudioTrack underrun count, buffer size/capacity, sample rate, write errors and partial writes are exposed as diagnostics.
- A small `LockSupport.parkNanos` wait is used for scheduled playback deadlines instead of coarse millisecond sleeps.

### Bluetooth and LAN topology

- Bluetooth: one Host, up to four Host-direct Receiver RFCOMM links. Receiver-to-Receiver forwarding and Bluetooth relay are removed.
- Bluetooth Group A/B is logical scheduling assignment; it does not create two independent capture or encoder pipelines.
- Wi-Fi and Mobile Hotspot retain their existing LAN relay topology and routing behaviour.
- The shared protocol hop field remains because LAN relay uses it; Bluetooth rejects non-zero hop packets.

## 3. Live Translation

- Existing Gemini Live translation and authenticated FastAPI room gateway are retained.
- Provider output is 24 kHz mono PCM16.
- Gateway now packetizes output into 40 ms frames (1,920 bytes) rather than waiting for 200 ms frames (9,600 bytes). This removes up to 160 ms of avoidable gateway batching delay under continuous output.
- Receivers keep the existing adaptive startup buffer (180 ms initial, 100–700 ms adaptive range) and serialized PCM feed to avoid packet reordering and uncontrolled queue growth.
- If translated PCM does not arrive, Receiver-side caption-to-device-TTS fallback remains available. This is device TTS, not Gemini-generated speech.
- This remains a cloud translation path. Receiver offline delivery/local fan-out is not implemented. An unused Host-side `local_fanout_audio` copy was removed because no Receiver consumer existed for it and it could only fill the Host WebSocket queue.

## 4. WAVE Calls

- Normal calls continue using WebRTC.
- Translated calls continue using the separate FastAPI/Gemini Live gateway.
- Microphone PCM is framed at 20 ms; translated output is paced into 20 ms chunks.
- Android translated-call playback remains a separate 24 kHz mono PCM16 `AudioTrack` player with a 140 ms startup prebuffer and a duration-bounded queue.
- The Calls player does not use Audio Share LAN/Mesh packet transport or the Audio Share Opus codec.

## 5. External engineering research applied

- Android's AudioTrack documentation says `PERFORMANCE_MODE_LOW_LATENCY` only enables a lower-latency route when supported; the track sample rate should match the output sink. It recommends measuring `getUnderrunCount()` and tuning buffer size carefully rather than blindly choosing the smallest buffer. The current 16 kHz Audio Share format is retained for wire compatibility; many device sinks use another rate, so the framework may resample and the requested low-latency route is not guaranteed. Actual route/resampling latency must be measured on phones.
- Android MediaCodec low-latency mode is a decoder hint introduced on Android 11 and is only used if the selected decoder advertises support. This build applies that hint conditionally to the optional legacy MediaCodec Opus decoder; it does not claim a low-latency encoder.
- Google's Gemini 3.5 Live Translate documentation specifies 16 kHz mono PCM input and 24 kHz mono PCM output, and recommends 100 ms streaming input chunks as a throughput/latency balance. WAVE keeps its existing short input frames pending a real 20/40/100 ms benchmark; the 40 ms change in this build is specifically for downstream gateway output packetization.
- Gemini 3.5 Live Translate is still listed as a Preview model. Its quality, throughput, and availability should be revalidated before each production rollout.
- WebRTC ICE uses STUN/TURN servers to discover viable candidates. Production WAVE Calls need a deployed TURN service and short-lived credentials; source-side optional TURN configuration is not proof of deployment.
- Gemini Live sessions need explicit session-resumption/context-window management and reconnect handling for long tours/calls. The current provider adapter does not yet implement verified session resumption/GoAway recovery, so long-session reliability remains a release blocker.

## 6. Performance acceptance criteria

Do not label the product “zero latency”. Measure and report:

- Audio Share source-to-speaker P50/P95/P99.
- AudioTrack underruns and missing network frames separately.
- Queue depth and oldest queued-frame age.
- Live Translation host-capture-to-receiver-speaker P50/P95/P99.
- WAVE Calls translated round-trip and one-way speaker presentation latency.
- Dropped frames, reconnect time, battery percentage/hour and thermal state.

The primary user-facing target is **zero audible buffering with minimum stable latency**, not literally zero internal buffering.

## 7. Not included / still pending

- Physical Android device validation across manufacturers.
- Bluetooth 4-device concurrency and reconnect stress test.
- Wi-Fi 10-device and Hotspot 8-device relay stress tests.
- Gemini Live session resumption/GoAway recovery.
- Production TURN deployment and cross-network call tests.
- FCM process-dead incoming-call delivery.
- Offline Receiver delivery and iOS/Web clients.
- Final Flutter analysis, APK build and release signing.

## Research references

- Android AudioTrack API: https://developer.android.com/reference/android/media/AudioTrack
- Android MediaFormat low-latency decoder hint: https://developer.android.com/reference/android/media/MediaFormat#KEY_LOW_LATENCY
- Gemini 3.5 Live Translate model, audio format and chunk guidance: https://docs.cloud.google.com/gemini-enterprise-agent-platform/models/gemini/3-5-live-translate
- Gemini API Live capabilities and session management entry point: https://ai.google.dev/gemini-api/docs/live-guide
- WebRTC TURN server guidance: https://webrtc.org/getting-started/turn-server
