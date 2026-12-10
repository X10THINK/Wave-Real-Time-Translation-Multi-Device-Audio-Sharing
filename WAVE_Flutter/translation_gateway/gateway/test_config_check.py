import pytest

from gateway.config_check import configuration_report
from gateway.streaming_provider import StreamingProviderError
from gateway.provider_factory import validate_provider_credentials
from fastapi.testclient import TestClient
from gateway.app import app


def test_gemini_preflight_requires_auth_and_supabase(monkeypatch):
    for name in ("GEMINI_API_KEY", "GOOGLE_CLOUD_PROJECT", "SUPABASE_URL",
                 "SUPABASE_PUBLISHABLE_KEY", "SUPABASE_ANON_KEY",
                 "SUPABASE_SERVICE_ROLE_KEY"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("WAVE_TRANSLATION_PROVIDER", "gemini")
    report = configuration_report()
    assert report["ready"] is False
    assert report["checks"]["GEMINI_AUTH"] is False


def test_gemini_credentials_are_checked_for_every_target(monkeypatch):
    monkeypatch.setenv("WAVE_TRANSLATION_PROVIDER", "gemini")
    monkeypatch.delenv("GEMINI_API_KEY", raising=False)
    monkeypatch.delenv("GOOGLE_CLOUD_PROJECT", raising=False)
    with pytest.raises(StreamingProviderError, match="GEMINI_API_KEY"):
        validate_provider_credentials("en")


def test_ready_report_never_contains_secret_values(monkeypatch):
    monkeypatch.setenv("WAVE_TRANSLATION_PROVIDER", "gemini")
    monkeypatch.setenv("GEMINI_API_KEY", "gemini-private")
    monkeypatch.setenv("SUPABASE_URL", "https://wave.supabase.co")
    monkeypatch.setenv("SUPABASE_PUBLISHABLE_KEY", "sb_publishable_test")
    monkeypatch.setenv("SUPABASE_SERVICE_ROLE_KEY", "do-not-print")
    report = configuration_report()
    assert report["ready"] is True
    assert "do-not-print" not in repr(report)
    assert "gemini-private" not in repr(report)


def test_readiness_endpoint_is_secret_safe(monkeypatch):
    monkeypatch.setenv("WAVE_TRANSLATION_PROVIDER", "gemini")
    monkeypatch.setenv("GEMINI_API_KEY", "gemini-private")
    monkeypatch.setenv("SUPABASE_URL", "https://wave.supabase.co")
    monkeypatch.setenv("SUPABASE_PUBLISHABLE_KEY", "sb_publishable_test")
    monkeypatch.setenv("SUPABASE_SERVICE_ROLE_KEY", "also-private")
    response = TestClient(app).get("/health/ready")
    assert response.status_code == 200
    assert response.json()["status"] == "ready"
    assert "also-private" not in response.text
    assert response.headers["cache-control"] == "no-store"


def test_readiness_rejects_invalid_provider_mode(monkeypatch):
    monkeypatch.setenv("WAVE_TRANSLATION_PROVIDER", "invalid")
    response = TestClient(app).get("/health/ready")
    assert response.status_code == 503
    assert response.json()["status"] == "not_ready"
