"""Regression tests for issues reproduced by WAVE 24 Nov deep audit.

No network, paid provider or device required.
"""
import asyncio
from datetime import datetime, timedelta, timezone
import httpx
import pytest
from gateway.group_media import (GroupMediaRoom, Listener, RoomPrincipal,
    RoomAccessError, RoomAccessUnavailable, RoomAuthorizer)


class Link:
    def __init__(self): self.closed = False
    async def close(self, **_): self.closed = True


class Ledger:
    def __init__(self): self.reservations = []; self.settlements = []
    async def reserve(self, host, key, ms):
        self.reservations.append(key)
        return True
    async def settle(self, key, success): self.settlements.append((key, success))


class Processor:
    def __init__(self):
        self.started = asyncio.Event()
        self.release = asyncio.Event()
        self.hold = False
        self.translate_started = []
    async def recognize(self, pcm):
        self.started.set()
        if self.hold: await self.release.wait()
        return 'Hello'
    async def translate(self, text, src, target):
        self.translate_started.append(target)
        return target
    async def speak(self, text, lang): return 'audio/mpeg', b'dummy'+lang.encode()
    async def close(self): pass


def make_room():
    proc, ledger = Processor(), Ledger()
    room = GroupMediaRoom('WAVE1234','host','broadcast','ta',21,proc,ledger)
    host = Listener(RoomPrincipal('host','host','host','WAVE1234','broadcast','ta','ta',21),Link())
    rx = Listener(RoomPrincipal('rx','host','receiver','WAVE1234','broadcast','ta','en',21),Link())
    room.subscribe(host);room.subscribe(rx)
    return room, host, rx, proc, ledger


@pytest.mark.asyncio
async def test_cancelled_processing_refunds_once():
    room,host,_,p,b = make_room();p.hold=True
    job=asyncio.create_task(room.route_audio(host,b'\x01\x00'*16000,1000))
    await p.started.wait();job.cancel()
    with pytest.raises(asyncio.CancelledError): await job
    await room.drain_refunds()
    assert len(b.reservations)==1 and b.settlements==[(b.reservations[0],False)]


@pytest.mark.asyncio
async def test_revoked_host_during_processing_cannot_send_or_charge():
    room,host,rx,p,b=make_room();p.hold=True
    allowed=True
    async def verify(member):
        if member is host and not allowed: raise RoomAccessError('Membership revoked')
        return member.principal
    room.validate_member=verify
    job=asyncio.create_task(room.route_audio(host,b'\x01\x00'*16000,1000))
    await p.started.wait();allowed=False;p.release.set()
    with pytest.raises(RoomAccessError):await job
    assert rx.out.empty() and b.settlements[0][1] is False


@pytest.mark.asyncio
async def test_host_leave_invalidates_inflight_and_queued_frames():
    room,host,rx,p,b=make_room();p.hold=True
    rx.out.put_nowait({'type':'segment','language':'en'})
    job=asyncio.create_task(room.route_audio(host,b'\x01\x00'*16000,1000))
    await p.started.wait();room.unsubscribe(host);p.release.set()
    with pytest.raises(RoomAccessError):await job
    assert rx.out.empty() and b.settlements[0][1] is False


@pytest.mark.asyncio
async def test_temporary_auth_outage_preserves_receiver_membership():
    room,host,rx,p,b=make_room()
    async def verify(member):
        if member is rx:raise RoomAccessUnavailable('temporary outage')
        return member.principal
    room.validate_member=verify
    with pytest.raises(RoomAccessUnavailable):
        await room.route_audio(host,b'\x01\x00'*16000,1000)
    assert not rx.connection.closed and room.members.get('rx') is rx
    assert b.reservations == []


@pytest.mark.asyncio
async def test_owner_replacement_invalidates_old_host_work():
    room,host,rx,p,b=make_room();p.hold=True
    job=asyncio.create_task(room.route_audio(host,b'\x01\x00'*16000,1000))
    await p.started.wait()
    replacement=Listener(host.principal,Link())
    room.subscribe(replacement);p.release.set()
    with pytest.raises(RoomAccessError): await job
    assert rx.out.empty() and b.settlements[0][1] is False


@pytest.mark.asyncio
async def test_multi_language_reuse_still_once_each():
    room,host,rx,p,b=make_room()
    si=Listener(RoomPrincipal('si','host','receiver','WAVE1234','broadcast','ta','si',21),Link())
    rx2=Listener(RoomPrincipal('rx2','host','receiver','WAVE1234','broadcast','ta','en',21),Link())
    room.subscribe(si);room.subscribe(rx2)
    count=await room.route_audio(host,b'\x01\x00'*16000,1000)
    assert count == 2 and sorted(p.translate_started)==['en','si']
    assert rx.out.get_nowait()['stream_id']==room.stream_id
    assert rx2.out.get_nowait()['language']=='en'
    assert si.out.get_nowait()['language']=='si'


@pytest.mark.asyncio
async def test_valid_21_member_room_accepted_by_authorizer(monkeypatch):
    monkeypatch.setenv('SUPABASE_URL','https://example.supabase.co')
    monkeypatch.setenv('SUPABASE_PUBLISHABLE_KEY','pub')
    monkeypatch.setenv('SUPABASE_SERVICE_ROLE_KEY','private')
    exp=(datetime.now(timezone.utc)+timedelta(hours=2)).isoformat()
    def handler(req):
        if req.url.path.endswith('/auth/v1/user'):
            return httpx.Response(200,json={'id':'receiver','is_anonymous':False})
        if req.url.path.endswith('/translation_rooms'):
            return httpx.Response(200,json=[{'owner_user_id':'host','status':'active',
                 'expires_at':exp,'source_language':'ta','room_mode':'broadcast',
                 'max_participants':21}])
        if req.url.path.endswith('/room_memberships'):
            return httpx.Response(200,json=[{'member_role':'receiver','approved':True,
                'target_language':'en'}])
        return httpx.Response(404)
    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
        principal=await RoomAuthorizer(client).authorize('token','WAVE1234','receiver')
        assert principal.capacity==21


@pytest.mark.asyncio
async def test_sql_reaper_and_atomic_join_are_present():
    from pathlib import Path
    sql=(Path(__file__).parents[2]/'supabase/migrations/'/
         '20261124010000_translation_room_integrity.sql').read_text()
    assert 'for update skip locked' in sql.lower()
    assert 'where room_id = p_room for update' in sql.lower()
    assert 'security invoker' in sql.lower()
    assert 'from public,anon,authenticated' in sql.lower()

@pytest.mark.asyncio
async def test_batched_authorization_uses_constant_rest_calls(monkeypatch):
    monkeypatch.setenv('SUPABASE_URL','https://example.supabase.co')
    monkeypatch.setenv('SUPABASE_PUBLISHABLE_KEY','pub')
    monkeypatch.setenv('SUPABASE_SERVICE_ROLE_KEY','private')
    room,host,rx,p,b=make_room()
    for i in range(9):
        room.subscribe(Listener(RoomPrincipal(f'u{i}','host','receiver','WAVE1234',
               'broadcast','ta','en',21),Link()))
    reqs=[]
    exp=(datetime.now(timezone.utc)+timedelta(hours=1)).isoformat()
    def handle(req):
        reqs.append(req.url.path)
        if req.url.path.endswith('/translation_rooms'):
            return httpx.Response(200,json=[{'owner_user_id':'host','status':'active',
               'expires_at':exp,'source_language':'ta','room_mode':'broadcast',
               'max_participants':21}])
        if req.url.path.endswith('/room_memberships'):
            return httpx.Response(200,json=[{'user_id':u,'member_role':l.principal.role,
                'target_language':l.principal.target,'approved':True}
                for u,l in room.members.items()])
        return httpx.Response(404)
    async with httpx.AsyncClient(transport=httpx.MockTransport(handle)) as client:
        auth=RoomAuthorizer(client)
        room.validate_group=lambda:auth.room_snapshot(room.room_id)
        n=await room.route_audio(host,b'\x01\x00'*16000,1000)
        assert n==1
        assert reqs.count('/rest/v1/translation_rooms')==2
        assert reqs.count('/rest/v1/room_memberships')==2
        assert len(reqs)==4, reqs  # 11 users, not 66+ per-user calls


@pytest.mark.asyncio
async def test_batched_host_revocation_while_provider_busy_refunds():
    room,host,rx,p,b=make_room();p.hold=True
    allowed=True
    async def snapshot():
        data={u:{'user_id':u,'member_role':m.principal.role,
               'owner_user_id':'host','source_language':'ta','room_mode':'broadcast',
               'max_participants':21,'target_language':m.principal.target}
              for u,m in room.members.items()}
        if not allowed:data.pop('host')
        return data
    room.validate_group=snapshot
    job=asyncio.create_task(room.route_audio(host,b'\x01\x00'*16000,1000))
    await p.started.wait();allowed=False;p.release.set()
    with pytest.raises(RoomAccessError):await job
    assert b.settlements[0][1] is False and rx.out.empty()


@pytest.mark.asyncio
async def test_batch_snapshot_upstream_failure_keeps_room_membership(monkeypatch):
    monkeypatch.setenv('SUPABASE_URL','https://example.supabase.co')
    monkeypatch.setenv('SUPABASE_PUBLISHABLE_KEY','pub')
    monkeypatch.setenv('SUPABASE_SERVICE_ROLE_KEY','private')
    room,host,rx,p,b=make_room()
    def failure(req):return httpx.Response(503)
    async with httpx.AsyncClient(transport=httpx.MockTransport(failure)) as client:
        auth=RoomAuthorizer(client)
        room.validate_group=lambda:auth.room_snapshot(room.room_id)
        with pytest.raises(RoomAccessUnavailable):
            await room.route_audio(host,b'\x01\x00'*16000,1000)
        assert room.members['rx'] is rx and not rx.connection.closed


@pytest.mark.asyncio
async def test_language_switch_invalidates_old_queued_audio():
    room,host,rx,p,b=make_room()
    rx.out.put_nowait({'type':'segment','language':'en','caption':'stale'})
    room.update_language(rx,'si')
    assert rx.out.empty() and rx.language_revision==1


@pytest.mark.asyncio
async def test_target_languages_run_concurrently_not_serially():
    room,host,rx,p,b=make_room()
    si=Listener(RoomPrincipal('si','host','receiver','WAVE1234','broadcast','ta','si',21),Link())
    room.subscribe(si)
    started=set();release=asyncio.Event()
    async def translate(text,source,target):
        started.add(target)
        if len(started)==2:release.set()
        await asyncio.wait_for(release.wait(),timeout=.5)
        return target
    p.translate=translate
    assert await room.route_audio(host,b'\x01\x00'*16000,1000)==2
    assert started=={'en','si'}
