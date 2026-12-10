#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
command -v flutter >/dev/null || { echo 'Install Flutter and Android SDK first'; exit 1; }
if [[ ! -f android/gradlew ]]; then flutter create --platforms=android --org com.x10think --project-name wave_flutter .; fi
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
