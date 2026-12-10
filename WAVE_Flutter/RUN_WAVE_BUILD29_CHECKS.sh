#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

if ! command -v flutter >/dev/null 2>&1; then
  echo "ERROR: Flutter SDK is not installed or not on PATH."
  echo "Install Flutter >= 3.12.0, configure Android SDK/JDK, then rerun."
  exit 2
fi

mkdir -p artifacts
flutter doctor -v
flutter pub get
flutter analyze
flutter test
python3 tools/verify_build29_second_round_fixes.py
python3 tools/verify_audio_share_hard_lock.py
python3 tools/direct_only_source_audit.py
python3 tools/verify_android12_splash.py
python3 tools/verify_build26_notifications.py
python3 tools/verify_dual_audio_engine_merge.py
python3 tools/verify_locked_ui_20261201.py
python3 -m pytest -q translation_gateway/gateway
( cd ../wave-calling-gateway && bash RUN_CALL_GATEWAY_TESTS.sh )
flutter build apk --debug
cp build/app/outputs/flutter-apk/app-debug.apk artifacts/WAVE_6.3.7+29-debug.apk
sha256sum artifacts/WAVE_6.3.7+29-debug.apk > artifacts/WAVE_6.3.7+29-debug.apk.sha256

echo "Build 29 debug APK created: artifacts/WAVE_6.3.7+29-debug.apk"
