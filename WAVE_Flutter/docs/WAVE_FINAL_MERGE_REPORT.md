# WAVE 6.3.6+18 - Complete Source Merge

Main: Theme Color ZIP A. Donor: WAVE_Flutter.zip. UX: November 29 handoff PDF.

## Included
1. Connecting loader in header, no separate connecting animation card.
2. QR Bluetooth auto-connect for explicit MAC or uniquely paired device.
3. Wi-Fi and Bluetooth enabled checks; Hotspot confirmation popup.
4. Redundant technical network/status cards removed; peers and approvals retained.
5. Host room code reduced to six readable characters; secure QR secret unchanged.
6. Real new buffering/disconnect warnings only, auto-hide after 6 seconds.
7. Host summary consolidated (Peers, My WAVE Room, Method) and QR moved to header.
8. Separate Host Playback Controls and QR cards removed; actual pause/resume remain as compact buttons.

## Translation
Gemini live streaming gateway, Translation Flutter features, microphone filtering and backend tests taken from donor. This is not a verified provider deployment. Receiver requires network. Donor experimental translated PCM relay was disabled because it requires replacing ZIP A's native engine.

## Engine
ZIP A Bluetooth, Wi-Fi, audio and relay transport remains byte-identical; MainActivity only receives wifiReady query for user interface, and two playout policy guards prevent bad telemetry values from affecting tuning. Hash manifest provided. No measured device performance gains claimed.

## Tests
113 Python gateway unit tests passed. Dart and Kotlin grammar parsing found no errors.
No Android or Flutter APK compilation, phone tests, live API tests, cloud rollout or billing deployment performed. The output is an INTEGRATION SOURCE build, not a device-certified production release.

See WAVE_FINAL_MERGE_CHANGELOG.json for the full changed, added and removed file list.
