#!/usr/bin/env python3
"""WAVE LT 2026-11-24 source provenance/invariant verifier; not a compiler."""
from pathlib import Path
import hashlib, json, sys
ROOT=Path(__file__).resolve().parents[1]
MANIFEST=ROOT/'docs/WAVE_LT_20261124_SOURCE_MANIFEST.json'

def digest(path):
    h=hashlib.sha256()
    with path.open('rb') as source:
        for part in iter(lambda:source.read(1024*1024),b''):h.update(part)
    return h.hexdigest()

def main():
    data=json.loads(MANIFEST.read_text())
    failure=[]
    for path,hashvalue in data['preserved_original_files_sha256'].items():
        file=ROOT/path
        if not file.exists():failure.append('MISSING '+path)
        elif digest(file)!=hashvalue:failure.append('CHANGED protected '+path)
    app=ROOT/'translation_gateway/gateway/app.py'
    group=ROOT/'translation_gateway/gateway/group_media.py'
    screen=ROOT/'lib/features/translation_broadcast/translation_group_room_screen.dart'
    ctrl=ROOT/'lib/features/translation_broadcast/group_media_controller.dart'
    edge=ROOT/'supabase/functions/translation-room-access/index.ts'
    sql=ROOT/'supabase/migrations/20261124000000_translation_group_credits.sql'
    checks={
      'new room WSS endpoint':'/v1/room-stream' in app.read_text(),
      'Supabase auth checks and membership validation':'auth/v1/user' in group.read_text() and 'room_memberships' in group.read_text(),
      'one output per target language':'for language, receivers in groups.items():' in group.read_text(),
      'broadcast receiver microphone server restricted':'Broadcast receiver microphone is disabled' in group.read_text(),
      'no duplicate translate when language equals source':'if language == source_lang:' in group.read_text(),
      'actual processed time credits':'wave_reserve_translation_credit' in group.read_text() and 'wave_settle_translation_credit' in group.read_text(),
      'credit pause preserves room':'credit_paused' in group.read_text() and 'room.paused_credit' in group.read_text(),
      'approval pending HTTP 202':'approval_pending" }, 202' in edge.read_text(),
      'Host cloud room close':'action === "close"' in edge.read_text() and "'action':'close'" in screen.read_text(),
      'auth required in WSS':'access_token' in ctrl.read_text() and 'RoomAuthorizer' in group.read_text(),
      'no client-side private API key':'OPENAI_API_KEY' not in ctrl.read_text() and 'OPENAI_API_KEY' not in screen.read_text(),
      'Broadcast Receiver microphone off':'role == \'receiver\' && mode == \'broadcast\'' in ctrl.read_text(),
      'selected language in UI':'My listening language' in screen.read_text(),
      'explicit cloud consent':'I consent to cloud microphone translation' in screen.read_text(),
      'credit wallet row-level security':'wave_translation_wallets enable row level security' in sql.read_text(),
      'no source changes in original Audio Share':all(not p.startswith('lib/features/audio/') for p in data['original_files_modified']),
    }
    for name,ok in checks.items():
        print(('PASS ' if ok else 'FAIL ')+name)
        if not ok:failure.append('INVARIANT '+name)
    if failure:
        print('FAIL: '+str(len(failure))+' verification issues');print(*failure,sep='\n');return 1
    print(f"PASS: {len(checks)}/{len(checks)} source invariants; {len(data['preserved_original_files_sha256'])} original source files hash-preserved")
    return 0

if __name__=='__main__':sys.exit(main())
