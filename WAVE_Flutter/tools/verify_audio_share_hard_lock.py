#!/usr/bin/env python3
"""WAVE Audio Share baseline verification (translation-only changes permitted)."""
from __future__ import annotations
import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

NAME = 'docs/WAVE_AUDIO_SHARE_HARD_LOCK_20261205.json'
IGNORED_DIRS = {'.git','.dart_tool','.idea','.vscode','.gradle','build','.flutter-plugins','__pycache__','.pytest_cache','.venv','venv','node_modules','.fvm','coverage'}
IGNORED_FILES = {'.DS_Store','Thumbs.db','.flutter-plugins-dependencies'}


def sha(path):
    h=hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda:stream.read(1048576),b''):
            h.update(chunk)
    return h.hexdigest()


def permitted_new(rel, prefixes, guard):
    if rel in guard: return True
    if rel.startswith(('lib/features/translation/','lib/features/translation_broadcast/','lib/features/translation_chat/','lib/features/translation_room/','translation_gateway/','supabase/functions/translation-room-access/','supabase/functions/openai-realtime-token/')): return True
    # New migration files should be explicitly translation-labelled; NOT any arbitrary Supabase migration.
    if re.fullmatch(r'supabase/migrations/[0-9]{14}_[a-z0-9_]*(translation|translate|room|credit|language)[a-z0-9_]*\.sql',rel): return True
    if re.fullmatch(r'test/(translation|sihan)[a-z0-9_]*_test\.dart',rel): return True
    if re.fullmatch(r'tools/(test_|verify_)[a-z0-9_]*translation[a-z0-9_]*\.py',rel): return True
    if re.fullmatch(r'docs/[A-Za-z0-9_-]*(TRANSLATION|TRANSLATE|S2S)[A-Za-z0-9_.-]*\.(md|json|pdf)',rel): return True
    if rel.startswith('android/app/src/main/kotlin/com/x10think/wave/translation/') and rel.endswith('.kt'): return True
    return False


def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--root',type=Path,default=Path(__file__).resolve().parents[1])
    ap.add_argument('--manifest',type=Path)
    args=ap.parse_args()
    root=args.root.resolve()
    mf=args.manifest or (root/NAME)
    if not mf.is_file():
        print('FAIL: lock manifest missing:',mf);return 2
    doc=json.loads(mf.read_text(encoding='utf-8'))
    locked=doc['locked_files']; mutable=doc['mutable_baseline_file_hashes']; guard=set(doc['guard_added_files'])
    prefixes=doc['mutable_prefixes']; exact=set(doc['mutable_existing_exact'])
    approved_ui = doc.get('approved_ui_file_hashes', {})
    errors=[]
    for rel,expected in (locked | approved_ui).items():
        path=root/rel
        if not path.is_file() or path.is_symlink():errors.append('MISSING/UNSAFE PROTECTED: '+rel)
        elif sha(path)!=expected:errors.append('CHANGED PROTECTED: '+rel)
    for rel in mutable:
        p=root/rel
        if not p.is_file() or p.is_symlink():errors.append('MISSING TRANSLATION BASELINE: '+rel)
    known=set(locked)|set(mutable)|guard|set(approved_ui)
    for p in root.rglob('*'):
        relp=p.relative_to(root)
        if any(part in IGNORED_DIRS for part in relp.parts):continue
        rel=relp.as_posix()
        if p.is_symlink():errors.append('SYMLINK NOT ALLOWED: '+rel); continue
        if not p.is_file():continue
        if p.name in IGNORED_FILES or p.suffix in {'.pyc','.pyo'}:continue
        if rel == 'android/local.properties' or rel.startswith('android/.kotlin/'):
            continue
        if rel not in known and not permitted_new(rel,prefixes,guard): errors.append('UNAPPROVED NEW FILE: '+rel)
    if errors:
        print(f'FAIL: WAVE Audio Share source lock ({len(errors)} violation(s))')
        for item in errors[:100]: print('  -',item)
        if len(errors)>100:print('  ...',len(errors)-100,'more')
        return 1
    print('PASS: WAVE Audio Share lock')
    print('  protected baseline files:',len(locked))
    print('  translation-owned baseline files:',len(mutable))
    print('  approved UI file hashes:',len(approved_ui))
    print('  Protected source and approved UI hashes matched.')
    return 0

if __name__=='__main__':sys.exit(main())
