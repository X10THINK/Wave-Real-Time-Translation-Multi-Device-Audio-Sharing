# WAVE Build 31 Source Changelog — 08 December 2026

Baseline `6.3.7+30` → candidate `6.3.7+31`.

- Added direct-peer adaptive playout stamping in LAN/Wi-Fi/Hotspot and Host-direct Bluetooth.
- Added Android input/output `AudioDeviceCallback` handling for local AudioRecord/AudioTrack recovery.
- Added bounded first-audio recovery and route/media tap diagnostic counters.
- Added Media3 PCM tap queue-age, stale-drop, processed-frame and peak-depth telemetry.
- Added Live Translation first-audio/mid-stream watchdogs, bounded stale-frame handling and explicit local caption-TTS fallback.
- Added Gemini `caption_end` event and Translation Gateway final PCM-tail flush.
- Removed in-session caption rolling truncation for Live Translation and WAVE Calls; added chat-bubble turn rendering.
- Added WAVE Calls first-audio/mid-call fallback and translated-audio output-route diagnostics.
- Added Host `Leave for me` with 30-second rejoin grace, Host `End for everyone` with immediate `room_ended`, and receiver-only Leave.
- Preserved capacities, direct-only Bluetooth, Media3/AudioTrack engines, one-to-one Calls, shared per-language translation streams, Host-paid billing and future-only offline/group-talk features.

See `WAVE_BUILD31_IMPLEMENTATION_REPORT_2026-12-08.md` for issue-by-issue scope and acceptance status.
