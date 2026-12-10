#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
python -m gateway.config_check
exec python -m uvicorn gateway.call_translate_app:app --host "${WAVE_CALL_GATEWAY_HOST:-0.0.0.0}" --port "${WAVE_CALL_GATEWAY_PORT:-8011}" --workers 1
