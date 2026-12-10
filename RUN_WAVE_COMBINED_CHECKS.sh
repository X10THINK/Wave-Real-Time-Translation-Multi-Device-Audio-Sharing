#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
( cd "$ROOT/WAVE_Flutter" && bash RUN_TRANSLATION_CHECKS.sh )
( cd "$ROOT/wave-calling-gateway" && bash RUN_CALL_GATEWAY_TESTS.sh )
echo 'WAVE combined source checks completed. No APK build or gateway deployment was performed.'
