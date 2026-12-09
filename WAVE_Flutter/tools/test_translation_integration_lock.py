#!/usr/bin/env python3
"""Test that the integration lock blocks changes to B's shared engine."""
from pathlib import Path
from tempfile import TemporaryDirectory
import sys
sys.path.insert(0, str(Path(__file__).resolve().parent))
from verify_translation_integration_lock import ROOT, verify

assert verify() == [], 'Integration source should pass unchanged-file checksum checks.'
with TemporaryDirectory() as directory:
    fixture = Path(directory)
    manifest = Path('docs/BUILD15_TRANSLATION_INTEGRATION_LOCK.json')
    (fixture / manifest).parent.mkdir()
    (fixture / manifest).write_bytes((ROOT / manifest).read_bytes())
    bridge = Path('lib/core/native/wave_native.dart')
    (fixture / bridge).parent.mkdir(parents=True)
    (fixture / bridge).write_bytes((ROOT / bridge).read_bytes() + b"\n// unauthorized engine edit\n")
    cache = fixture / 'translation_gateway/gateway/.pytest_cache/nodeids'
    cache.parent.mkdir(parents=True)
    cache.write_text('[]')
    errors = verify(fixture)
    assert f'CHANGED original file: {bridge.as_posix()}' in errors
    assert all('.pytest_cache' not in error for error in errors)
print('PASS — original bridge protected against edits; generated pytest files ignored.')
