#!/usr/bin/env python3
"""Verify that the Direct-Only V2 audit accepts the baseline and rejects relay reintroduction."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]

def run(root: Path) -> subprocess.CompletedProcess:
    return subprocess.run(
        [sys.executable, str(root / "tools/direct_only_source_audit.py")],
        cwd=root, capture_output=True, text=True, check=False,
    )

baseline = run(ROOT)
assert baseline.returncode == 0, baseline.stdout + baseline.stderr

with tempfile.TemporaryDirectory(prefix="wave_direct_only_test_") as tmp:
    copy = Path(tmp) / "WAVE_Flutter"
    shutil.copytree(ROOT, copy, ignore=shutil.ignore_patterns(
        ".git", ".dart_tool", "build", "__pycache__", ".gradle"
    ))
    mesh = copy / "android/app/src/main/kotlin/com/x10think/wave/MeshEngine.kt"
    mesh.write_text(mesh.read_text(encoding="utf-8") + "\n// relay child forwarding reintroduced\n", encoding="utf-8")
    result = run(copy)
    assert result.returncode != 0 and "Bluetooth MeshEngine has no relay API" in result.stdout, result.stdout + result.stderr

print("PASS — direct-only baseline accepted; relay reintroduction rejected.")
