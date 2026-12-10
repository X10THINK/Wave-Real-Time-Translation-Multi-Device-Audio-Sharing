"""OpenAI dedicated *translation* WebSocket adapter, not a voice assistant.

The legacy SpeechChunker / STT -> TTS endpoints are deliberately absent.
OpenAI supports English output but does NOT document Tamil among verified input
languages as of 2026-11-25. This path must be field-tested with Tamil speakers.
The provider key stays on the server. No speech audio is persisted.
"""
from __future__ import annotations

import base64
import binascii
import hashlib
import json
import os
from typing import Any, Callable

from websockets.asyncio.client import connect
from .audio import Pcm16To24
from .streaming_provider import StreamingProviderError

TRANSLATION_URL = 'wss://api.openai.com/v1/realtime/translations?model=gpt-realtime-translate'
# WAVE V1 proof permits only supported English target output; source ta is an
# unverified EXPERIMENT, not a guaranteed language pair.
TARGETS = frozenset({'en'})
MAX_DELTA = 192_000


class OpenAILiveS2S:
    """One persistent provider stream per active (room, speaker, target, epoch)."""

    provider_id = "openai-gpt-realtime-translate"

    def __init__(self, api_key: str, *, target: str = 'en', user_id: str = '', connector: Callable = connect):
        if target not in TARGETS:
            raise StreamingProviderError('This OpenAI streaming proof supports English output only')
        if not api_key:
            raise StreamingProviderError('OpenAI gateway key is not configured')
        self.key, self.target, self._connector = api_key, target, connector
        self.safety_identifier = hashlib.sha256(user_id.encode()).hexdigest() if user_id else ''
        self.socket = None
        self.resampler = Pcm16To24()
        self.closed = False

    async def open(self):
        headers = {'Authorization': f'Bearer {self.key}'}
        if self.safety_identifier:
            headers['OpenAI-Safety-Identifier'] = self.safety_identifier
        socket = await self._connector(
            TRANSLATION_URL, additional_headers=headers,
            open_timeout=12, close_timeout=6, max_size=2_000_000,
            ping_interval=20, ping_timeout=20,
        )
        self.socket = socket
        await socket.send(json.dumps({
            'type': 'session.update',
            'session': {'audio': {'output': {'language': self.target}}},
        }))
        # Don't charge or send microphone audio until the provider accepts the
        # translation configuration; session.created is not sufficient.
        import asyncio
        async def handshake():
            while True:
                data = json.loads(await socket.recv())
                if data.get('type') == 'error':
                    raise StreamingProviderError('OpenAI rejected translation session')
                if data.get('type') == 'session.updated':
                    return
                if data.get('type') != 'session.created':
                    raise StreamingProviderError('Unexpected OpenAI handshake event')
        try:
            await asyncio.wait_for(handshake(), timeout=15)
        except BaseException:
            await self.close(flush=False)
            raise
        return self

    async def send_audio(self, pcm_16k: bytes):
        """Append continuous microphone PCM INCLUDING silence, never VAD flush."""
        if self.closed or self.socket is None or not pcm_16k or len(pcm_16k) % 2 or len(pcm_16k) > 64000:
            raise StreamingProviderError('Invalid live microphone frame')
        pcm_24k = self.resampler.process(pcm_16k)
        if pcm_24k:
            await self.socket.send(json.dumps({
                'type': 'session.input_audio_buffer.append',
                'audio': base64.b64encode(pcm_24k).decode('ascii'),
            }))

    async def events(self):
        if self.socket is None:
            raise StreamingProviderError('OpenAI stream not connected')
        while not self.closed:
            raw = await self.socket.recv()
            if not isinstance(raw, str) or len(raw) > 2_000_000:
                raise StreamingProviderError('OpenAI event oversized')
            event = json.loads(raw)
            if not isinstance(event, dict):
                raise StreamingProviderError('Invalid OpenAI event')
            kind = event.get('type')
            if kind == 'session.output_transcript.delta':
                delta = event.get('delta')
                if isinstance(delta, str) and 0 < len(delta) <= 2000:
                    yield ('caption_delta', delta)
            elif kind == 'session.output_audio.delta':
                encoded = event.get('delta')
                if not isinstance(encoded, str) or len(encoded) > 260_000:
                    raise StreamingProviderError('OpenAI voice delta oversized')
                try:
                    pcm = base64.b64decode(encoded, validate=True)
                except (binascii.Error, ValueError) as e:
                    raise StreamingProviderError('Invalid OpenAI voice delta') from e
                if not pcm or len(pcm) % 2 or len(pcm) > MAX_DELTA:
                    raise StreamingProviderError('Invalid OpenAI PCM delta size')
                # API's dedicated translation WebSocket emits 24kHz PCM16 mono.
                if (event.get('sample_rate', 24000) != 24000 or
                    event.get('channels', 1) != 1 or
                    event.get('format', 'pcm16') != 'pcm16'):
                    raise StreamingProviderError('OpenAI voice format changed')
                yield ('audio_delta', pcm)
            elif kind == 'session.closed':
                return
            elif kind == 'error':
                raise StreamingProviderError('OpenAI translation stream failed')
            # Ignore session.created, session.updated, input transcripts and
            # optional metadata instead of turning them into phone audio.

    async def end_input(self):
        """Gracefully flush final translated syllables while output is drained."""
        if self.socket is not None and not self.closed:
            await self.socket.send(json.dumps({'type': 'session.close'}))

    async def close(self, *, flush: bool = False):
        if self.closed:
            return
        self.closed = True
        socket, self.socket = self.socket, None
        if socket is None:
            return
        if flush:
            try:
                await socket.send(json.dumps({'type': 'session.close'}))
            except Exception:
                pass
        await socket.close()
