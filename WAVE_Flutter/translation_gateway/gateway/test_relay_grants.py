import base64
from dataclasses import replace

from .group_media import RoomPrincipal
from .room_live_s2s import _relay_allowed, _relay_grant


def test_keys_match_only_within_stream_language_and_time_slot():
    listener = RoomPrincipal('listener-a', 'host', 'receiver', 'WAVE1234',
                             'broadcast', 'ta', 'en', 4)
    grant = _relay_grant(listener, 'stream', 120.1)
    assert len(base64.b64decode(grant['key'])) == 32
    assert 0 < grant['expires_in_ms'] <= 30000
    assert _relay_grant(replace(listener, user_id='listener-b'), 'stream', 131)['key'] == grant['key']
    assert _relay_grant(replace(listener, target='si'), 'stream', 131)['key'] != grant['key']
    assert _relay_grant(replace(listener, room_id='WAVE5678'), 'stream', 131)['key'] != grant['key']
    assert _relay_grant(listener, 'new-stream', 131)['key'] != grant['key']
    assert _relay_grant(listener, 'stream', 150)['key'] != grant['key']


def test_relay_requires_authorized_lan_broadcast_receiver():
    listener = RoomPrincipal('listener', 'host', 'receiver', 'WAVE1234',
                             'broadcast', 'ta', 'en', 4, 'wifi')
    assert _relay_allowed(listener)
    assert _relay_allowed(replace(listener, relay_transport='hotspot'))
    assert not _relay_allowed(replace(listener, relay_transport='bluetooth'))
    assert not _relay_allowed(replace(listener, relay_transport=''))
    assert not _relay_allowed(replace(listener, role='host'))
    assert not _relay_allowed(replace(listener, mode='conversation'))
