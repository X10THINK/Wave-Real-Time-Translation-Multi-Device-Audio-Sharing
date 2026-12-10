"""Select a server-side streaming translation provider per language group."""
from __future__ import annotations

import os

from .gemini_live_s2s import GeminiLiveS2S
from .streaming_provider import StreamingProviderError

SUPPORTED_TARGETS = frozenset({"ta", "en", "si"})


def configured_provider_mode() -> str:
    mode = os.getenv("WAVE_TRANSLATION_PROVIDER", "gemini").strip().lower()
    if mode != "gemini":
        raise StreamingProviderError("WAVE_TRANSLATION_PROVIDER must be gemini")
    return "gemini"


def selected_provider(target: str) -> str:
    if target not in SUPPORTED_TARGETS:
        raise StreamingProviderError(f"Unsupported target language: {target}")
    configured_provider_mode()
    return "gemini"


def validate_provider_credentials(target: str) -> str:
    """Fail before microphone capture; never return or log secret values."""
    selected = selected_provider(target)
    if not (os.getenv("GEMINI_API_KEY", "").strip() or
            os.getenv("GOOGLE_CLOUD_PROJECT", "").strip()):
        raise StreamingProviderError(
            "GEMINI_API_KEY or GOOGLE_CLOUD_PROJECT is required on the gateway")
    return selected


def create_live_provider(speaker, target: str, *, continuous: bool = False):
    validate_provider_credentials(target)
    return GeminiLiveS2S(
        target=target, project=os.getenv("GOOGLE_CLOUD_PROJECT", ""),
        api_key=os.getenv("GEMINI_API_KEY", ""),
        location=os.getenv("GOOGLE_CLOUD_LOCATION", "global"),
        continuous=continuous)

