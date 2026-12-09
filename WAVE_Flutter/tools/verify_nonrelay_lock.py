#!/usr/bin/env python3
"""Compatibility entry point for the approved Bluetooth Direct-Only V2 audit."""
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
AUDIT = ROOT / "tools/direct_only_source_audit.py"

if __name__ == "__main__":
    print("Legacy Build15 non-relay lock is superseded by the approved Direct-Only Adaptive Audio V2 audit.")
    result = subprocess.run([sys.executable, str(AUDIT)], cwd=ROOT, check=False)
    raise SystemExit(result.returncode)
