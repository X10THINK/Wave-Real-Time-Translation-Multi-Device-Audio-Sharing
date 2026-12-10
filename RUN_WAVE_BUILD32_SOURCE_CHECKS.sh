#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT/WAVE_Flutter"
python3 -m compileall -q translation_gateway/gateway tools
python3 -m pytest -q translation_gateway/gateway
python3 tools/verify_build31_posttest_workorder.py
python3 tools/verify_locked_ui_20261201.py
python3 tools/verify_build26_notifications.py
python3 tools/source_audit.py
python3 tools/direct_only_source_audit.py
python3 tools/v6_source_audit.py
python3 tools/uiux_report_source_audit.py
python3 tools/verify_wave_final_source.py
python3 tools/verify_audio_share_hard_lock.py
python3 tools/verify_build32_bluetooth_audio.py
( cd "$ROOT/wave-calling-gateway" && python3 -m pytest -q gateway )
if command -v kotlinc >/dev/null && command -v java >/dev/null; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  path='android/app/src/main/kotlin/com/x10think/wave'
  kotlinc \
    "$path/TranslationCaptionWire.kt" tools/TranslationCaptionWireTest.kt \
    "$path/DirectPeerPolicy.kt" tools/DirectPeerPolicyTest.kt \
    "$path/DirectGroupManager.kt" tools/DirectGroupManagerTest.kt \
    "$path/AdaptivePlayoutPolicy.kt" tools/AdaptivePlayoutPolicyTest.kt \
    "$path/CallPcmQueuePolicy.kt" tools/CallPcmQueuePolicyTest.kt \
    "$path/LanQualityPolicy.kt" tools/LanQualityPolicyTest.kt \
    "$path/MeshProtocol.kt" \
    "$path/BluetoothCodecPolicy.kt" \
    tools/BluetoothCodecPolicyTest.kt tools/MeshProtocolCodecCapabilityTest.kt \
    -include-runtime -d "$tmp/build32-policy-tests.jar"
  for test in TranslationCaptionWireTestKt DirectPeerPolicyTestKt DirectGroupManagerTestKt AdaptivePlayoutPolicyTestKt CallPcmQueuePolicyTestKt LanQualityPolicyTestKt BluetoothCodecPolicyTestKt MeshProtocolCodecCapabilityTestKt; do
    java -cp "$tmp/build32-policy-tests.jar" "com.x10think.wave.$test"
  done
else
  echo 'kotlinc/java unavailable: pure Kotlin policy tests NOT RUN.'
  exit 2
fi
echo 'Build 32 source checks complete. Flutter/Android build and four-phone physical acceptance are not implied.'
