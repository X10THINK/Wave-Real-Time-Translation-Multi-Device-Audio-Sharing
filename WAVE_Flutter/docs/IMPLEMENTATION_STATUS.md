# WAVE V4 — Implementation Status

Source added ≠ device verified. This is an integration source project, not a certified final release.

| Requirement | V4 source status | Android/device verified? |
|---|---|---|
| Approved aqua/teal UI, two features, 3 tabs, network→role | Retained | No |
| Native Wi-Fi/Hotspot LAN audio/session | Present, initial | No |
| Bluetooth direct-only Host/Receiver connections | V2 source implemented; four-phone hardware verification pending | No |
| Full autonomous Bluetooth multi-hop mesh | INCOMPLETE | No |
| Seamless Bluetooth/Wi-Fi/hotspot transport switching | INCOMPLETE | No |
| LAN Host election/Receiver→Host | Fixed roster, quorum and rejoin (experimental) | No |
| Full consensus, split-brain-safe dynamic membership | INCOMPLETE | No |
| Authenticated encrypted stream | AES-256-GCM group secret on LAN and RFCOMM frames; identity/rekey still missing | Crypto unit tests only |
| Opus | Experimental Android MediaCodec code; PCM fallback | No |
| Time-stamped playout, duplicate suppression | Present, limited | Pure Kotlin format/clock tests only |
| Verified low-latency inter-receiver synchronization | INCOMPLETE | No |
| Host movie video + audio, receiver audio only | Media3 service + consented audio capture | No |
| Automatic host-video-to-receiver-audio lip-sync | INCOMPLETE | No |
| Media player survives Flutter screen disposal | Native Media3 service | No |
| Media survives Android force-stop/process termination seamlessly | NOT POSSIBLE TO GUARANTEE | No |
| Azure AI Speech Translation live API | NOT CONNECTED (no credentials) | No |
| Flutter analyze, tests, Android APK build | NOT RUN (Flutter/Android SDK absent) | No |

See `V4_IMPLEMENTATION_AUDIT.md` for precise limitations and evidence.
