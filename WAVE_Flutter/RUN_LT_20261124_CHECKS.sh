#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
python3 tools/verify_lt_20261124_source.py
python3 -m pytest translation_gateway/gateway -q
if command -v flutter >/dev/null 2>&1; then
  flutter pub get
  flutter analyze
  flutter test
else
  echo 'Flutter SDK not installed: flutter analyze/test/build NOT EXECUTED. Run on your Android development PC.'
fi
