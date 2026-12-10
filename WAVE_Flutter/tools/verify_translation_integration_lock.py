#!/usr/bin/env python3
"""Integration freeze: verify B baseline's unchanged files including all Android engines."""
import hashlib
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "docs/BUILD15_TRANSLATION_INTEGRATION_LOCK.json"

def digest(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()

def verify(root=ROOT):
    data = json.loads((root / "docs/BUILD15_TRANSLATION_INTEGRATION_LOCK.json").read_text())
    errors = []
    for name, expected in data["protected_file_sha256"].items():
        p = root / name
        if not p.is_file(): errors.append("MISSING original file: " + name)
        elif digest(p) != expected: errors.append("CHANGED original file: " + name)
    for name in data["introduced_approved_files"]:
        if not (root / name).is_file(): errors.append("MISSING approved integration file: " + name)
    approved = set(data["protected_file_sha256"]) | set(data["modified_or_removed_legacy"]) | set(data["introduced_approved_files"]) | {"docs/BUILD15_TRANSLATION_INTEGRATION_LOCK.json"}
    allowed_generated = (".dart_tool/", "build/", "coverage/", ".gradle/", "android/.gradle/", "android/.kotlin/", "android/app/build/", "translation_gateway/.venv/")
    cache_dirs = {"__pycache__", ".pytest_cache"}
    for p in root.rglob("*"):
        if not p.is_file():continue
        relative = p.relative_to(root)
        rel = relative.as_posix()
        if rel in approved or rel.startswith(allowed_generated) or cache_dirs.intersection(relative.parts) or rel.endswith(('.pyc','.pyo')):continue
        if rel in {"android/local.properties", "android/key.properties", ".flutter-plugins-dependencies"} or rel.startswith(".git/"):continue
        errors.append("NEW unapproved file: " + rel)
    return errors

if __name__ == "__main__":
    errors = verify()
    for error in errors:print("FAIL",error)
    if errors:sys.exit(1)
    data=json.loads(MANIFEST.read_text())
    print("PASS —", len(data["protected_file_sha256"]), "B baseline files protected;",len(data["introduced_approved_files"]),"integration additions approved.")
