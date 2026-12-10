"""Pure offline tests: no paid API calls, credentials or device claims."""
import asyncio
import pytest
from gateway.group_media import GroupMediaRoom, Listener, RoomPrincipal, RoomAccessError


class FakeConnection:
    def __init__(self): self.closed = False
    async def close(self, **_): self.closed = True


@pytest.mark.asyncio
async def test_new_supabase_secret_key_is_never_sent_as_bearer(monkeypatch):
    from gateway.group_media import RoomAuthorizer
    monkeypatch.setenv("SUPABASE_SERVICE_ROLE_KEY", "sb_secret_private")
    auth = RoomAuthorizer()
    try:
        assert auth._admin_headers() == {"apikey": "sb_secret_private"}
    finally:
        await auth.close()


class FakeLedger:
    def __init__(self, credit=True):
        self.credit = credit
        self.reservations = []
        self.settlements = []
    async def reserve(self, host, key, ms):
        self.reservations.append((host, key, ms))
        return self.credit
    async def settle(self, key, success):
        self.settlements.append((key, success))


class FakeProcessor:
    def __init__(self): self.speech = [];self.translations=[];self.voices=[];self.fail=False
    async def recognize(self, pcm):
        self.speech.append(len(pcm));return 'Hello source'
    async def translate(self, text, source, target):
        self.translations.append((source,target))
        if self.fail:raise RuntimeError('API offline')
        return 'translated '+target
    async def speak(self, text, language):
        self.voices.append(language)
        return 'audio/mpeg', ('voice:'+language).encode()
    async def close(self):pass


def make_listener(uid, role='receiver', language='en', mode='broadcast', capacity=20):
    return Listener(RoomPrincipal(uid,'host',role,'WAVE1234',mode,'ta',language,capacity),FakeConnection())


def setup(mode='broadcast', credit=True):
    processor=FakeProcessor(); ledger=FakeLedger(credit)
    room=GroupMediaRoom('WAVE1234','host',mode,'ta',20,processor,ledger)
    host=make_listener('host','host','ta',mode)
    room.subscribe(host)
    return room,host,processor,ledger


@pytest.mark.asyncio
async def test_group_4_tamil_3_english_3_sinhala_produces_only_two_targets():
    room,host,ai,ledger=setup()
    listeners=[]
    for lang, count in [('ta',4),('en',3),('si',3)]:
        for i in range(count):
            member=make_listener(lang+str(i),language=lang)
            listeners.append(member);room.subscribe(member)
    n=await room.route_audio(host,b'\x01\x00'*16000,1000)
    assert n==2
    assert ai.speech==[32000]
    assert sorted(ai.translations)==[('ta','en'),('ta','si')]
    assert sorted(ai.voices)==['en','si']
    assert len(ledger.reservations)==len(ledger.settlements)==1
    for member in listeners:
        message=member.out.get_nowait()
        assert message['language']==member.principal.target
        assert bool(message['source_passthrough'])==(member.principal.target=='ta')
        assert member.out.empty()


@pytest.mark.asyncio
async def test_receiver_mic_blocked_in_broadcast_and_conversation_is_bidirectional():
    room,host,_,_=setup()
    receiver=make_listener('b');room.subscribe(receiver)
    with pytest.raises(RoomAccessError):
        await room.route_audio(receiver,b'x'*32000,1000)
    room2,host2,ai,_=setup(mode='conversation')
    listener=make_listener('c',mode='conversation')
    room2.subscribe(listener)
    assert await room2.route_audio(listener,b'\x00'*32000,1000)==1
    assert ai.translations==[('en','ta')]
    assert host2.out.get_nowait()['language']=='ta'


@pytest.mark.asyncio
async def test_language_switch_does_not_play_old_language_or_duplicate_pipeline():
    room,host,ai,_=setup()
    b=make_listener('b');room.subscribe(b)
    await room.route_audio(host,b'\x01\x00'*16000,1000)
    old=b.out.get_nowait();assert old['language']=='en'
    room.update_language(b,'si')
    await room.route_audio(host,b'\x01\x00'*16000,1000)
    assert b.out.get_nowait()['language']=='si'
    assert ai.translations==[('ta','en'),('ta','si')]


@pytest.mark.asyncio
async def test_credit_exhausted_pauses_without_closing_room():
    room,host,ai,ledger=setup(credit=False)
    b=make_listener('b');room.subscribe(b)
    assert await room.route_audio(host,b'\x01\x00'*16000,1000)==0
    assert room.paused_credit and room.owner_active and len(room.members)==2
    assert ai.speech==[]
    assert host.out.get_nowait()['type']=='credit_paused'
    assert b.out.get_nowait()['type']=='credit_paused'


@pytest.mark.asyncio
async def test_provider_error_refunds_and_no_partial_audio_is_delivered():
    room,host,ai,ledger=setup()
    ai.fail=True
    b=make_listener('b');room.subscribe(b)
    with pytest.raises(RuntimeError):
        await room.route_audio(host,b'\x01\x00'*16000,1000)
    assert ledger.settlements[0][1] is False
    assert b.out.empty()


@pytest.mark.asyncio
async def test_invalid_membership_and_room_capacity_fail_closed():
    room,host,_,_=setup()
    fake=make_listener('unknown')
    with pytest.raises(RoomAccessError):
        await room.route_audio(fake,b'\x01\x00'*16000,1000)
    for i in range(19):room.subscribe(make_listener(f'n{i}'))
    with pytest.raises(RoomAccessError):room.subscribe(make_listener('over'))


@pytest.mark.asyncio
async def test_slow_receiver_ejected_without_blocking_healthy_receivers():
    room,host,_,_=setup()
    slow=make_listener('slow');good=make_listener('good')
    room.subscribe(slow);room.subscribe(good)
    for i in range(8):slow.out.put_nowait({'type':'old','i':i})
    await room.route_audio(host,b'\x01\x00'*16000,1000)
    assert slow.connection.closed
    assert 'slow' not in room.members
    assert good.out.get_nowait()['type']=='segment'


@pytest.mark.asyncio
async def test_removal_during_processing_discards_audio_before_delivery():
    room, host, ai, ledger = setup()
    receiver = make_listener('receiver')
    room.subscribe(receiver)
    checks = 0
    async def verify(member):
        nonlocal checks
        if member is receiver:
            checks += 1
            if checks >= 2:raise RoomAccessError('Access revoked')
        return member.principal
    room.validate_member=verify
    await room.route_audio(host, b'\x01\x00'*16000, 1000)
    assert receiver.out.empty()
    assert receiver.connection.closed


@pytest.mark.asyncio
async def test_expired_or_not_approved_membership_is_rejected(monkeypatch):
    import httpx
    from gateway.group_media import RoomAuthorizer
    monkeypatch.setenv('SUPABASE_URL','https://sb.example')
    monkeypatch.setenv('SUPABASE_PUBLISHABLE_KEY','sb_publishable_test')
    monkeypatch.setenv('SUPABASE_SERVICE_ROLE_KEY','service_test')
    approved=False
    def handler(request):
        nonlocal approved
        if request.url.path.endswith('/auth/v1/user'):
            return httpx.Response(200,json={'id':'user123','is_anonymous':False})
        if request.url.path.endswith('/translation_rooms'):
            return httpx.Response(200,json=[{'room_id':'WAVE1234','owner_user_id':'host',
              'room_mode':'broadcast','source_language':'ta','max_participants':11,
              'status':'active','expires_at':'2999-01-01T00:00:00Z'}])
        if request.url.path.endswith('/room_memberships'):
            return httpx.Response(200,json=[{'member_role':'receiver',
              'target_language':'en','approved':approved}])
        return httpx.Response(404)
    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
        auth=RoomAuthorizer(client)
        with pytest.raises(RoomAccessError):
            await auth.authorize('session-token','WAVE1234','receiver')
        approved=True
        p=await auth.authorize('session-token','WAVE1234','receiver')
        assert p.user_id=='user123' and p.mode=='broadcast' and p.target=='en'
