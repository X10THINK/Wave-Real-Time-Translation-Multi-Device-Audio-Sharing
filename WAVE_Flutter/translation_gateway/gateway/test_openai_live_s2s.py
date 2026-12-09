"""Offline OpenAI wire protocol and WAVE room streaming tests (NO API calls)."""
import asyncio
import base64
import json
import pytest

from gateway.openai_live_s2s import OpenAILiveS2S, StreamingProviderError
from gateway.room_live_s2s import LiveCoordinator, TranslationCreditsUnavailable
from gateway.group_media import GroupMediaRoom, Listener, RoomPrincipal


class MockOpenAISocket:
    def __init__(self, *events):
        self.recv_queue = asyncio.Queue()
        for e in events:
            self.recv_queue.put_nowait(e)
        self.sent = []
        self.closed = False

    async def send(self, raw):
        self.sent.append(json.loads(raw))

    async def recv(self):
        return json.dumps(await self.recv_queue.get())

    async def close(self):
        self.closed = True


@pytest.mark.asyncio
async def test_openai_dedicated_translation_socket_continuously_appends_pcm_while_mic_on():
    ws = MockOpenAISocket({'type':'session.created'},{'type':'session.updated'})
    async def connector(uri, **kwargs):
        assert uri.endswith('/v1/realtime/translations?model=gpt-realtime-translate')
        assert kwargs['additional_headers']['Authorization'] == 'Bearer mock-key'
        return ws
    provider = await OpenAILiveS2S('mock-key',target='en',user_id='member',connector=connector).open()
    assert ws.sent[0] == {'type':'session.update','session':{'audio':{'output':{'language':'en'}}}}
    # MIC remains ON: no silence, no stop or commit; 3 consecutive source frames.
    for i in range(3):
        await provider.send_audio((i+1).to_bytes(2,'little')*1600)
    sent = [p for p in ws.sent if p['type']=='session.input_audio_buffer.append']
    assert len(sent) == 3
    assert all(len(base64.b64decode(e['audio'])) > 0 for e in sent)
    assert not any(e['type'] in ('session.close','response.create') for e in ws.sent)
    await provider.close()


@pytest.mark.asyncio
async def test_openai_audio_and_caption_deltas_are_consumed_before_mic_off():
    ws = MockOpenAISocket({'type':'session.updated'})
    async def connector(*_,**__):return ws
    provider = await OpenAILiveS2S('mock',target='en',connector=connector).open()
    ws.recv_queue.put_nowait({'type':'session.output_transcript.delta','delta':'Hello '})
    ws.recv_queue.put_nowait({'type':'session.output_audio.delta','delta':base64.b64encode(b'\x01\x00'*4800).decode()})
    ws.recv_queue.put_nowait({'type':'session.closed'})
    events = [e async for e in provider.events()]
    assert events == [('caption_delta','Hello '),('audio_delta',b'\x01\x00'*4800)]
    await provider.close()


@pytest.mark.asyncio
async def test_live_translation_supports_english_output_not_undocumented_tamil_output():
    with pytest.raises(StreamingProviderError):
        OpenAILiveS2S('mock',target='ta')
    with pytest.raises(StreamingProviderError):
        OpenAILiveS2S('mock',target='si')


class FakeLedger:
    def __init__(self, credit=True):
        self.credit=credit;self.reservations=[];self.settlements=[]
    async def reserve(self,host,key,ms):
        self.reservations.append((host,key,ms))
        return self.credit
    async def _rpc(self,name,payload):
        self.settlements.append((name,payload))
        return {'settled':True}


class FakeProvider:
    def __init__(self):
        self.opened=False;self.input=[];self.events_queue=asyncio.Queue();self.closed=False
    async def open(self): self.opened=True;return self
    async def send_audio(self,data):
        self.input.append(data)
        if len(self.input) == 1:
            self.events_queue.put_nowait(('caption_delta','Hello while talking'))
            self.events_queue.put_nowait(('audio_delta',b'\x02\x00'*4800))
    async def events(self):
        while True:
            item = await self.events_queue.get()
            if item is None: break
            yield item
    async def end_input(self): self.events_queue.put_nowait(None)
    async def close(self,flush=False): self.closed=True;self.events_queue.put_nowait(None)


class FakeSocket:
    async def close(self,**_):pass


def sample_room(credit=True,mode='broadcast'):
    ledger=FakeLedger(credit)
    class NoCalls:
        async def close(self): pass
    room=GroupMediaRoom('WAVE1234','host',mode,'ta',20,NoCalls(),ledger)
    host=Listener(RoomPrincipal('host','host','host','WAVE1234',mode,'ta','ta',20),FakeSocket())
    room.subscribe(host)
    return room,host,ledger


def add_listener(room,uid,language='en'):
    member=Listener(RoomPrincipal(uid,'host','receiver','WAVE1234',room.mode,'ta',language,20),FakeSocket())
    room.subscribe(member)
    return member


@pytest.mark.asyncio
async def test_one_openai_stream_fans_out_live_voice_and_text_to_two_receivers():
    room,host,ledger=sample_room()
    a=add_listener(room,'a');b=add_listener(room,'b')
    created=[]
    def factory(*_):
        p=FakeProvider();created.append(p);return p
    coordinator=LiveCoordinator(room,provider_factory=factory)
    await coordinator.send_source(host,b'\x11\x00'*1600) # 100ms while MIC is still ON
    await asyncio.sleep(0.02)
    assert len(created)==1
    assert len(created[0].input)==1
    assert len(ledger.reservations)==1
    # A 200 ms provider PCM delta is emitted as five ordered 40 ms frames.
    received_a=[a.out.get_nowait() for _ in range(6)]
    received_b=[b.out.get_nowait() for _ in range(6)]
    assert received_a==received_b
    assert [p['type'] for p in received_a]==['caption_delta']+['audio_delta']*5
    audio_frames=[base64.b64decode(p['pcm16_base64']) for p in received_a[1:]]
    assert all(p['sample_rate_hz']==24000 for p in received_a[1:])
    assert all(len(frame)==1920 for frame in audio_frames)
    assert b''.join(audio_frames)==b'\x02\x00'*4800
    await coordinator.stop_speaker(host,drain=True)
    await asyncio.sleep(0.02)
    assert ledger.settlements[0][1]['p_processed_ms']==100
    await coordinator.close()


@pytest.mark.asyncio
async def test_new_english_receiver_reuses_running_provider_session():
    room,host,ledger=sample_room();a=add_listener(room,'a')
    created=[]
    def factory(*_):
        p=FakeProvider();created.append(p);return p
    coordinator=LiveCoordinator(room,provider_factory=factory)
    await coordinator.send_source(host,b'\x11\x00'*1600)
    b=add_listener(room,'b')
    await coordinator.send_source(host,b'\x11\x00'*1600)
    assert len(created)==1 and len(created[0].input)==2
    await coordinator.close()


@pytest.mark.asyncio
async def test_credit_zero_never_forwards_audio_to_provider():
    room,host,_=sample_room(credit=False);add_listener(room,'a')
    created=[]
    def factory(*_):
        p=FakeProvider();created.append(p);return p
    coordinator=LiveCoordinator(room,provider_factory=factory)
    with pytest.raises(TranslationCreditsUnavailable):
        await coordinator.send_source(host,b'\x11\x00'*1600)
    assert created[0].input == []
    await coordinator.close()


@pytest.mark.asyncio
async def test_revoked_receiver_does_not_receive_fresh_voice():
    room,host,ledger=sample_room();receiver=add_listener(room,'a')
    async def snapshot():
        return {'host':{'user_id':'host','member_role':'host','target_language':'ta',
            'owner_user_id':'host','room_mode':'broadcast','source_language':'ta','max_participants':20}}
    room.validate_group=snapshot
    created=[]
    def factory(*_):
        p=FakeProvider();created.append(p);return p
    coordinator=LiveCoordinator(room,provider_factory=factory)
    await coordinator.send_source(host,b'\x11\x00'*1600)
    assert receiver.out.empty()
    assert 'a' not in room.members
    await coordinator.close()


@pytest.mark.asyncio
async def test_provider_factory_failure_does_not_launch_fake_english_voice():
    room,host,_=sample_room();member=add_listener(room,'si','si')
    factory_calls=[]
    def factory(*_):
        factory_calls.append(1)
        raise StreamingProviderError('not configured')
    coordinator=LiveCoordinator(room,provider_factory=factory)
    await coordinator.send_source(host,b'\x11\x00'*1600)
    assert factory_calls == [1]
    assert member.out.get_nowait()['reason']=='target_language_not_supported'
    await coordinator.close()

@pytest.mark.asyncio
async def test_concurrent_first_english_group_creation_is_singleflight():
    room,host,_=sample_room();add_listener(room,'a');add_listener(room,'b')
    created=[]
    def factory(*_):
        p=FakeProvider();created.append(p);return p
    coordinator=LiveCoordinator(room,provider_factory=factory)
    await asyncio.gather(*(coordinator.send_source(host,b'\x11\x00'*1600) for _ in range(4)))
    assert len(created)==1
    assert len(created[0].input)==4
    await coordinator.close()


@pytest.mark.asyncio
async def test_partial_credit_refunded_on_mic_stop_not_billed_full_second():
    room,host,ledger=sample_room();add_listener(room,'a')
    coordinator=LiveCoordinator(room,provider_factory=lambda *_:FakeProvider())
    await coordinator.send_source(host,b'\x00\x00'*3200)  # 200ms
    await coordinator.stop_speaker(host,drain=True)
    await asyncio.sleep(0.03)
    assert len(ledger.reservations)==1
    assert ledger.reservations[0][2]==1000
    assert ledger.settlements[0][1]['p_processed_ms']==200
    await coordinator.close()


@pytest.mark.asyncio
async def test_host_never_gets_own_translated_speech_packet():
    room,host,_=sample_room();receiver=add_listener(room,'r')
    coordinator=LiveCoordinator(room,provider_factory=lambda *_:FakeProvider())
    await coordinator.send_source(host,b'\x11\x00'*1600)
    await asyncio.sleep(0.02)
    # No translated-audio copy is sent back to the Host: the previous
    # local_fanout_audio packet had no Receiver consumer and only filled its WS queue.
    assert host.out.empty()
    assert not receiver.out.empty()
    await coordinator.close()


@pytest.mark.asyncio
async def test_provider_receives_silence_while_mic_still_on():
    room,host,_=sample_room();add_listener(room,'r')
    created=[]
    def factory(*_):
        p=FakeProvider();created.append(p);return p
    coordinator=LiveCoordinator(room,provider_factory=factory)
    await coordinator.send_source(host,b'\x00\x00'*1600)
    await coordinator.send_source(host,b'\x00\x00'*1600)
    assert created[0].input==[b'\x00\x00'*1600,b'\x00\x00'*1600]
    await coordinator.close()


@pytest.mark.asyncio
async def test_conversation_uses_independent_provider_pipe_per_speaking_direction():
    room,host,_=sample_room(mode='conversation')
    receiver=add_listener(room,'receiver','en')
    created=[]
    def factory(speaker,target):
        provider=FakeProvider();created.append((speaker.principal.user_id,target,provider))
        return provider
    coordinator=LiveCoordinator(room,provider_factory=factory)
    await coordinator.send_source(host,b'\x11\x00'*1600)
    await coordinator.send_source(receiver,b'\x22\x00'*1600)
    assert [(speaker,target) for speaker,target,_ in created] == [
        ('host','en'),('receiver','ta')]
    assert all(len(provider.input)==1 for _,_,provider in created)
    await coordinator.close()


@pytest.mark.asyncio
async def test_same_epoch_replay_uses_ring_buffer_without_provider_or_credit_call():
    room,host,ledger=sample_room();receiver=add_listener(room,'receiver','en')
    created=[]
    def factory(*_):
        provider=FakeProvider();created.append(provider);return provider
    coordinator=LiveCoordinator(room,provider_factory=factory)
    await coordinator.send_source(host,b'\x11\x00'*1600)
    await asyncio.sleep(0.02)
    original=[]
    while not receiver.out.empty():original.append(receiver.out.get_nowait())
    pipe=next(iter(coordinator.pipes.values()))
    provider_calls=len(created[0].input)
    reservations=len(ledger.reservations)
    await coordinator.replay(receiver,pipe.stream_epoch,0)
    replayed=[]
    while not receiver.out.empty():replayed.append(receiver.out.get_nowait())
    media=[packet for packet in replayed if packet.get('replay') is True]
    assert media and [p['sequence'] for p in media] == [p['sequence'] for p in original]
    assert len(created[0].input)==provider_calls
    assert len(ledger.reservations)==reservations
    assert replayed[-1]['type']=='replay_complete'
    await coordinator.close()


@pytest.mark.asyncio
async def test_replay_rejects_wrong_or_expired_epoch():
    room,host,_=sample_room();receiver=add_listener(room,'receiver','en')
    coordinator=LiveCoordinator(room,provider_factory=lambda *_:FakeProvider())
    await coordinator.send_source(host,b'\x11\x00'*1600)
    await coordinator.replay(receiver,'wrong-epoch',0)
    packets=[]
    while not receiver.out.empty():packets.append(receiver.out.get_nowait())
    assert packets[-1] == {'type':'replay_unavailable','reason':'epoch_expired'}
    await coordinator.close()


@pytest.mark.asyncio
async def test_admin_metrics_measure_pipeline_latency_fanout_and_processed_time():
    room,host,_=sample_room();add_listener(room,'a');add_listener(room,'b')
    coordinator=LiveCoordinator(room,provider_factory=lambda *_:FakeProvider())
    await coordinator.send_source(host,b'\x11\x00'*1600)
    await asyncio.sleep(0.02)
    metrics=coordinator.metrics.snapshot()
    assert metrics['provider_sessions_started']==1
    assert metrics['source_audio_ms']==100
    assert metrics['fanout_packets']==12
    assert metrics['first_caption_p50_ms'] is not None
    assert metrics['first_audio_p50_ms'] is not None
    await coordinator.close()


class FailingProvider(FakeProvider):
    async def events(self):
        raise RuntimeError('provider outage')
        yield


@pytest.mark.asyncio
async def test_provider_failure_keeps_room_and_next_attempt_gets_fresh_epoch():
    room,host,_=sample_room();receiver=add_listener(room,'receiver')
    created=[]
    def factory(*_):
        provider=FailingProvider() if not created else FakeProvider()
        created.append(provider);return provider
    coordinator=LiveCoordinator(room,provider_factory=factory)
    await coordinator.send_source(host,b'\x11\x00'*1600)
    first_epoch=next(iter(coordinator.pipes.values())).stream_epoch
    await asyncio.sleep(0.02)
    assert room.owner_active and 'receiver' in room.members
    assert coordinator.metrics.provider_failures >= 1
    key=('host','en')
    coordinator.retry_after[key]=0
    await coordinator.send_source(host,b'\x22\x00'*1600)
    second_epoch=next(iter(coordinator.pipes.values())).stream_epoch
    assert second_epoch != first_epoch
    assert coordinator.metrics.provider_sessions_started==2
    await coordinator.close()


@pytest.mark.asyncio
async def test_close_purges_recovery_audio_and_retry_state():
    room,host,_=sample_room();add_listener(room,'receiver','en')
    coordinator=LiveCoordinator(room,provider_factory=lambda *_:FakeProvider())
    await coordinator.send_source(host,b'\x11\x00'*1600)
    await asyncio.sleep(0.02)
    pipe=next(iter(coordinator.pipes.values()))
    assert pipe.recent
    coordinator.failures[pipe.key]=2
    coordinator.retry_after[pipe.key]=999999
    await coordinator.close()
    assert not pipe.recent
    assert coordinator.pipes == {}
    assert coordinator.active_epochs == {}
    assert coordinator.failures == {}
    assert coordinator.retry_after == {}
