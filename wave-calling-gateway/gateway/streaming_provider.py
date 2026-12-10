"""Provider-neutral contract for WAVE live speech translation."""
from __future__ import annotations

from typing import AsyncIterator, Protocol


class StreamingProviderError(Exception):
    """Safe provider/configuration failure exposed to the room controller."""


class LiveTranslationProvider(Protocol):
    provider_id: str

    async def open(self) -> "LiveTranslationProvider": ...
    async def send_audio(self, pcm_16k: bytes) -> None: ...
    def events(self) -> AsyncIterator[tuple[str, str | bytes]]: ...
    async def end_input(self) -> None: ...
    async def close(self, *, flush: bool = False) -> None: ...

