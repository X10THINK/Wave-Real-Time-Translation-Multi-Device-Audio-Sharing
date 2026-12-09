"""WAVE Calls only — independent FastAPI WebSocket translation service.

Run separately: uvicorn gateway.call_translate_app:app --host 0.0.0.0 --port 8011 --workers 1
Existing WAVE translation /v1/room-live and Audio Share engine remain untouched.
Untranslated microphone audio is *never* forwarded to the other caller.
The server processes audio, so transport is TLS encrypted, NOT cryptographic E2EE.
"""
from __future__ import annotations

import asyncio
import base64
import binascii
from dataclasses import dataclass, field
import json
import logging
import os
import time
from typing import Any
from uuid import UUID

from fastapi import FastAPI, WebSocket, WebSocketDisconnect
import httpx

from .config_check import configuration_report
from .provider_factory import create_live_provider, validate_provider_credentials
from .streaming_provider import StreamingProviderError
from .audio_pacing import AudioRelayOverloaded, PacedPcmRelay

app = FastAPI(title="WAVE Calls translated audio gateway")
logger = logging.getLogger("uvicorn.error")
ROOMS: dict[str, "TranslatedCallRoom"] = {}
ROOMS_LOCK = asyncio.Lock()
LANGUAGES = {"en", "ta", "si"}
PCM16_HZ = 16000
CALL_MIC_FRAME_MS = 20
CALL_MIC_FRAME_BYTES = PCM16_HZ * 2 * CALL_MIC_FRAME_MS // 1000
CALL_OUTPUT_HZ = 24000
CALL_OUTPUT_FRAME_MS = 20
CALL_OUTPUT_FRAME_BYTES = CALL_OUTPUT_HZ * 2 * CALL_OUTPUT_FRAME_MS // 1000
CALL_OUTPUT_QUEUE_MS = 600
AUTH_TIMEOUT = 12
PROVIDER_OPEN_TIMEOUT = 12


class CallUnavailable(Exception):
    """Safe failure that can be shown without exposing credentials."""


@dataclass
class CallPeer:
    uid: str
    role: str
    language: str
    ws: WebSocket
    send_lock: asyncio.Lock = field(default_factory=asyncio.Lock)
    provider: Any = None
    output_task: asyncio.Task | None = None
    output_relay: PacedPcmRelay | None = None
    first_mic_received_at: float | None = None
    first_gemini_audio_at: float | None = None
    first_packet_sent_at: float | None = None
    mic_frame_count: int = 0
    mic_sequence_gaps: int = 0
    last_mic_sequence: int | None = None
    output_pcm_bytes: int = 0
    # Token-bucket bounds paid Gemini PCM to real-time 16kHz/mono with a
    # one-second jitter allowance; it prevents multi-second stale mic bursts.
    pcm_budget: float = 32000.0
    last_pcm_at: float = field(default_factory=time.monotonic)

    async def send(self, payload: dict) -> None:
        async with self.send_lock:
            await self.ws.send_json(payload)


class CallBackend:
    def __init__(self, client: httpx.AsyncClient | None = None):
        self.url = os.getenv("SUPABASE_URL", "").rstrip("/")
        self.publishable = (os.getenv("SUPABASE_PUBLISHABLE_KEY") or
                            os.getenv("SUPABASE_ANON_KEY", ""))
        self.secret = os.getenv("SUPABASE_SERVICE_ROLE_KEY", "")
        self.client = client or httpx.AsyncClient(timeout=10)
        self.owns_client = client is None

    def admin_headers(self) -> dict:
        headers = {"apikey": self.secret}
        if not self.secret.startswith("sb_secret_"):
            headers["Authorization"] = f"Bearer {self.secret}"
        return headers

    async def close(self):
        if self.owns_client:
            await self.client.aclose()

    async def validate(self, call_id: str, token: str) -> dict:
        if not (self.url.startswith("https://") and self.publishable and
                self.secret and 40 < len(token) < 5000):
            raise CallUnavailable("Call authentication unavailable")
        resp = await self.client.get(
            f"{self.url}/auth/v1/user",
            headers={"apikey": self.publishable,
                     "Authorization": f"Bearer {token}"},
        )
        if resp.status_code != 200:
            raise CallUnavailable("Sign in to WAVE again")
        who = resp.json()
        if not who.get("id") or who.get("is_anonymous"):
            raise CallUnavailable("Registered WAVE account required")
        res = await self.client.get(
            f"{self.url}/rest/v1/wave_call_sessions",
            params={
                "id": f"eq.{call_id}",
                "select": "id,caller_id,callee_id,state,translated_mode,"
                          "caller_language,callee_language",
            },
            headers=self.admin_headers(),
        )
        res.raise_for_status()
        data = res.json()
        if len(data) != 1 or data[0].get("state") != "accepted" or not data[0].get("translated_mode"):
            raise CallUnavailable("Translated call not accepted")
        session = data[0]
        uid = who["id"]
        if uid not in (session["caller_id"], session["callee_id"]):
            raise CallUnavailable("You are not a participant in this call")
        role = "caller" if uid == session["caller_id"] else "callee"
        lang = session["caller_language"] if role == "caller" else session["callee_language"]
        if lang not in LANGUAGES:
            raise CallUnavailable("Unsupported WAVE language")
        return {"uid": uid, "role": role, "language": lang}

    async def available(self, caller_id: str) -> int:
        resp = await self.client.get(
            f"{self.url}/rest/v1/wave_call_time_wallets",
            params={"user_id": f"eq.{caller_id}", "select": "remaining_seconds"},
            headers=self.admin_headers(),
        )
        resp.raise_for_status()
        rows = resp.json()
        return int(rows[0]["remaining_seconds"]) if len(rows) == 1 else 0

    async def charge(self, call_id: str, tick_key: str) -> int:
        resp = await self.client.post(
            f"{self.url}/rest/v1/rpc/wave_call_charge_second",
            headers={**self.admin_headers(), "Content-Type": "application/json"},
            json={"p_call": call_id, "p_tick": tick_key},
        )
        resp.raise_for_status()
        result = resp.json()
        if not isinstance(result, dict) or result.get("charged") is not True:
            raise CallUnavailable("Caller has no WAVE Call minutes available")
        return int(result["remaining_seconds"])


class TranslatedCallRoom:
    def __init__(self, call_id: str, backend: CallBackend):
        self.id = call_id
        self.backend = backend
        self.peers: dict[str, CallPeer] = {}
        self.lock = asyncio.Lock()
        self.started = False
        self.closed = False
        self.charge_task: asyncio.Task | None = None
        self.tick_index = 0
        self.epoch = int(time.monotonic() * 1000)
        self.last_media_at = time.monotonic()
        self.setup_ms: int | None = None

    async def _open_provider_pair(self, participants: list[CallPeer]) -> None:
        """Open both persistent direction sessions concurrently or close both."""
        for speaker in participants:
            receiver = next(p for p in participants if p.uid != speaker.uid)
            validate_provider_credentials(receiver.language)
            speaker.provider = create_live_provider(
                speaker, receiver.language, continuous=True)

        tasks = [
            asyncio.create_task(
                asyncio.wait_for(peer.provider.open(), timeout=PROVIDER_OPEN_TIMEOUT)
            )
            for peer in participants
        ]
        try:
            done, pending = await asyncio.wait(
                tasks,
                timeout=PROVIDER_OPEN_TIMEOUT + 0.5,
                return_when=asyncio.FIRST_EXCEPTION,
            )
            failure: BaseException | None = None
            for task in done:
                if task.cancelled():
                    failure = asyncio.CancelledError()
                    break
                error = task.exception()
                if error is not None:
                    failure = error
                    break
            if pending or failure is not None or len(done) != len(tasks):
                if failure is not None:
                    raise failure
                raise TimeoutError("Gemini Live sessions did not both become ready")
        except BaseException:
            # asyncio.wait does not own/cancel child tasks when its caller is
            # cancelled. Explicitly stop both opens and close both providers.
            for task in tasks:
                if not task.done():
                    task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)
            await self._close_providers()
            raise

    async def _send_translated_frame(
        self, speaker: CallPeer, receiver: CallPeer, sequence: int, pcm: bytes
    ) -> None:
        await receiver.send({
            "type": "translated_pcm",
            "sequence": sequence,
            "sample_rate_hz": CALL_OUTPUT_HZ,
            "frame_duration_ms": round(len(pcm) * 1000 / (CALL_OUTPUT_HZ * 2), 2),
            "pcm16_base64": base64.b64encode(pcm).decode("ascii"),
        })
        if speaker.first_packet_sent_at is None:
            speaker.first_packet_sent_at = time.monotonic()
            if speaker.first_gemini_audio_at is not None:
                logger.info(
                    "WAVE_CALL_AUDIO_METRIC direction=%s "
                    "first_gemini_audio_to_first_packet_send_ms=%d",
                    speaker.role,
                    round((speaker.first_packet_sent_at - speaker.first_gemini_audio_at) * 1000),
                )

    async def join(self, peer: CallPeer) -> None:
        async with self.lock:
            if self.closed or peer.uid in self.peers or len(self.peers) >= 2:
                raise CallUnavailable("Call already connected on another device")
            self.peers[peer.uid] = peer
            if len(self.peers) == 1:
                await peer.send({"type": "waiting", "message": "Waiting for the other user"})
                return

            participants = list(self.peers.values())
            if {p.role for p in participants} != {"caller", "callee"}:
                raise CallUnavailable("Invalid caller/receiver pairing")

            setup_started_at = time.monotonic()
            caller = next(p for p in participants if p.role == "caller")
            # Reject zero-credit calls before opening either provider session.
            if await self.backend.available(caller.uid) <= 0:
                raise CallUnavailable("Caller has no WAVE Call minutes available")
            try:
                await self._open_provider_pair(participants)
            except Exception as exc:
                await self._close_providers()
                logger.warning("Call translation setup failed: %s", type(exc).__name__)
                if isinstance(exc, StreamingProviderError) and not configuration_report()["ready"]:
                    raise CallUnavailable("Calling server needs Gemini configuration") from exc
                if isinstance(exc, (TimeoutError, asyncio.TimeoutError)):
                    raise CallUnavailable("Translation sessions timed out") from exc
                raise CallUnavailable("Translation provider could not start") from exc

            # Billing starts only after BOTH persistent Gemini sessions are ready.
            try:
                remaining = await self._tick()
            except Exception:
                await self._close_providers()
                raise

            self.setup_ms = round((time.monotonic() - setup_started_at) * 1000)
            self.started = True
            for speaker in participants:
                receiver = next(p for p in participants if p.uid != speaker.uid)
                speaker.output_relay = PacedPcmRelay(
                    lambda sequence, pcm, source=speaker, target=receiver:
                        self._send_translated_frame(source, target, sequence, pcm),
                    bytes_per_second=CALL_OUTPUT_HZ * 2,
                    max_frames=60,
                    max_pending_ms=CALL_OUTPUT_QUEUE_MS,
                )
                speaker.output_relay.start()
                speaker.output_task = asyncio.create_task(self._forward(speaker))
            self.charge_task = asyncio.create_task(self._charge_loop())
            for listener in participants:
                body = {
                    "type": "peer_ready",
                    "transport": "wss",
                    "translated": True,
                    "setup_ms": self.setup_ms,
                    "mic_frame_ms": CALL_MIC_FRAME_MS,
                    "output_frame_ms": CALL_OUTPUT_FRAME_MS,
                }
                if listener.role == "caller":
                    body["remaining_seconds"] = remaining
                await listener.send(body)
            logger.info(
                "WAVE_CALL_AUDIO_METRIC call_setup_ms=%d provider_sessions=2 "
                "provider_open_mode=parallel mic_frame_ms=%d output_frame_ms=%d",
                self.setup_ms, CALL_MIC_FRAME_MS, CALL_OUTPUT_FRAME_MS,
            )

    async def _tick(self) -> int:
        self.tick_index += 1
        # Stable tick keys per in-memory room epoch; idempotent SQL RPC.
        return await self.backend.charge(self.id, f"{self.epoch}:{self.tick_index}")

    async def _charge_loop(self):
        try:
            while not self.closed:
                await asyncio.sleep(1)
                if self.closed or not self.started or len(self.peers) != 2:
                    break
                remaining = await self._tick()
                for listener in list(self.peers.values()):
                    if listener.role == "caller":
                        await listener.send({"type": "minutes", "remaining_seconds": remaining})
                if remaining <= 0:
                    raise CallUnavailable("WAVE Call minutes exhausted")
                # Avoid charging endlessly if accepted but silent/abandoned.
                if time.monotonic() - self.last_media_at > 35:
                    raise CallUnavailable("Call disconnected due to audio inactivity")
        except (Exception, asyncio.CancelledError) as exc:
            if not self.closed:
                await self.stop(str(exc) if isinstance(exc, CallUnavailable)
                                else "Call credit service unavailable")

    async def _forward(self, speaker: CallPeer):
        try:
            async for kind, item in speaker.provider.events():
                if self.closed:
                    return
                receiver = next((p for p in self.peers.values()
                                 if p.uid != speaker.uid), None)
                if receiver is None:
                    return
                if kind == "audio_delta":
                    if not isinstance(item, bytes) or not item or len(item) > 192000 or len(item) % 2:
                        continue
                    now = time.monotonic()
                    if speaker.first_gemini_audio_at is None:
                        speaker.first_gemini_audio_at = now
                        if speaker.first_mic_received_at is not None:
                            logger.info(
                                "WAVE_CALL_AUDIO_METRIC direction=%s "
                                "gateway_first_mic_to_first_gemini_audio_ms=%d",
                                speaker.role,
                                round((now - speaker.first_mic_received_at) * 1000),
                            )
                    speaker.output_pcm_bytes += len(item)
                    relay = speaker.output_relay
                    if relay is None:
                        raise CallUnavailable("Translated audio relay is unavailable")
                    # Provider chunks can arrive in bursts. Slice the continuous PCM
                    # into 20 ms frames; the relay sends the first immediately and
                    # paces following frames by their exact audio duration.
                    for offset in range(0, len(item), CALL_OUTPUT_FRAME_BYTES):
                        frame = item[offset:offset + CALL_OUTPUT_FRAME_BYTES]
                        await relay.enqueue_wait(frame, timeout=8)
                elif kind == "caption_delta" and isinstance(item, str):
                    await receiver.send({"type": "caption", "delta": item[:1200],
                                         "language": receiver.language})
                elif kind == "caption_end":
                    await receiver.send({"type": "caption_end"})
        except (Exception, asyncio.CancelledError) as exc:
            if not self.closed:
                if isinstance(exc, AudioRelayOverloaded):
                    await self.stop("Translated audio could not keep up with realtime playback")
                else:
                    await self.stop("Translation provider unavailable")

    async def feed(self, peer: CallPeer, message: dict):
        if self.closed or not self.started or peer.provider is None:
            return
        if message.get("type") != "audio":
            if message.get("type") == "ping":
                await peer.send({"type": "pong"})
            return
        encoded = message.get("pcm16_base64")
        if not isinstance(encoded, str) or not (4 <= len(encoded) <= 2000):
            raise CallUnavailable("Invalid microphone frame")
        try:
            pcm = base64.b64decode(encoded, validate=True)
        except (ValueError, binascii.Error) as exc:
            raise CallUnavailable("Invalid microphone frame") from exc
        if len(pcm) != CALL_MIC_FRAME_BYTES:
            raise CallUnavailable("Microphone audio must be 20 ms PCM16 mono at 16 kHz")

        sequence = message.get("sequence")
        if sequence is not None:
            if not isinstance(sequence, int) or sequence < 0:
                raise CallUnavailable("Invalid microphone frame sequence")
            if peer.last_mic_sequence is not None and sequence != peer.last_mic_sequence + 1:
                peer.mic_sequence_gaps += abs(sequence - peer.last_mic_sequence - 1)
            peer.last_mic_sequence = sequence

        now = time.monotonic()
        peer.pcm_budget = min(32000.0,
            peer.pcm_budget + max(0, now - peer.last_pcm_at) * 32000.0)
        peer.last_pcm_at = now
        if len(pcm) > peer.pcm_budget:
            raise CallUnavailable("Microphone audio exceeded realtime limit")
        peer.pcm_budget -= len(pcm)
        self.last_media_at = now
        if peer.first_mic_received_at is None:
            peer.first_mic_received_at = now
        peer.mic_frame_count += 1
        # Each 20 ms frame is sent into the same persistent Gemini Live session.
        await peer.provider.send_audio(pcm)

    async def _close_providers(self):
        providers = []
        for peer in list(self.peers.values()):
            if peer.provider is not None:
                providers.append(peer.provider)
                peer.provider = None
        if providers:
            await asyncio.gather(
                *(provider.close() for provider in providers),
                return_exceptions=True,
            )

    def _log_audio_metrics(self) -> None:
        for peer in list(self.peers.values()):
            relay = peer.output_relay
            relay_metrics = relay.metrics() if relay is not None else {
                "pending_audio_ms": 0,
                "sent_audio_ms": 0,
            }
            gateway_peak_ms = relay.peak_pending_audio_ms if relay is not None else 0
            mic_to_gemini = (
                round((peer.first_gemini_audio_at - peer.first_mic_received_at) * 1000)
                if peer.first_mic_received_at is not None and
                peer.first_gemini_audio_at is not None else None
            )
            gemini_to_packet = (
                round((peer.first_packet_sent_at - peer.first_gemini_audio_at) * 1000)
                if peer.first_packet_sent_at is not None and
                peer.first_gemini_audio_at is not None else None
            )
            logger.info(
                "WAVE_CALL_AUDIO_METRIC direction=%s setup_ms=%s "
                "gateway_first_mic_to_first_gemini_audio_ms=%s "
                "first_gemini_audio_to_first_packet_send_ms=%s "
                "gateway_peak_queue_ms=%d gateway_pending_queue_ms=%d "
                "gateway_sent_audio_ms=%d mic_frames=%d mic_sequence_gaps=%d "
                "output_pcm_bytes=%d",
                peer.role,
                self.setup_ms,
                mic_to_gemini,
                gemini_to_packet,
                gateway_peak_ms,
                relay_metrics["pending_audio_ms"],
                relay_metrics["sent_audio_ms"],
                peer.mic_frame_count,
                peer.mic_sequence_gaps,
                peer.output_pcm_bytes,
            )

    async def stop(self, reason: str = "Call ended"):
        async with self.lock:
            if self.closed:
                return
            self.closed = True
        tasks = [self.charge_task] + [p.output_task for p in self.peers.values()]
        for task in tasks:
            if task and task is not asyncio.current_task() and not task.done():
                task.cancel()
        if tasks:
            await asyncio.gather(
                *(task for task in tasks if task and task is not asyncio.current_task()),
                return_exceptions=True,
            )
        relays = [p.output_relay for p in self.peers.values() if p.output_relay is not None]
        if relays:
            await asyncio.gather(*(relay.cancel() for relay in relays), return_exceptions=True)
        self._log_audio_metrics()
        await self._close_providers()
        for peer in list(self.peers.values()):
            try:
                await peer.send({"type": "ended", "message": reason[:120]})
            except Exception:
                pass
            try:
                await peer.ws.close()
            except Exception:
                pass
        async with ROOMS_LOCK:
            if ROOMS.get(self.id) is self:
                ROOMS.pop(self.id, None)


@app.get("/health/call-translate")
async def ready():
    return {"status": "live", "service": "wave_call_translate",
            "configured": configuration_report()["ready"]}


@app.websocket("/v1/call-translate/{call_id}")
async def encrypted_translated_call(ws: WebSocket, call_id: str):
    try:
        UUID(call_id)
    except ValueError:
        await ws.close(code=1008, reason="Invalid call")
        return

    await ws.accept()
    backend = CallBackend()
    room: TranslatedCallRoom | None = None
    peer: CallPeer | None = None
    failure = None
    try:
        raw = await asyncio.wait_for(ws.receive_text(), timeout=AUTH_TIMEOUT)
        if len(raw) > 7000:
            raise CallUnavailable("Invalid join request")
        initial = json.loads(raw)
        if not isinstance(initial, dict) or initial.get("type") != "join":
            raise CallUnavailable("Join request required")
        token = initial.get("access_token")
        if not isinstance(token, str):
            raise CallUnavailable("Account required")
        principal = await backend.validate(call_id, token)
        peer = CallPeer(ws=ws, **principal)
        async with ROOMS_LOCK:
            if call_id not in ROOMS or ROOMS[call_id].closed:
                ROOMS[call_id] = TranslatedCallRoom(call_id, backend)
            room = ROOMS[call_id]
        await room.join(peer)
        while not room.closed:
            raw = await ws.receive_text()
            if len(raw) > 95000:
                raise CallUnavailable("Invalid microphone frame")
            msg = json.loads(raw)
            if not isinstance(msg, dict):
                raise CallUnavailable("Invalid packet")
            await room.feed(peer, msg)
    except CallUnavailable as exc:
        failure = str(exc)
    except (ValueError, TimeoutError):
        failure = "Invalid or incomplete call request"
    except WebSocketDisconnect:
        pass
    except Exception as exc:
        logger.warning("Call session failed: %s", type(exc).__name__)
        failure = "Translation service unavailable"
    finally:
        if room is not None and peer is not None and room.peers.get(peer.uid) is peer:
            await room.stop(failure or "Other user left the translated call")
        elif failure is not None:
            try:
                await ws.send_json({"type": "error", "message": failure[:120]})
            except Exception:
                pass
        await backend.close()
        try:
            await ws.close()
        except Exception:
            pass

