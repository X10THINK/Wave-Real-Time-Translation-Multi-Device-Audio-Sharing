#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
python -m pytest translation_gateway/gateway -q
python tools/verify_locked_ui_20261201.py
python tools/verify_build26_notifications.py
python tools/source_audit.py
python tools/direct_only_source_audit.py
python tools/v6_source_audit.py
python tools/uiux_report_source_audit.py
python tools/verify_wave_final_source.py
python tools/verify_audio_share_hard_lock.py
if command -v kotlinc >/dev/null && command -v java >/dev/null; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  path='android/app/src/main/kotlin/com/x10think/wave'
  # Compile pure policy tests in one invocation to avoid repeated Kotlin daemon startup.
  kotlinc \
    "$path/TranslationCaptionWire.kt" tools/TranslationCaptionWireTest.kt \
    "$path/DirectPeerPolicy.kt" tools/DirectPeerPolicyTest.kt \
    "$path/DirectGroupManager.kt" tools/DirectGroupManagerTest.kt \
    "$path/AdaptivePlayoutPolicy.kt" tools/AdaptivePlayoutPolicyTest.kt \
    "$path/CallPcmQueuePolicy.kt" tools/CallPcmQueuePolicyTest.kt \
    "$path/LanQualityPolicy.kt" tools/LanQualityPolicyTest.kt \
    "$path/MeshProtocol.kt" "$path/MediaPcmBridge.kt" tools/WaveV5MediaPcmTest.kt \
    tools/MediaSinkOwnershipTest.kt \
    -include-runtime -d "$tmp/policy-tests.jar"
  for test in TranslationCaptionWireTestKt DirectPeerPolicyTestKt DirectGroupManagerTestKt AdaptivePlayoutPolicyTestKt CallPcmQueuePolicyTestKt LanQualityPolicyTestKt WaveV5MediaPcmTestKt MediaSinkOwnershipTestKt; do
    java -cp "$tmp/policy-tests.jar" "com.x10think.wave.$test"
  done
fi
if command -v flutter >/dev/null; then
  flutter pub get
  flutter analyze
  flutter test
  flutter build apk --debug
else
  echo 'Flutter unavailable: Dart analysis, Flutter tests and Android APK build NOT RUN.'
fi
