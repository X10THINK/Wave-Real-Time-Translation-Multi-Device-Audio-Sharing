#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
command -v flutter >/dev/null 2>&1 || { echo "ERROR: Flutter SDK is not on PATH."; exit 2; }
grep -qx 'version: 6.3.7+31' pubspec.yaml || { echo "ERROR: Expected pubspec version 6.3.7+31."; exit 3; }
mkdir -p artifacts
bash ../RUN_WAVE_BUILD31_SOURCE_CHECKS.sh
flutter doctor -v
flutter pub get
flutter analyze
flutter test
python3 tools/verify_build31_posttest_workorder.py
python3 tools/verify_audio_share_hard_lock.py
python3 tools/direct_only_source_audit.py
python3 tools/verify_android12_splash.py
python3 tools/verify_build26_notifications.py
python3 tools/verify_dual_audio_engine_merge.py
python3 tools/verify_locked_ui_20261201.py
python3 tools/verify_wave_final_source.py
python3 -m pytest -q translation_gateway/gateway
( cd ../wave-calling-gateway && bash RUN_CALL_GATEWAY_TESTS.sh )
flutter build apk --debug
cp build/app/outputs/flutter-apk/app-debug.apk artifacts/WAVE_6.3.7+31-debug.apk
sha256sum artifacts/WAVE_6.3.7+31-debug.apk > artifacts/WAVE_6.3.7+31-debug.apk.sha256
echo "Build 31 debug APK created: $ROOT/artifacts/WAVE_6.3.7+31-debug.apk"
