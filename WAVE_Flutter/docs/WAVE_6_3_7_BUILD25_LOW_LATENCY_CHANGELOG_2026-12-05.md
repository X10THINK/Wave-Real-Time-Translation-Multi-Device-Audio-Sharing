# WAVE 6.3.7+25 — Low-Latency Optimization Changelog

Date: 2026-12-05
Base: user-supplied Build 24 source ZIP

## Locked decisions preserved

- Audio Share remains on the legacy Android AudioTrack + AudioRecord pipeline.
- PCM remains the default Audio Share wire format.
- Existing Android MediaCodec Opus remains optional; its blocking wait windows are bounded. It is not enabled automatically.
- Oboe and native libopus/JNI are not included.
- Bluetooth remains Host-direct only, with four direct receiver slots and no Bluetooth relay.
- Wi-Fi and Mobile Hotspot relay behavior is preserved.
- WAVE Calls retain a separate 24 kHz Android AudioTrack playback path.
- UIUX changes from Build 24 remain in the source.

## Applied source changes

### Audio Share / Video-Media PCM

1. Reduced LAN adaptive playout starting targets from 320 ms to 160 ms for Wi-Fi and 200 ms for Hotspot. Clean reports recover toward separate 120 ms / 160 ms floors; congestion still increases the target, capped at 600 ms.
2. Reduced Audio Share receiver reorder capacity to 16 frames on LAN and 12 frames on Bluetooth. These are queue caps, not fixed playback delays.
3. Reduced Host sender queue capacity from 8 to 6 frames and stale-frame expiry from 180 ms to 150 ms for both LAN and Bluetooth. The queue remains bounded and drops stale audio to return to live playback.
4. Reduced the requested Audio Share AudioTrack buffer from 80 ms to 40 ms. Android's reported minimum buffer still takes precedence, so the actual device buffer can be larger.
5. Moved Media3 decoded PCM resampling/downmix/framing off the Media3 audio callback into a bounded 8-buffer worker queue. On overload it drops the oldest input buffer and exposes queue-depth/drop counters.
6. Preserved source timing for every generated 20 ms PCM frame. Media3 callback timestamps now travel through the media tap and AudioPipeline instead of being restamped after worker processing; this avoids burst frames receiving nearly identical send timestamps.
7. Kept the continuous windowed-sinc resampler and 16 kHz / 20 ms transport format.
8. Audio Share playback now declares Android `CONTENT_TYPE_MUSIC`; translated Calls keep the helper's speech content type.
9. Exposed receiver queue depth/capacity and Media3 tap queue depth/drop counters in native diagnostics.
10. Shortened optional MediaCodec Opus input/output dequeue waits. PCM remains the default and remains the compatibility fallback.

### Live Translation

1. Kept 40 ms / 24 kHz mono PCM output packets.
2. Credit meter now prefetches the next one-second reservation halfway through the current reservation and settles completed blocks in background tasks. Unused prefetched reservations are settled at zero on MIC OFF. Durable reconciliation remains required for settlement RPC failures.
3. Membership/authorization checks now run in a periodic task instead of awaiting a database verification on each small provider output packet. Media fails closed if the periodic authorization check becomes unavailable.
4. Reconnect audio replay is limited to the last two seconds and at most eight packets, preventing a slow receiver from receiving seconds of stale translated speech.
5. Receiver real-time sequence gaps now advance to the newest packet rather than requesting replay of old PCM. The gap count is tracked; this prioritizes live speech over delayed catch-up.
6. Gateway receiver queue overflow and peak queue depth are now exposed in Live Translation metrics.
7. Receiver PCM player queries native buffered duration every 200 ms while playback is active, rather than querying before and after every incoming chunk. Startup prebuffer defaults to 140 ms; adaptive range is 80–400 ms; excessive backlog threshold is 800 ms; startup wait defaults to 350 ms.
8. Caption-only TTS fallback is warmed when a receiver joins, the audio-arrival fallback timer is reduced to 1.5 seconds, and caption coalescing debounce is reduced to 250 ms.

### WAVE Calls

1. Translated call AudioTrack requested buffer reduced from 160 ms to 120 ms.
2. Translated call startup prebuffer defaults to 120 ms.
3. Native translated-call pending audio ceiling reduced from 600 ms to 320 ms, matching the Flutter-side bounded queue.

## Tests added or updated

- Live credit meter prefetch / partial settlement / failed-provider accounting tests.
- LAN Wi-Fi/Hotspot adaptive floor policy tests.
- Media3 PCM 20 ms source timestamp cadence test.
- Asynchronous media tap ownership and delivery test.
- Translated-call queue policy updated for 320 ms ceiling.

## Important limitations

- No physical Android device is available in this build environment; latency, jitter, speaker presentation, battery, thermal behavior and multi-device throughput are not measured.
- No Flutter SDK / Dart SDK is available here; `flutter analyze`, Flutter widget tests and APK build are not run.
- The 160/200 ms LAN targets and 140 ms translation startup target are tuning starting points, not measured guarantees. They must be A/B tested on representative devices.
- Media3 callback timestamps approximate the callback's monotonic time; Media3's `TeeAudioProcessor.AudioBufferSink` does not expose the source media presentation timestamp in this implementation. True video lip-sync still needs an ExoPlayer audio/video PTS measurement on-device.
- The media tap's bounded queue drops the oldest source block when its worker is behind. This avoids stale buildup but can produce a short audible gap; inspect `mediaTapInputDrops` during device tests.
- MediaCodec Opus remains optional and is not enabled by default. Decoder/encoder compatibility still requires multi-device negotiation and physical tests.
- Live Translation still depends on the cloud Gateway/Gemini path. This change does not implement offline translation or offline receiver delivery.
- Gemini session resumption/GoAway recovery, production TURN, FCM process-dead incoming calls, iOS/Web clients and external configuration remain separate release blockers.

## Build identity

`pubspec.yaml`: `version: 6.3.7+25`

This is a source candidate, not a production-verified APK.
