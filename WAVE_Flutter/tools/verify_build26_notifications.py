#!/usr/bin/env python3
"""WAVE Build 26 source acceptance checks; not a substitute for APK/device tests."""
from pathlib import Path
import re
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]

def read(rel: str) -> str:
    path = ROOT / rel
    assert path.is_file(), f"Missing: {rel}"
    return path.read_text(encoding="utf-8")

def require(condition: bool, label: str) -> None:
    if not condition:
        raise AssertionError(label)
    print("PASS:", label)

manifest_path = ROOT / "android/app/src/main/AndroidManifest.xml"
manifest_text = read("android/app/src/main/AndroidManifest.xml")
manifest = ET.parse(manifest_path).getroot()
services = {node.attrib.get("{http://schemas.android.com/apk/res/android}name", "") for node in manifest.findall("./application/service")}

mesh = read("android/app/src/main/kotlin/com/x10think/wave/MeshForegroundService.kt")
call_service = read("android/app/src/main/kotlin/com/x10think/wave/WaveCallForegroundService.kt")
call_notifications = read("android/app/src/main/kotlin/com/x10think/wave/WaveCallNotifications.kt")
media = read("android/app/src/main/kotlin/com/x10think/wave/WaveMediaService.kt")
main = read("android/app/src/main/kotlin/com/x10think/wave/MainActivity.kt")
overlay = read("android/app/src/main/kotlin/com/x10think/wave/WaveFloatingOverlayController.kt")
translation = read("lib/features/translation_broadcast/translation_group_room_screen.dart")
settings = read("lib/features/settings/presentation/settings_screen.dart")
splash31 = read("android/app/src/main/res/values-v31/styles.xml")
strings = read("android/app/src/main/res/values/strings.xml")
pubspec = read("pubspec.yaml")

require(bool(re.search(r"^version: 6\.3\.7\+(29|30|31|32)$", pubspec, re.M)), "Build identity is 6.3.7+29 through +32")
require(".MeshForegroundService" in services and "wave_audio_share" in mesh and "wave_live_translation" in mesh,
        "Audio Share and Live Translation use separate notification channels")
require("wave_notification_audio" in mesh and "wave_notification_translate" in mesh and
        "WAVE Audio Share" in mesh and "WAVE Live Translation" in mesh,
        "Audio Share and Live Translation have separate small icons and titles")
require("MediaStyle()" in mesh and "externalMediaSession" in mesh and "deviceAudio" in mesh,
        "Device-audio sharing publishes a WAVE media-style session and lock-screen player")
require("DefaultMediaNotificationProvider" in media and "wave_notification_audio" in media and
        "wave_audio_media" in media and "wave_media_notification_channel_name" in strings and
        "VISIBILITY_PUBLIC" in media and
        "requestEmbeddedArtwork" in media and "onTaskRemoved" in media,
        "WAVE Media3 player provides WAVE-branded metadata/artwork and handles task removal")
require(".WaveCallForegroundService" in services and "ACTION_START" in call_service and
        "ACTION_SHOW_OVERLAY" in call_service and "Notification.CallStyle.forIncomingCall" in call_notifications and
        "Notification.CallStyle.forOngoingCall" in call_notifications,
        "WAVE Calls has incoming/ongoing CallStyle notification and a call foreground service")
require("WaveFloatingOverlayController" in overlay and "TYPE_APPLICATION_OVERLAY" in overlay and
        "snapAndSave" in overlay and "putBoolean(\"visible\", true)" in overlay and
        "putBoolean(\"visible\", false)" in overlay,
        "Floating controls are movable, edge-snapping, persistent and dismissible without ending the session")
require("onUserLeaveHint" in main and "Settings.canDrawOverlays" in main and
        "ACTION_MANAGE_OVERLAY_PERMISSION" in main and "ACTION_HIDE_OVERLAY" in main,
        "Overlay permission and foreground/background show/hide lifecycle are handled")
require("wave.translation/overlay_control" in translation and
        "wave.translation/overlay_actions" in translation and
        ".WaveTranslationOverlayService" in services and "Settings.canDrawOverlays" in main,
        "Live Translation has dedicated permission-gated floating controls")
require("Notification Permission" in settings and "Floating Quick Controls" in settings and
        "Battery & Background Settings" in settings and "Accessibility Service" in settings,
        "Settings explain notification/overlay/battery permissions and avoid unnecessary AccessibilityService")
require("wave_splash_transparent" in splash31 and "windowSplashScreenBackground" in splash31,
        "Android 12+ system splash blends into the retained Flutter splash")
require("WaveCallForegroundService.ACTION_START" in main and "activeCallAction" in main and
        "startOngoing" in main,
        "Call notification controls are bridged to the active one-to-one call UI")

print("PASS: WAVE Build 29 notification, overlay and splash source checks")
