#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
python3 tools/verify_nonrelay_lock.py
echo 'Direct-Only V2 source audit passed.'
