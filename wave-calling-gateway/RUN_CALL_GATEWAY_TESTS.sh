#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
python -m pytest gateway/test_call_translate_app.py gateway/test_gemini_live_s2s.py gateway/test_audio_pacing.py -q
