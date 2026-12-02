#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
if command -v kotlinc >/dev/null && command -v java >/dev/null; then
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT
  BASE='android/app/src/main/kotlin/com/x10think/wave'
  kotlinc "$BASE/MeshProtocol.kt" tools/ProtocolSelfTest.kt -include-runtime -d "$TMP_DIR/protocol.jar"
  java -jar "$TMP_DIR/protocol.jar"
  kotlinc "$BASE/MeshProtocol.kt" tools/WaveV6ControlProtocolTest.kt -include-runtime -d "$TMP_DIR/control.jar"
  java -jar "$TMP_DIR/control.jar"
  kotlinc "$BASE/RelayLinkPolicy.kt" tools/RelayLinkPolicyTest.kt -include-runtime -d "$TMP_DIR/relay-policy.jar"
  java -jar "$TMP_DIR/relay-policy.jar"
  kotlinc "$BASE/SecureEnvelope.kt" "$BASE/LeaderElection.kt" "$BASE/MeshProtocol.kt" tools/WaveV4CoreTest.kt -include-runtime -d "$TMP_DIR/core.jar"
  java -jar "$TMP_DIR/core.jar"
  kotlinc "$BASE/SecureEnvelope.kt" tools/WaveV7CompactInviteTest.kt -include-runtime -d "$TMP_DIR/compact.jar"
  java -jar "$TMP_DIR/compact.jar"
  kotlinc "$BASE/MeshProtocol.kt" "$BASE/MediaPcmBridge.kt" tools/WaveV5MediaPcmTest.kt -include-runtime -d "$TMP_DIR/media.jar"
  java -jar "$TMP_DIR/media.jar"
  kotlinc "$BASE/MeshProtocol.kt" "$BASE/SecureEnvelope.kt" tools/WaveV5UdpLoopbackTest.kt -include-runtime -d "$TMP_DIR/udp.jar"
  java -jar "$TMP_DIR/udp.jar"
fi
echo 'Checks completed.'
