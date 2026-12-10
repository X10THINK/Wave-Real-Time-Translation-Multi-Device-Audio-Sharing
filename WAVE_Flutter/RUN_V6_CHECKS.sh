#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

if command -v flutter >/dev/null 2>&1; then
  flutter pub get
  flutter analyze --no-pub
  flutter test --no-pub
else
  echo 'Flutter unavailable: Flutter analyze/tests NOT RUN.'
fi

if command -v kotlinc >/dev/null 2>&1 && command -v java >/dev/null 2>&1; then
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT
  BASE='android/app/src/main/kotlin/com/x10think/wave'
  kotlinc "$BASE/MeshProtocol.kt" tools/ProtocolSelfTest.kt -include-runtime -d "$TMP_DIR/protocol.jar"
  java -jar "$TMP_DIR/protocol.jar"
  kotlinc "$BASE/MeshProtocol.kt" tools/WaveV6ControlProtocolTest.kt -include-runtime -d "$TMP_DIR/control.jar"
  java -jar "$TMP_DIR/control.jar"
  kotlinc "$BASE/DirectPeerPolicy.kt" tools/DirectPeerPolicyTest.kt -include-runtime -d "$TMP_DIR/direct-peer-policy.jar"
  java -jar "$TMP_DIR/direct-peer-policy.jar"
  kotlinc "$BASE/DirectGroupManager.kt" tools/DirectGroupManagerTest.kt -include-runtime -d "$TMP_DIR/direct-groups.jar"
  java -jar "$TMP_DIR/direct-groups.jar"
  kotlinc "$BASE/AdaptivePlayoutPolicy.kt" tools/AdaptivePlayoutPolicyTest.kt -include-runtime -d "$TMP_DIR/adaptive.jar"
  java -jar "$TMP_DIR/adaptive.jar"
  kotlinc "$BASE/SecureEnvelope.kt" "$BASE/LeaderElection.kt" "$BASE/MeshProtocol.kt" tools/WaveV4CoreTest.kt -include-runtime -d "$TMP_DIR/core.jar"
  java -jar "$TMP_DIR/core.jar"
  kotlinc "$BASE/SecureEnvelope.kt" tools/WaveV7CompactInviteTest.kt -include-runtime -d "$TMP_DIR/compact.jar"
  java -jar "$TMP_DIR/compact.jar"
  kotlinc "$BASE/MeshProtocol.kt" "$BASE/MediaPcmBridge.kt" tools/WaveV5MediaPcmTest.kt -include-runtime -d "$TMP_DIR/media.jar"
  java -jar "$TMP_DIR/media.jar"
  kotlinc "$BASE/MeshProtocol.kt" "$BASE/SecureEnvelope.kt" tools/WaveV5UdpLoopbackTest.kt -include-runtime -d "$TMP_DIR/udp.jar"
  java -jar "$TMP_DIR/udp.jar"
else
  echo 'Kotlin compiler unavailable: pure-JVM Kotlin tests NOT RUN.'
fi

python3 tools/direct_only_source_audit.py
python3 tools/v6_source_audit.py
python3 tools/verify_dual_audio_engine_merge.py
python3 tools/verify_audio_share_hard_lock.py
echo 'WAVE Direct-Only V2 checks completed.'
