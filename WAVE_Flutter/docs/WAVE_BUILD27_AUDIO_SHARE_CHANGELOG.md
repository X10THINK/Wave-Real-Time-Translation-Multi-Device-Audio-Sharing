# Build 27 changelog

* Changed receiver clock filtering, capture timestamps, group deadlines, LAN feedback and queue admission.
* Mapped built-in player audio PTS to the host presentation timeline. Added an audiovisual timing fixture and clock/timeline regressions.
* Updated Bluetooth discovery and pairing, session cleanup, translation continuity, Calls and Settings flows, music controls and poll lifetime.
* Updated the Android/Flutter build configuration, automated UI checks, historical UI expectations superseded by the handoff, and protected file hashes.

## Compatibility and rollback

Build 27 uses package com.x10think.wave, version name 6.3.7 and version code 27. There is no service or database migration. Existing frame layouts and the default 16 kHz profile are preserved. Mixed-version interoperability needs phone testing. To roll back source, use the original Build 26 ZIP. Android requires a matching signature for in-place updates and generally prevents a version-code downgrade. Reinstallation can erase local app data.

## Source inventory

Changed donor files

- android/app/build.gradle.kts
- android/app/src/main/AndroidManifest.xml
- android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java
- android/app/src/main/kotlin/com/x10think/wave/AudioPipeline.kt
- android/app/src/main/kotlin/com/x10think/wave/LanEngine.kt
- android/app/src/main/kotlin/com/x10think/wave/LanPlaybackTimeline.kt
- android/app/src/main/kotlin/com/x10think/wave/MainActivity.kt
- android/app/src/main/kotlin/com/x10think/wave/MediaPcmBridge.kt
- android/app/src/main/kotlin/com/x10think/wave/MeshEngine.kt
- android/app/src/main/kotlin/com/x10think/wave/MeshForegroundService.kt
- android/app/src/main/kotlin/com/x10think/wave/WaveMediaService.kt
- android/app/src/main/kotlin/com/x10think/wave/WaveTranslationOverlayService.kt
- android/app/src/main/res/values-v31/styles.xml
- android/gradle.properties
- docs/WAVE_AUDIO_SHARE_HARD_LOCK_20261205.json
- lib/core/media/wave_media_playback.dart
- lib/core/native/wave_native.dart
- lib/core/navigation/main_shell.dart
- lib/core/theme/wave_theme.dart
- lib/features/media/presentation/wave_media_screen.dart
- lib/features/media/presentation/wave_music_presentation.dart
- lib/features/session_flow/presentation/live_network_widgets.dart
- lib/features/settings/presentation/settings_screen.dart
- lib/features/translation/presentation/viewmodels/translation_session_view_model.dart
- lib/features/translation_broadcast/translation_group_room_screen.dart
- lib/features/translation_chat/presentation/views/translation_chat_home.dart
- lib/features/wave_call/wave_call_pages.dart
- lib/features/wave_call/wave_call_ui.dart
- pubspec.yaml
- test/audit_layout_test.dart
- test/wave_ui_changes_test.dart
- test/widget_smoke_test.dart
- tools/LanPlaybackTimelineTest.kt
- tools/uiux_report_source_audit.py
- tools/verify_build26_notifications.py
- tools/verify_locked_ui_20261201.py
- tools/verify_wave_final_source.py

Added files

- android/app/src/main/kotlin/com/x10think/wave/ReceiverClock.kt
- android/app/src/main/kotlin/com/x10think/wave/WaveBluetoothDiscovery.kt
- docs/WAVE_BUILD27_AUDIO_SHARE_CHANGELOG.md
- docs/WAVE_BUILD27_AUDIO_SHARE_SYNC_IMPLEMENTATION_REPORT.md
- docs/WAVE_BUILD27_AUDIO_SHARE_TEST_RESULTS.md
- tools/ReceiverClockTest.kt
- tools/fixtures/wave_flash_beep.mp4
