"""Gemini 3.5 Live Translate adapter for Tamil/English/Sinhala.

Authentication uses a server-side Gemini API key, with Google Cloud ADC as an
optional enterprise fallback. Credentials never reach a phone.
"""
from __future__ import annotations

import os
from collections.abc import Callable
from typing import Any

from .streaming_provider import StreamingProviderError

MODEL = "gemini-3.5-live-translate-preview"
TARGETS = frozenset({"en", "ta", "si"})
MAX_INPUT_BYTES = 64_000
MAX_OUTPUT_BYTES = 192_000


class GeminiLiveS2S:
    provider_id = "gemini-3.5-live-translate-preview"

    def __init__(self, *, target: str, project: str = "",
                 location: str = "global",
                 api_key: str = "",
                 client_factory: Callable[..., Any] | None = None,
                 continuous: bool = False):
        if target not in TARGETS:
            raise StreamingProviderError("Gemini target language is unsupported")
        self.target = target
        self.project = project or os.getenv("GOOGLE_CLOUD_PROJECT", "")
        self.api_key = api_key or os.getenv("GEMINI_API_KEY", "")
        self.location = location or os.getenv("GOOGLE_CLOUD_LOCATION", "global")
        if not self.api_key and not self.project:
            raise StreamingProviderError(
                "GEMINI_API_KEY or GOOGLE_CLOUD_PROJECT is required")
        self._client_factory = client_factory
        self.continuous = continuous
        self._client = self._context = self.session = self._responses = None
        self.closed = False

    def _build_client(self):
        if self._client_factory is not None:
            return self._client_factory(api_key=self.api_key,
                project=self.project, location=self.location)
        try:
            from google import genai
        except ImportError as exc:
            raise StreamingProviderError("google-genai is not installed") from exc
        if self.api_key:
            return genai.Client(api_key=self.api_key,
                http_options={"api_version": "v1beta"})
        return genai.Client(enterprise=True, project=self.project,
            location=self.location)

    def _build_config(self):
        try:
            from google.genai import types
        except ImportError as exc:
            raise StreamingProviderError("google-genai is not installed") from exc
        translation_type = getattr(types, "TranslationConfig", None)
        if translation_type is None:
            raise StreamingProviderError(
                "Installed google-genai SDK does not yet expose TranslationConfig"
            )
        return types.LiveConnectConfig(
            response_modalities=["AUDIO"],
            input_audio_transcription=types.AudioTranscriptionConfig(),
            output_audio_transcription=types.AudioTranscriptionConfig(),
            translation_config=translation_type(
                target_language_code=self.target, echo_target_language=False),
        )

    async def open(self):
        self._client = self._build_client()
        config = self._build_config() if self._client_factory is None else {
            "response_modalities": ["AUDIO"],
            "target_language_code": self.target,
            "echo_target_language": False,
            "input_audio_transcription": True,
            "output_audio_transcription": True,
        }
        self._context = self._client.aio.live.connect(model=MODEL, config=config)
        try:
            self.session = await self._context.__aenter__()
            self._responses = self._receive_responses()
        except BaseException:
            await self.close(flush=False)
            raise
        return self

    async def _receive_responses(self):
        while self.session is not None and not self.closed:
            received = False
            async for response in self.session.receive():
                received = True
                yield response
            if not self.continuous or not received:
                return

    async def send_audio(self, pcm_16k: bytes):
        if (self.closed or self.session is None or not pcm_16k or
                len(pcm_16k) % 2 or len(pcm_16k) > MAX_INPUT_BYTES):
            raise StreamingProviderError("Invalid live microphone frame")
        if self._client_factory is None:
            from google.genai import types
            audio = types.Blob(data=pcm_16k, mime_type="audio/pcm;rate=16000")
        else:
            audio = {"data": pcm_16k, "mime_type": "audio/pcm;rate=16000"}
        await self.session.send_realtime_input(audio=audio)

    async def events(self):
        if self._responses is None:
            raise StreamingProviderError("Gemini stream not connected")
        async for response in self._responses:
            content = getattr(response, "server_content", None)
            if content is None:
                continue
            transcript = getattr(content, "output_transcription", None)
            text = getattr(transcript, "text", None)
            if isinstance(text, str) and 0 < len(text) <= 2000:
                yield ("caption_delta", text)
            turn = getattr(content, "model_turn", None)
            for part in getattr(turn, "parts", ()) or ():
                inline = getattr(part, "inline_data", None)
                pcm = getattr(inline, "data", None)
                if pcm is None:
                    continue
                pcm = bytes(pcm)
                if not pcm or len(pcm) % 2 or len(pcm) > MAX_OUTPUT_BYTES:
                    raise StreamingProviderError("Invalid Gemini PCM delta size")
                yield ("audio_delta", pcm)
            # Explicit turn boundary lets clients commit one full chat bubble
            # instead of keeping a rolling/truncated caption string.
            if bool(getattr(content, "turn_complete", False)):
                yield ("caption_end", None)

    async def end_input(self):
        if self.session is not None and not self.closed:
            await self.session.send_realtime_input(audio_stream_end=True)

    async def close(self, *, flush: bool = False):
        if self.closed:
            return
        self.closed = True
        context, self._context = self._context, None
        self.session = self._responses = None
        if context is not None:
            await context.__aexit__(None, None, None)

