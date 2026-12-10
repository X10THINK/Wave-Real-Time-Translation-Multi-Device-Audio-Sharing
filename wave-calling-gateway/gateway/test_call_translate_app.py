"""WAVE Calls translation isolated tests: no actual Gemini/Supabase connections."""
import asyncio
import base64
from collections import deque

import pytest
from fastapi.testclient import TestClient

from gateway import call_translate_app as calls


class FakeWs:
    def __init__(self):
        self.sent = []
        self.closed = False
    async def send_json(self, data):
        if not self.closed:
            self.sent.append(data)
    async def close(self):
        self.closed = True


class FakeBackend:
    def __init__(self, remaining=3):
        self.balance = remaining
        self.ticks = []
    async def available(self, caller_id):
        return self.balance

    async def charge(self, call_id, tick):
        if tick in self.ticks:
            return self.balance
        if self.balance == 0:
            raise calls.CallUnavailable("Caller has no WAVE Call minutes")
        self.ticks.append(tick)
        self.balance -= 1
        return self.balance


class FakeProvider:
    def __init__(self, target):
        self.target = target
        self.frames = []
        self.events_queue = asyncio.Queue()
        self.opened = False
        self.closed = False
    async def open(self):
        self.opened = True
        return self
    async def close(self):
        self.closed = True
        await self.events_queue.put(None)
    async def send_audio(self, pcm):
        self.frames.append(pcm)
        # A 50 ms provider burst is split into ordered 20/20/10 ms phone frames.
        await self.events_queue.put(("audio_delta", b"\x02\x01" * 1200))
    async def events(self):
        while not self.closed:
            e = await self.events_queue.get()
            if e is None:
                return
            yield e


@pytest.mark.asyncio
async def test_call_waits_for_second_user_before_charge_and_provider(monkeypatch):
    clients = []
    monkeypatch.setattr(calls, "validate_provider_credentials", lambda target: "mock")
    def factory(speaker, target, **_):
        p = FakeProvider(target); clients.append(p); return p
    monkeypatch.setattr(calls, "create_live_provider", factory)
    backend = FakeBackend(remaining=5)
    room = calls.TranslatedCallRoom("00000000-0000-4000-8000-000000000000", backend)
    caller = calls.CallPeer("caller", "caller", "ta", FakeWs())
    receiver = calls.CallPeer("receiver", "callee", "en", FakeWs())
    await room.join(caller)
    assert backend.balance == 5
    assert len(clients) == 0
    assert caller.ws.sent[-1]["type"] == "waiting"
    await room.join(receiver)
    assert backend.balance == 4
    assert len(clients) == 2
    assert clients[0].target == "en"
    assert clients[1].target == "ta"
    assert caller.ws.sent[-1]["type"] == "peer_ready"
    assert receiver.ws.sent[-1]["type"] == "peer_ready"
    assert "remaining_seconds" not in receiver.ws.sent[-1]  # caller-only private balance
    await room.stop()
    assert all(p.closed for p in clients)


@pytest.mark.asyncio
async def test_only_generated_audio_reaches_recipient(monkeypatch):
    clients = []
    monkeypatch.setattr(calls, "validate_provider_credentials", lambda target: "mock")
    def factory(speaker, target, **_):
        p = FakeProvider(target); clients.append(p); return p
    monkeypatch.setattr(calls, "create_live_provider", factory)
    room = calls.TranslatedCallRoom("00000000-0000-4000-8000-000000000001", FakeBackend(5))
    a = calls.CallPeer("a", "caller", "ta", FakeWs())
    b = calls.CallPeer("b", "callee", "en", FakeWs())
    await room.join(a)
    await room.join(b)
    original = b"\x11\x77" * 320
    await room.feed(a, {"type":"audio", "pcm16_base64":base64.b64encode(original).decode()})
    async def translated_frames():
        while True:
            packets = [v for v in b.ws.sent if v.get("type") == "translated_pcm"]
            if len(packets) >= 3:
                return packets
            await asyncio.sleep(.005)

    try:
        packets = await asyncio.wait_for(translated_frames(), timeout=1)
    except TimeoutError:
        await room.stop()
        raise
    assert clients[0].frames == [original]
    assert [len(base64.b64decode(x["pcm16_base64"])) for x in packets] == [960, 960, 480]
    translated = b"".join(base64.b64decode(x["pcm16_base64"]) for x in packets)
    assert translated == b"\x02\x01" * 1200
    assert original not in [base64.b64decode(x["pcm16_base64"]) for x in packets]
    assert not any(p.get("type") == "audio" for p in b.ws.sent)
    await room.stop()


@pytest.mark.asyncio
async def test_gemini_direction_sessions_open_in_parallel(monkeypatch):
    started = set()
    both_started = asyncio.Event()
    providers = []

    class ParallelProvider(FakeProvider):
        async def open(self):
            started.add(self.target)
            if len(started) == 2:
                both_started.set()
            await asyncio.wait_for(both_started.wait(), timeout=0.3)
            self.opened = True
            return self

    monkeypatch.setattr(calls, "validate_provider_credentials", lambda target: "mock")
    def factory(_speaker, target, **_kwargs):
        provider = ParallelProvider(target)
        providers.append(provider)
        return provider
    monkeypatch.setattr(calls, "create_live_provider", factory)

    backend = FakeBackend(remaining=5)
    room = calls.TranslatedCallRoom("00000000-0000-4000-8000-000000000010", backend)
    await room.join(calls.CallPeer("caller", "caller", "ta", FakeWs()))
    await room.join(calls.CallPeer("callee", "callee", "en", FakeWs()))
    assert started == {"en", "ta"}
    assert all(provider.opened for provider in providers)
    assert backend.balance == 4  # Debited only after both sessions opened.
    await room.stop()


@pytest.mark.asyncio
async def test_one_provider_failure_cancels_and_cleans_the_other(monkeypatch):
    sibling_started = asyncio.Event()
    providers = []

    class FailingProvider(FakeProvider):
        async def open(self):
            await sibling_started.wait()
            raise RuntimeError("provider unavailable")

    class WaitingProvider(FakeProvider):
        async def open(self):
            sibling_started.set()
            await asyncio.Event().wait()

    monkeypatch.setattr(calls, "validate_provider_credentials", lambda target: "mock")
    def factory(_speaker, target, **_kwargs):
        provider = FailingProvider(target) if target == "en" else WaitingProvider(target)
        providers.append(provider)
        return provider
    monkeypatch.setattr(calls, "create_live_provider", factory)

    backend = FakeBackend(remaining=50)
    room = calls.TranslatedCallRoom("00000000-0000-4000-8000-000000000011", backend)
    await room.join(calls.CallPeer("caller", "caller", "ta", FakeWs()))
    with pytest.raises(calls.CallUnavailable, match="provider could not start"):
        await room.join(calls.CallPeer("callee", "callee", "en", FakeWs()))
    assert all(provider.closed for provider in providers)
    assert backend.balance == 50


@pytest.mark.asyncio
async def test_20ms_microphone_frames_keep_order_on_one_persistent_session(monkeypatch):
    providers = []
    monkeypatch.setattr(calls, "validate_provider_credentials", lambda target: "mock")
    def factory(_speaker, target, **_kwargs):
        provider = FakeProvider(target)
        providers.append(provider)
        return provider
    monkeypatch.setattr(calls, "create_live_provider", factory)

    room = calls.TranslatedCallRoom(
        "00000000-0000-4000-8000-000000000013", FakeBackend(10)
    )
    caller = calls.CallPeer("caller", "caller", "ta", FakeWs())
    callee = calls.CallPeer("callee", "callee", "en", FakeWs())
    await room.join(caller)
    await room.join(callee)
    first = b"\x01\x00" * (calls.CALL_MIC_FRAME_BYTES // 2)
    second = b"\x02\x00" * (calls.CALL_MIC_FRAME_BYTES // 2)
    for sequence, pcm in enumerate((first, second)):
        await room.feed(caller, {
            "type": "audio",
            "sequence": sequence,
            "pcm16_base64": base64.b64encode(pcm).decode(),
        })
    caller_provider = next(p for p in providers if p.target == "en")
    assert caller_provider.frames == [first, second]
    assert caller_provider.opened is True
    assert caller.mic_frame_count == 2
    assert caller.mic_sequence_gaps == 0
    await room.stop()


@pytest.mark.asyncio
async def test_gateway_rejects_non_20ms_microphone_frames(monkeypatch):
    monkeypatch.setattr(calls, "validate_provider_credentials", lambda target: "mock")
    monkeypatch.setattr(calls, "create_live_provider", lambda _, target, **kw: FakeProvider(target))
    room = calls.TranslatedCallRoom("00000000-0000-4000-8000-000000000012", FakeBackend(5))
    caller = calls.CallPeer("caller", "caller", "ta", FakeWs())
    callee = calls.CallPeer("callee", "callee", "en", FakeWs())
    await room.join(caller)
    await room.join(callee)
    too_large = b"\x00\x00" * 321
    with pytest.raises(calls.CallUnavailable, match="20 ms"):
        await room.feed(caller, {"type": "audio", "pcm16_base64": base64.b64encode(too_large).decode()})
    await room.stop()


@pytest.mark.asyncio
async def test_no_credit_never_opens_provider(monkeypatch):
    called = []
    monkeypatch.setattr(calls,"create_live_provider",lambda *_:called.append(1))
    room = calls.TranslatedCallRoom("00000000-0000-4000-8000-000000000002",FakeBackend(0))
    await room.join(calls.CallPeer("a","caller","ta",FakeWs()))
    with pytest.raises(calls.CallUnavailable,match="minutes"):
        await room.join(calls.CallPeer("b","callee","en",FakeWs()))
    assert not called
    await room.stop()


@pytest.mark.asyncio
async def test_invalid_base64_is_rejected(monkeypatch):
    monkeypatch.setattr(calls,"validate_provider_credentials",lambda x:"mock")
    monkeypatch.setattr(calls,"create_live_provider",lambda _,target,**kw:FakeProvider(target))
    room = calls.TranslatedCallRoom("00000000-0000-4000-8000-000000000003",FakeBackend(6))
    a = calls.CallPeer("a","caller","en",FakeWs())
    b = calls.CallPeer("b","callee","ta",FakeWs())
    await room.join(a);await room.join(b)
    with pytest.raises(calls.CallUnavailable,match="microphone"):
        await room.feed(a,{"type":"audio","pcm16_base64":"$$$$"})
    await room.stop()



@pytest.mark.asyncio
async def test_provider_unavailable_does_not_debit_call_minutes(monkeypatch):
    monkeypatch.setattr(calls, "validate_provider_credentials", lambda target: "mock")
    class FailingProvider(FakeProvider):
        async def open(self):
            raise RuntimeError("provider unavailable")
    monkeypatch.setattr(calls, "create_live_provider", lambda _, target, **kw: FailingProvider(target))
    backend = FakeBackend(remaining=300)
    room = calls.TranslatedCallRoom("00000000-0000-4000-8000-000000000004",backend)
    await room.join(calls.CallPeer("a","caller","ta",FakeWs()))
    with pytest.raises(calls.CallUnavailable, match="provider could not start"):
        await room.join(calls.CallPeer("b","callee","en",FakeWs()))
    assert backend.balance == 300
    await room.stop()


def test_missing_gemini_key_ends_both_sockets_with_the_same_reason(monkeypatch):
    class Backend(FakeBackend):
        async def validate(self, call_id, token):
            return {"uid": token, "role": token, "language": "en"}

        async def close(self):
            pass

    backend = Backend(remaining=900)
    monkeypatch.setattr(calls, "CallBackend", lambda: backend)
    monkeypatch.delenv("GEMINI_API_KEY", raising=False)
    monkeypatch.delenv("GOOGLE_CLOUD_PROJECT", raising=False)
    path = "/v1/call-translate/00000000-0000-4000-8000-000000000005"
    with TestClient(calls.app) as client:
        with client.websocket_connect(path) as caller:
            caller.send_json({"type": "join", "access_token": "caller"})
            assert caller.receive_json()["type"] == "waiting"
            with client.websocket_connect(path) as callee:
                callee.send_json({"type": "join", "access_token": "callee"})
                expected = {
                    "type": "ended",
                    "message": "Calling server needs Gemini configuration",
                }
                assert caller.receive_json() == expected
                assert callee.receive_json() == expected
    assert backend.balance == 900

@pytest.mark.asyncio
async def test_caption_turn_boundary_is_forwarded_to_the_other_caller(monkeypatch):
    providers = []
    monkeypatch.setattr(calls, "validate_provider_credentials", lambda target: "mock")
    def factory(_speaker, target, **_kwargs):
        provider = FakeProvider(target)
        providers.append(provider)
        return provider
    monkeypatch.setattr(calls, "create_live_provider", factory)
    room = calls.TranslatedCallRoom("00000000-0000-4000-8000-000000000031", FakeBackend(5))
    caller = calls.CallPeer("caller", "caller", "ta", FakeWs())
    callee = calls.CallPeer("callee", "callee", "en", FakeWs())
    await room.join(caller)
    await room.join(callee)
    try:
        providers[0].events_queue.put_nowait(("caption_delta", "Hello"))
        providers[0].events_queue.put_nowait(("caption_end", None))
        async def has_turn_end():
            while not any(item.get("type") == "caption_end" for item in callee.ws.sent):
                await asyncio.sleep(.005)
        await asyncio.wait_for(has_turn_end(), timeout=1)
        caption = next(item for item in callee.ws.sent if item.get("type") == "caption")
        assert caption["delta"] == "Hello"
        assert caption["language"] == "en"
        assert any(item.get("type") == "caption_end" for item in callee.ws.sent)
    finally:
        await room.stop()
