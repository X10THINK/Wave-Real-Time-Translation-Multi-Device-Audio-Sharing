#!/usr/bin/env python3
"""Compatibility entry point; supersedes the previous Oboe/native-libopus merge audit."""
from pathlib import Path
import subprocess
import sys
ROOT = Path(__file__).resolve().parents[1]
raise SystemExit(subprocess.call([sys.executable, str(ROOT / "tools/verify_wave_final_source.py")], cwd=ROOT))
