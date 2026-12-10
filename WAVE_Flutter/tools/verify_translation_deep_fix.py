#!/usr/bin/env python3
"""WAVE 24 Nov Translation-only deep hotfix SHA-256 verification (not APK build)."""
from pathlib import Path
import hashlib
import json
import sys
root=Path(__file__).resolve().parents[1]
manifest=json.loads((root/'docs/TRANSLATION_DEEP_FIX_SHA_MANIFEST.json').read_text())
issues=[]
for category in ('preserved_original','changed_original','new_files'):
    for rel,digest in manifest[category].items():
        p=root/rel
        if not p.is_file():issues.append('MISSING '+rel)
        elif hashlib.sha256(p.read_bytes()).hexdigest()!=digest:
            issues.append('HASH MISMATCH '+rel)
known=set().union(*(set(manifest[c]) for c in ('preserved_original','changed_original','new_files')))
known.add('docs/TRANSLATION_DEEP_FIX_SHA_MANIFEST.json')
ignore={'.git','.dart_tool','.pytest_cache','__pycache__','build','.gradle','.kotlin'}
for p in root.rglob('*'):
    if not p.is_file() or p.suffix in ('.pyc','.pyo') or set(p.relative_to(root).parts)&ignore:
        continue
    rel=p.relative_to(root).as_posix()
    if rel not in known:issues.append('UNREVIEWED FILE '+rel)
for name in issues:print('FAIL '+name)
if issues:sys.exit(1)
print('PASS: original preserved',len(manifest['preserved_original']))
print('PASS: original Translation files intentionally modified',len(manifest['changed_original']))
print('PASS: new audited source/docs/verification files',len(manifest['new_files']))
print('PASS: entire source tree integrity; Audio Share and UI untouched')
print('BUILD BLOCKER: original package lacks android/gradle/wrapper/gradle-wrapper.jar; APK not certified')
