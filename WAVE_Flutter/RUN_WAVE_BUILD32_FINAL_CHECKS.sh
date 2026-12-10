#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
command -v flutter >/dev/null 2>&1 || { echo 'ERROR: Flutter SDK is not on PATH.'; exit 2; }
grep -qx 'version: 6.3.7+32' pubspec.yaml || { echo 'ERROR: Expected pubspec version 6.3.7+32.'; exit 3; }
bash ../RUN_WAVE_BUILD32_SOURCE_CHECKS.sh
flutter doctor -v
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
mkdir -p artifacts
cp build/app/outputs/flutter-apk/app-debug.apk artifacts/WAVE_6.3.7+32-debug.apk
sha256sum artifacts/WAVE_6.3.7+32-debug.apk > artifacts/WAVE_6.3.7+32-debug.apk.sha256
echo "Build 32 debug APK created: $ROOT/artifacts/WAVE_6.3.7+32-debug.apk"
echo 'Physical four-phone Bluetooth acceptance is still required.'
