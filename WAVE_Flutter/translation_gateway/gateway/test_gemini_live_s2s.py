"""Offline Gemini adapter and provider-routing tests; no cloud calls."""
from types import SimpleNamespace

import pytest

from gateway.gemini_live_s2s import GeminiLiveS2S, MODEL
from gateway.streaming_provider import StreamingProviderError
from gateway.provider_factory import create_live_provider


class FakeSession:
    def __init__(self):
        self.sent = []
        content = SimpleNamespace(
            output_transcription=SimpleNamespace(text="வணக்கம்"),
            model_turn=SimpleNamespace(parts=[SimpleNamespace(
                inline_data=SimpleNamespace(data=b"\x01\x00" * 2400))]),
        )
        self.responses = [SimpleNamespace(server_content=content)]

    async def send_realtime_input(self, **kwargs):
        self.sent.append(kwargs)

    async def receive(self):
        for response in self.responses:
            yield response


class FakeContext:
    def __init__(self, session):
        self.session = session
        self.closed = False

    async def __aenter__(self):
        return self.session

    async def __aexit__(self, *_):
        self.closed = True


class FakeLive:
    def __init__(self, context):
        self.context = context
        self.calls = []

    def connect(self, **kwargs):
        self.calls.append(kwargs)
        return self.context


def fake_client():
    session = FakeSession()
    context = FakeContext(session)
    live = FakeLive(context)
    client = SimpleNamespace(aio=SimpleNamespace(live=live))
    return client, session, context, live


@pytest.mark.asyncio
@pytest.mark.parametrize("target", ["en", "ta", "si"])
async def test_gemini_streams_pcm_and_returns_voice_and_caption(target):
    client, session, context, live = fake_client()
    provider = GeminiLiveS2S(
        target=target, api_key="test-key",
        client_factory=lambda **_: client)
    await provider.open()
    assert live.calls[0]["model"] == MODEL
    assert live.calls[0]["config"]["target_language_code"] == target
    await provider.send_audio(b"\x00\x00" * 1600)
    assert session.sent[0]["audio"]["mime_type"] == "audio/pcm;rate=16000"
    events = [event async for event in provider.events()]
    assert events[0] == ("caption_delta", "வணக்கம்")
    assert events[1] == ("audio_delta", b"\x01\x00" * 2400)
    await provider.end_input()
    assert session.sent[-1] == {"audio_stream_end": True}
    await provider.close()
    assert context.closed


def test_gemini_rejects_unknown_language():
    with pytest.raises(StreamingProviderError):
        GeminiLiveS2S(target="xx", api_key="test-key")


@pytest.mark.asyncio
async def test_continuous_call_restarts_receive_after_each_turn():
    client, session, _, _ = fake_client()
    turns = iter([session.responses, session.responses, []])

    async def receive():
        for response in next(turns):
            yield response

    session.receive = receive
    provider = GeminiLiveS2S(target="ta", api_key="test-key",
                             client_factory=lambda **_: client, continuous=True)
    await provider.open()
    events = [event async for event in provider.events()]
    await provider.close()
    assert [kind for kind, _ in events] == [
        "caption_delta", "audio_delta", "caption_delta", "audio_delta",
    ]


def test_router_uses_gemini_for_all_supported_languages(monkeypatch):
    speaker = SimpleNamespace(principal=SimpleNamespace(user_id="member"))
    monkeypatch.setenv("WAVE_TRANSLATION_PROVIDER", "gemini")
    monkeypatch.setenv("GEMINI_API_KEY", "test-key")
    assert isinstance(create_live_provider(speaker, "en"), GeminiLiveS2S)
    assert isinstance(create_live_provider(speaker, "ta"), GeminiLiveS2S)
    assert isinstance(create_live_provider(speaker, "si"), GeminiLiveS2S)


@pytest.mark.asyncio
async def test_gemini_emits_caption_end_at_turn_boundary():
    client, session, _, _ = fake_client()
    content = SimpleNamespace(
        output_transcription=SimpleNamespace(text="வணக்கம்"),
        model_turn=SimpleNamespace(parts=[]),
        turn_complete=True,
    )
    session.responses = [SimpleNamespace(server_content=content)]
    provider = GeminiLiveS2S(
        target="en", api_key="test-key", client_factory=lambda **_: client)
    await provider.open()
    events = [event async for event in provider.events()]
    await provider.close()
    assert events == [("caption_delta", "வணக்கம்"), ("caption_end", None)]
