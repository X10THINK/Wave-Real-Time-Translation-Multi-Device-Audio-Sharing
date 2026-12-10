"""Translation-only authenticated Gemini 3.5 live room, separate from Audio Share.

V1 vertical slice: spoken Tamil -> streamed English audio/caption deltas.
No VAD/silence timer, no complete MP3, no per-receiver AI connection.
Direct WebSockets carry translated media. Authorized Broadcast receivers can
request a short-lived scoped grant for optional local forwarding.
"""
from __future__ import annotations

import asyncio
import base64
import binascii
import os
import hashlib
import hmac
import secrets
import time
import uuid
from collections import deque
from dataclasses import dataclass, field
from collections.abc import Callable
from typing import Any

from fastapi import WebSocket, WebSocketDisconnect

from .group_media import (
    CreditLedger, NoCredits, Listener, RoomAccessError,
    RoomAccessUnavailable, RoomAuthorizer, RoomHub, GroupMediaRoom, RoomPrincipal,
)
from .provider_factory import (
    create_live_provider, configured_provider_mode, validate_provider_credentials,
)
from .streaming_provider import LiveTranslationProvider, StreamingProviderError

S2S_HUB = RoomHub()
COORDINATORS: dict[str, 'LiveCoordinator'] = {}
COORDINATOR_LOCK = asyncio.Lock()
HOST_REJOIN_TASKS: dict[str, asyncio.Task] = {}
MAX_AUDIO_FRAME_BYTES = 32_000   # 1s mono PCM16 @ 16kHz
MAX_SOCKET_EVENT_BYTES = 90_000
LIVE_OUTPUT_FRAME_BYTES = 1_920  # 40 ms mono PCM16 @ 24 kHz
# Each per-language pipeline reserves one second at a time; each reservation
# settles with the EXACT actually forwarded duration (including partial final
# second) by a service_role-only SQL RPC. Never charge per subscriber.
RESERVE_MS = 1000
RECOVERY_SECONDS = 2
RECOVERY_PACKETS = 50
RECOVERY_MAX_REPLAY_PACKETS = 8
AUTH_REFRESH_SECONDS = 30
IDLE_AUTH_CHECK_SECONDS = 10


class _UnusedSegmentedProcessor:
    """RoomHub compatibility shell; live rooms use only Gemini LanguagePipe."""

    async def close(self):
        return None

    async def recognize(self, _pcm: bytes):
        raise RuntimeError("Segmented processor is disabled for Gemini live rooms")

    async def translate(self, *_args):
        raise RuntimeError("Segmented processor is disabled for Gemini live rooms")

    async def speak(self, *_args):
        raise RuntimeError("Segmented processor is disabled for Gemini live rooms")


def _percentile(values: list[int], percentile: float) -> int | None:
    if not values:
        return None
    ordered = sorted(values)
    index = min(len(ordered) - 1, max(0, int((len(ordered) - 1) * percentile)))
    return ordered[index]


@dataclass
class LiveMetrics:
    provider_sessions_started: int = 0
    provider_failures: int = 0
    source_audio_ms: int = 0
    fanout_packets: int = 0
    replay_packets: int = 0
    receiver_queue_drops: int = 0
    peak_receiver_queue_depth: int = 0
    first_caption_ms: list[int] = field(default_factory=list)
    first_audio_ms: list[int] = field(default_factory=list)
    rolling_lag_ms: list[int] = field(default_factory=list)

    def sample(self, bucket: list[int], value: int):
        bucket.append(max(0, value))
        if len(bucket) > 512:
            del bucket[:len(bucket) - 512]

    def snapshot(self) -> dict:
        return {
            'provider_sessions_started': self.provider_sessions_started,
            'provider_failures': self.provider_failures,
            'source_audio_ms': self.source_audio_ms,
            'fanout_packets': self.fanout_packets,
            'replay_packets': self.replay_packets,
            'receiver_queue_drops': self.receiver_queue_drops,
            'peak_receiver_queue_depth': self.peak_receiver_queue_depth,
            'first_caption_p50_ms': _percentile(self.first_caption_ms, .50),
            'first_caption_p95_ms': _percentile(self.first_caption_ms, .95),
            'first_audio_p50_ms': _percentile(self.first_audio_ms, .50),
            'first_audio_p95_ms': _percentile(self.first_audio_ms, .95),
            'rolling_lag_p50_ms': _percentile(self.rolling_lag_ms, .50),
            'rolling_lag_p95_ms': _percentile(self.rolling_lag_ms, .95),
        }


class StreamCreditMeter:
    """Credit metering kept off the per-frame critical path.

    A one-second reservation is prefetched halfway through the current block.
    Completed blocks settle in background tasks while the next reserved block
    is already available. Unused prefetched credit is settled at zero on MIC OFF.
    Durable reconciliation remains the fallback for a failed settlement RPC.
    """
    def __init__(self, ledger: CreditLedger, host_id: str, key_prefix: str):
        self.ledger, self.host_id, self.prefix = ledger, host_id, key_prefix
        self.current: dict[str, Any] | None = None
        self.next_reservation_task: asyncio.Task | None = None
        self.counter = 0
        self.settlement_tasks: set[asyncio.Task] = set()
        self.settlement_failures = 0

    async def _reserve_new(self) -> dict[str, Any]:
        self.counter += 1
        key = f'{self.prefix}:{self.counter}'
        if not await self.ledger.reserve(self.host_id, key, RESERVE_MS):
            raise TranslationCreditsUnavailable('No translation credits available')
        return {'key': key, 'used_bytes': 0}

    async def _settle_reservation(self, reservation: dict[str, Any]) -> None:
        actual = min(RESERVE_MS, int(reservation['used_bytes']) // 32)
        result = await self.ledger._rpc('wave_settle_live_translation_credit', {
            'p_segment': reservation['key'], 'p_processed_ms': actual,
        })
        if result.get('settled') is not True:
            raise TranslationCreditsUnavailable('Credit settlement unavailable')

    def _schedule_settlement(self, reservation: dict[str, Any]) -> None:
        task = asyncio.create_task(self._settle_reservation(reservation))
        self.settlement_tasks.add(task)

        def finished(done: asyncio.Task) -> None:
            self.settlement_tasks.discard(done)
            if done.cancelled():
                return
            try:
                error = done.exception()
            except asyncio.CancelledError:
                return
            if error is not None:
                self.settlement_failures += 1

        task.add_done_callback(finished)

    def _prefetch_next(self) -> None:
        if self.next_reservation_task is None:
            self.next_reservation_task = asyncio.create_task(self._reserve_new())

    async def _take_prefetched_or_reserve(self) -> dict[str, Any]:
        task = self.next_reservation_task
        self.next_reservation_task = None
        if task is not None:
            return await task
        return await self._reserve_new()

    async def forward(self, pcm: bytes, provider: LiveTranslationProvider):
        cursor = 0
        capacity = RESERVE_MS * 32  # 16 kHz mono PCM16 = 32 bytes/ms
        while cursor < len(pcm):
            if self.current is None:
                self.current = await self._take_prefetched_or_reserve()
            remaining = capacity - int(self.current['used_bytes'])
            if remaining <= 0:
                completed = self.current
                self.current = None
                self._schedule_settlement(completed)
                self._prefetch_next()
                self.current = await self._take_prefetched_or_reserve()
                continue
            amount = min(len(pcm) - cursor, remaining)
            amount -= amount % 2
            if amount < 2:
                break
            # Start the next DB reservation before this block is exhausted.
            if int(self.current['used_bytes']) + amount >= capacity // 2:
                self._prefetch_next()
            data = pcm[cursor:cursor + amount]
            await provider.send_audio(data)
            cursor += amount
            self.current['used_bytes'] = int(self.current['used_bytes']) + amount
            if int(self.current['used_bytes']) >= capacity:
                completed = self.current
                self.current = None
                self._schedule_settlement(completed)
                self._prefetch_next()
                self.current = await self._take_prefetched_or_reserve()

    async def finish(self):
        if self.current is not None:
            current, self.current = self.current, None
            self._schedule_settlement(current)
        # A prefetch may have completed just before MIC OFF. Release its unused
        # reservation at zero rather than leaving wallet credit locked.
        task, self.next_reservation_task = self.next_reservation_task, None
        if task is not None:
            try:
                unused = await task
            except Exception:
                unused = None
            if unused is not None:
                self._schedule_settlement(unused)
        pending = tuple(self.settlement_tasks)
        if pending:
            results = await asyncio.gather(*pending, return_exceptions=True)
            if any(isinstance(result, BaseException) for result in results):
                self.settlement_failures += sum(
                    1 for result in results if isinstance(result, BaseException))
        if self.settlement_failures:
            raise TranslationCreditsUnavailable('Credit settlement pending reconciliation')


class TranslationCreditsUnavailable(Exception):
    pass


class LanguagePipe:
    def __init__(self, coordinator: 'LiveCoordinator', speaker: Listener,
                 target: str, provider: LiveTranslationProvider):
        self.coordinator, self.speaker, self.target = coordinator, speaker, target
        self.provider = provider
        self.key = (speaker.principal.user_id, target)
        self.epoch = coordinator.room.epoch
        self.stream_epoch = uuid.uuid4().hex
        self.sequence = 0
        self._send_lock = asyncio.Lock()
        self.reader: asyncio.Task | None = None
        self.stopping = False
        self.recent = deque(maxlen=RECOVERY_PACKETS)
        self.first_input_at: float | None = None
        self.last_input_at: float | None = None
        self.first_caption_seen = False
        self.first_audio_seen = False
        self.meter = StreamCreditMeter(coordinator.room.billing,
            coordinator.room.host_id,
            f's2s:{coordinator.room.room_id}:{self.stream_epoch}')

    async def start(self):
        await self.provider.open()
        self.coordinator.metrics.provider_sessions_started += 1
        self.reader = asyncio.create_task(self._receive())
        return self

    def _current(self) -> bool:
        room = self.coordinator.room
        return (not self.stopping and room.owner_active and
            room.epoch == self.epoch and
            room.members.get(self.speaker.principal.user_id) is self.speaker)

    async def send(self, pcm: bytes):
        async with self._send_lock:
            if not self._current():
                raise RoomAccessError('Speaker no longer authorized')
            # For each frame, no more than one provider audio append per
            # language group. Reconnect/late joins don't create new sessions.
            await self.meter.forward(pcm, self.provider)
            now = time.monotonic()
            if self.first_input_at is None:
                self.first_input_at = now
            self.last_input_at = now
            self.coordinator.metrics.source_audio_ms += len(pcm) // 32

    async def _receive(self):
        pcm_pending = bytearray()
        try:
            async for kind, value in self.provider.events():
                if (not self.coordinator._authorization_healthy or
                    not self._current()):
                    break
                now = time.monotonic()
                if self.first_input_at is not None:
                    elapsed = int((now - self.first_input_at) * 1000)
                    if kind == 'caption_delta' and not self.first_caption_seen:
                        self.first_caption_seen = True
                        self.coordinator.metrics.sample(
                            self.coordinator.metrics.first_caption_ms, elapsed)
                    if kind == 'audio_delta' and not self.first_audio_seen:
                        self.first_audio_seen = True
                        self.coordinator.metrics.sample(
                            self.coordinator.metrics.first_audio_ms, elapsed)
                if self.last_input_at is not None:
                    self.coordinator.metrics.sample(
                        self.coordinator.metrics.rolling_lag_ms,
                        int((now - self.last_input_at) * 1000))
                if (not self.coordinator._authorization_healthy or
                    not self._current()):
                    break
                # Emit short ordered 40 ms PCM frames. The previous 200 ms
                # batching added avoidable receiver latency during continuous
                # speech. Keep arbitrary provider chunks aligned to PCM16.
                values = [value]
                if kind == 'audio_delta':
                    pcm_pending.extend(value)
                    values = []
                    while len(pcm_pending) >= LIVE_OUTPUT_FRAME_BYTES:
                        values.append(bytes(pcm_pending[:LIVE_OUTPUT_FRAME_BYTES]))
                        del pcm_pending[:LIVE_OUTPUT_FRAME_BYTES]
                elif kind == 'caption_end':
                    # Flush the final sub-40ms PCM tail before committing the
                    # transcript bubble so audio and text keep the same order.
                    if pcm_pending:
                        self.sequence += 1
                        tail_packet = {
                            'type': 'audio_delta',
                            'stream_id': self.coordinator.room.stream_id,
                            'stream_epoch': self.stream_epoch,
                            'group_id': f'{self.coordinator.room.room_id}/{self.speaker.principal.user_id}/{self.target}/{self.stream_epoch}',
                            'sequence': self.sequence,
                            'language': self.target,
                            'sample_rate_hz': 24000,
                            'pcm16_base64': base64.b64encode(bytes(pcm_pending)).decode('ascii'),
                            'received_at_ms': int(time.monotonic() * 1000),
                            'relay_time_ms': int(time.time() * 1000),
                            '_cached_at': time.monotonic(),
                        }
                        pcm_pending.clear()
                        self.recent.append(dict(tail_packet))
                        await self.coordinator.emit(self, tail_packet)
                    values = [None]
                for value_piece in values:
                    self.sequence += 1
                    packet = {
                    'type': kind,
                    'stream_id': self.coordinator.room.stream_id,
                    'stream_epoch': self.stream_epoch,
                    'group_id': f'{self.coordinator.room.room_id}/{self.speaker.principal.user_id}/{self.target}/{self.stream_epoch}',
                    'sequence': self.sequence,
                    'language': self.target,
                    'sample_rate_hz': 24000,
                    'received_at_ms': int(time.monotonic() * 1000),
                }
                    if kind == 'caption_delta':
                        packet['delta'] = value_piece
                    elif kind == 'audio_delta':
                        packet['pcm16_base64'] = base64.b64encode(value_piece).decode('ascii')
                    packet['relay_time_ms'] = int(time.time() * 1000)
                    packet['_cached_at'] = time.monotonic()
                    self.recent.append(dict(packet))
                    await self.coordinator.emit(self, packet)
                self.coordinator.record_success(self.key)
            # Flush the last incomplete frame only on clean provider close.
            if pcm_pending and self._current() and self.coordinator._authorization_healthy:
                self.sequence += 1
                packet = {
                    'type':'audio_delta','stream_id':self.coordinator.room.stream_id,
                    'stream_epoch':self.stream_epoch,
                    'sequence':self.sequence,'language':self.target,
                    'sample_rate_hz':24000,'pcm16_base64':base64.b64encode(pcm_pending).decode('ascii'),
                    '_cached_at':time.monotonic(),
                    'relay_time_ms':int(time.time() * 1000),
                }
                self.recent.append(dict(packet))
                await self.coordinator.emit(self, packet)
        except (RoomAccessUnavailable, RoomAccessError):
            await self.coordinator.pause('translation_authorization_unavailable')
        except Exception:
            delay = self.coordinator.record_failure(self.key)
            await self.coordinator.notify({'type':'media_paused',
                'reason':'translation_reconnecting','retry_after_seconds':delay})
        finally:
            # Don't leave a failed provider handle in the singleflight map.
            self.stopping = True
            self.coordinator.drop_pipe(self)
            try:
                async with self._send_lock:
                    await self.meter.finish()
            except Exception:
                # Durable credit reaper repairs abandoned reservation.
                pass
            await self.provider.close(flush=False)

    async def finish(self):
        """Flush Gemini on MIC OFF without requiring an utterance boundary."""
        if self.stopping: return
        try:
            await self.provider.end_input()
            if self.reader is not None:
                await asyncio.wait_for(asyncio.shield(self.reader),timeout=7)
        except (Exception, asyncio.CancelledError):
            await self.stop()

    async def stop(self):
        self.stopping = True
        task = self.reader
        if task is not None and task is not asyncio.current_task():
            task.cancel()
            await asyncio.gather(task, return_exceptions=True)
        try:
            async with self._send_lock:
                await self.meter.finish()
        except Exception:
            pass
        await self.provider.close(flush=False)
        # Recovery audio is process-memory-only. Purge it as soon as an epoch
        # is no longer usable so translated speech cannot outlive the room.
        self.recent.clear()


class LiveCoordinator:
    def __init__(self, room: GroupMediaRoom, *, provider_factory: Callable | None = None):
        self.room = room
        self.provider_factory = provider_factory or create_live_provider
        self.metrics = LiveMetrics()
        self.pipes: dict[tuple[str,str], LanguagePipe] = {}
        self.failures: dict[tuple[str,str], int] = {}
        self.retry_after: dict[tuple[str,str], float] = {}
        # Remembers last permitted epoch even while MIC-OFF tail is draining;
        # an immediate MIC ON invalidates old partial audio from the same group.
        self.active_epochs: dict[tuple[str,str], str] = {}
        self._lock = asyncio.Lock()
        self._verify_lock = asyncio.Lock()
        self._verified_at = 0.0
        self._verification_task: asyncio.Task | None = None
        self._verification_start_lock = asyncio.Lock()
        self._authorization_healthy = True
        self._closed = False

    async def verify_current(self, *, force: bool = False):
        # Fast path avoids taking an asyncio lock for every 40 ms provider event.
        if not force and time.monotonic() - self._verified_at < 0.5:
            return
        async with self._verify_lock:
            if not force and time.monotonic() - self._verified_at < 0.5:
                return
            before = {uid:member.principal.target for uid,member
                      in self.room.members.items()}
            await self.room._check_group()
            for uid,member in tuple(self.room.members.items()):
                if uid in before and before[uid] != member.principal.target:
                    # Prevent queued old-language audio from leaking after
                    # a server-side target-language change.
                    while not member.out.empty():
                        member.out.get_nowait()
                    self._enqueue(member, {
                        'type':'language','target':member.principal.target})
            self._verified_at = time.monotonic()

    async def start_verification(self):
        if self._verification_task is not None:
            return
        async with self._verification_start_lock:
            if self._verification_task is not None:
                return
            # Perform one authoritative check before the first provider stream.
            await self.verify_current(force=True)
            self._authorization_healthy = True
            self._verification_task = asyncio.create_task(self._verification_loop())

    async def _verification_loop(self):
        while not self._closed:
            await asyncio.sleep(0.5)
            try:
                await self.verify_current(force=True)
                self._authorization_healthy = True
            except RoomAccessError:
                # A closed/expired room is terminal, not a transient outage.
                # Notify every socket immediately and stop all provider streams.
                self._authorization_healthy = False
                await end_live_room(self.room.room_id, reason='room_closed_or_revoked')
                return
            except Exception:
                # Fail closed for media while a membership/billing snapshot is
                # unavailable. The periodic task retries without blocking the
                # provider's receive loop on every small PCM packet.
                self._authorization_healthy = False
                await self.pause('translation_authorization_unavailable')

    async def get_pipe(self, speaker: Listener, target: str):
        key = (speaker.principal.user_id, target)
        async with self._lock:
            pipe = self.pipes.get(key)
            if pipe is not None and pipe._current():
                return pipe
            if time.monotonic() < self.retry_after.get(key, 0):
                raise StreamingProviderError('Translation provider temporarily reconnecting')
            if pipe is not None:
                await pipe.stop()
            candidate = LanguagePipe(self, speaker, target,
                self.provider_factory(speaker, target))
            # Singleflight lock holds through provider handshake; simultaneous
            # new English receivers can never create duplicate sessions.
            try:
                self.pipes[key] = await candidate.start()
            except Exception:
                self.record_failure(key)
                raise
            self.active_epochs[key] = candidate.stream_epoch
            return candidate

    def drop_pipe(self, pipe: LanguagePipe):
        if self.pipes.get(pipe.key) is pipe:
            del self.pipes[pipe.key]

    def record_failure(self, key: tuple[str,str]):
        attempts = min(self.failures.get(key,0)+1,5)
        self.failures[key] = attempts
        delay = min(30,2**attempts)
        self.retry_after[key] = time.monotonic()+delay
        self.metrics.provider_failures += 1
        return delay

    def record_success(self, key: tuple[str,str]):
        self.failures.pop(key,None)
        self.retry_after.pop(key,None)

    async def send_source(self, speaker: Listener, pcm: bytes):
        if self._closed or self.room.members.get(speaker.principal.user_id) is not speaker:
            raise RoomAccessError('Speaker no longer authorized')
        if self.room.mode == 'broadcast' and speaker.principal.role != 'host':
            raise RoomAccessError('Broadcast receiver microphone is disabled')
        await self.start_verification()
        if not self._authorization_healthy:
            raise RoomAccessUnavailable('Room authorization is temporarily unavailable')
        recipients = self.room._recipients(speaker)
        for target, members in recipients.items():
            if not members or target == speaker.principal.target and speaker.principal.role == 'receiver':
                # Same-language/no self-audio: people hear each other locally.
                continue
            if target == self.room.source and speaker.principal.role == 'host':
                continue
            try:
                pipe = await self.get_pipe(speaker, target)
            except StreamingProviderError:
                await self.notify({'type':'media_paused','reason':'target_language_not_supported'})
                continue
            await pipe.send(pcm)

    async def emit(self, pipe: LanguagePipe, payload: dict):
        if (not pipe._current() or
            self.active_epochs.get(pipe.key) != pipe.stream_epoch):
            return
        recipients = self.room._recipients(pipe.speaker).get(pipe.target, [])
        for member in tuple(recipients):
            if self.room.members.get(member.principal.user_id) is not member:
                continue
            if member.principal.role == 'receiver' and member.principal.target != pipe.target:
                continue
            self._enqueue(member, {k:v for k,v in payload.items() if not k.startswith('_')})
            self.metrics.fanout_packets += 1

    async def replay(self, member: Listener, stream_epoch: str, last_ack: int):
        if not stream_epoch or last_ack < 0:
            raise RoomAccessError('Invalid recovery cursor')
        now = time.monotonic()
        candidates = [pipe for pipe in self.pipes.values()
            if pipe.stream_epoch == stream_epoch and
               pipe.target == member.principal.target and pipe._current()]
        if len(candidates) != 1:
            self._enqueue(member, {'type':'replay_unavailable','reason':'epoch_expired'})
            return
        eligible = [cached for cached in tuple(candidates[0].recent)
            if cached.get('sequence', -1) > last_ack and
               now - cached.get('_cached_at', 0) <= RECOVERY_SECONDS]
        # Reconnect recovery is deliberately short: never queue seconds of stale
        # speech ahead of the live stream on a slow receiver.
        for cached in eligible[-RECOVERY_MAX_REPLAY_PACKETS:]:
            packet = {k:v for k,v in cached.items() if not k.startswith('_')}
            packet['replay'] = True
            self._enqueue(member, packet)
            self.metrics.replay_packets += 1
        replayed = min(len(eligible), RECOVERY_MAX_REPLAY_PACKETS)
        self._enqueue(member, {'type':'replay_complete','stream_epoch':stream_epoch,
            'last_ack':last_ack,'packets':replayed})

    def _enqueue(self, member: Listener, payload: dict):
        # Slow phone never stalls provider or healthy listeners. Keep the newest
        # real-time packet and expose any discarded queued packet in metrics.
        if member.out.full():
            try:
                member.out.get_nowait()
                self.metrics.receiver_queue_drops += 1
            except asyncio.QueueEmpty:
                pass
        member.out.put_nowait(payload)
        self.metrics.peak_receiver_queue_depth = max(
            self.metrics.peak_receiver_queue_depth, member.out.qsize())

    async def notify(self, payload: dict):
        for member in tuple(self.room.members.values()):
            self._enqueue(member, payload)

    async def pause(self, reason: str):
        await self.notify({'type': 'media_paused', 'reason': reason})

    async def stop_speaker(self, speaker: Listener, *, drain: bool = False):
        async with self._lock:
            to_stop = []
            for key, pipe in tuple(self.pipes.items()):
                if key[0] == speaker.principal.user_id:
                    self.pipes.pop(key, None)
                    to_stop.append(pipe)
        if drain:
            # Background graceful draining allows the MIC button to respond
            # without holding the websocket for the provider's last syllables.
            for pipe in to_stop:
                asyncio.create_task(pipe.finish())
        else:
            for pipe in to_stop:
                self.active_epochs.pop(pipe.key, None)
            await asyncio.gather(*(pipe.stop() for pipe in to_stop),return_exceptions=True)

    async def close(self):
        self._closed = True
        verifier, self._verification_task = self._verification_task, None
        if verifier is not None and verifier is not asyncio.current_task():
            verifier.cancel()
            await asyncio.gather(verifier, return_exceptions=True)
        async with self._lock:
            pipes = list(self.pipes.values())
            self.pipes.clear()
            self.active_epochs.clear()
            self.failures.clear()
            self.retry_after.clear()
            await asyncio.gather(*(pipe.stop() for pipe in pipes),return_exceptions=True)


# Keep relay grants process-local, as with the room and its stream ID.
# A grant never creates a listener, provider job, or reservation.
_RELAY_SECRET = secrets.token_bytes(32)
_RELAY_GRANT_SECONDS = 30


def _relay_allowed(principal: RoomPrincipal) -> bool:
    return (principal.role == 'receiver' and principal.mode == 'broadcast' and
            principal.relay_transport in ('wifi', 'hotspot'))


def _relay_grant(principal: RoomPrincipal, stream_id: str, now: float) -> dict:
    slot = int(now) // _RELAY_GRANT_SECONDS
    scope = f'{principal.room_id}/{stream_id}/{principal.target}/{slot}'
    key = hmac.digest(_RELAY_SECRET, scope.encode('utf-8'), hashlib.sha256)
    return {
        'type': 'relay_lease', 'stream_id': stream_id,
        'language': principal.target, 'slot': slot,
        'key': base64.b64encode(key).decode('ascii'), 'server_time_ms': int(now * 1000),
        'expires_in_ms': int(((slot + 1) * _RELAY_GRANT_SECONDS - now) * 1000),
    }


async def end_live_room(room_id: str, *, reason: str = 'host_ended') -> bool:
    """Broadcast a terminal room event, stop providers and close every socket."""
    async with COORDINATOR_LOCK:
        coordinator = COORDINATORS.get(room_id)
        room = coordinator.room if coordinator is not None else S2S_HUB.rooms.get(room_id)
    if room is None:
        return False
    members = tuple(room.members.values())
    if coordinator is not None:
        await coordinator.notify({'type': 'room_ended', 'reason': reason})
        await coordinator.close()
    else:
        for member in members:
            try:
                member.out.put_nowait({'type': 'room_ended', 'reason': reason})
            except asyncio.QueueFull:
                pass
    # Give the dedicated socket writers a chance to deliver room_ended before
    # closing the transports. The database close remains authoritative.
    await asyncio.sleep(0.08)
    for member in members:
        try:
            await member.connection.close(code=1000)
        except Exception:
            pass
    await S2S_HUB.end_room(room)
    async with COORDINATOR_LOCK:
        if COORDINATORS.get(room_id) is coordinator:
            COORDINATORS.pop(room_id, None)
    task = HOST_REJOIN_TASKS.pop(room_id, None)
    if task is not None and task is not asyncio.current_task():
        task.cancel()
    return True


async def _expire_host_rejoin(room: GroupMediaRoom, grace_seconds: int = 30):
    try:
        await asyncio.sleep(grace_seconds)
        if not room.owner_active:
            ended = await end_live_room(room.room_id, reason='host_rejoin_timeout')
            if not ended:
                # No receivers remained, so RoomHub may already have removed
                # the in-memory room. Still close the durable DB room on expiry.
                auth = RoomAuthorizer()
                try:
                    await auth.close_room(room.room_id)
                except RoomAccessUnavailable:
                    pass
                finally:
                    await auth.close()
    except asyncio.CancelledError:
        raise


async def live_group_socket(ws: WebSocket):
    """Authenticated room socket for incremental Gemini translations.

    Both Host and receivers join, but only Host (plus conversation receiver)
    sends mic audio. The gateway is a control+media prototype, NOT yet
    a verified local Wi-Fi/Bluetooth/relay media adapter.
    """
    await ws.accept()
    auth = RoomAuthorizer()
    member: Listener | None = None
    room: GroupMediaRoom | None = None
    coordinator: LiveCoordinator | None = None
    writer: asyncio.Task | None = None
    microphone = False
    last_relay_request = -100.0
    last_sequence = 0
    first_audio_at = time.monotonic()
    total_audio = 0
    session_verified_at = time.monotonic()
    try:
        join = await asyncio.wait_for(ws.receive_json(), timeout=10)
        if not isinstance(join, dict) or join.get('type') != 'join':
            raise RoomAccessError('Sign in and join a room first')
        principal = await auth.authorize(str(join.get('access_token', '')),
            str(join.get('room_id', '')), str(join.get('role', '')))
        provider_mode = configured_provider_mode()
        # Validate every language currently required by this room before the
        # client is told it is ready or allowed to turn on the microphone.
        targets = {principal.target}
        if principal.mode == 'conversation':
            targets.add(principal.source)
        try:
            for language in targets:
                validate_provider_credentials(language)
        except StreamingProviderError as exc:
            raise RoomAccessError(str(exc)) from exc
        member = Listener(principal, ws, str(join.get('access_token', '')))
        previous_room = S2S_HUB.rooms.get(principal.room_id)
        host_rejoining = (principal.role == 'host' and previous_room is not None
                          and not previous_room.owner_active)
        pending_rejoin = HOST_REJOIN_TASKS.get(principal.room_id) if principal.role == 'host' else None
        room = await S2S_HUB.join(principal, member,
            # LiveCoordinator owns the Gemini stream. RoomHub still requires
            # a segmented interface, but this fail-closed shell makes it
            # impossible for /room-live to call any legacy cloud provider.
            _UnusedSegmentedProcessor,
            CreditLedger(auth))
        if pending_rejoin is not None:
            if HOST_REJOIN_TASKS.get(principal.room_id) is pending_rejoin:
                HOST_REJOIN_TASKS.pop(principal.room_id, None)
            pending_rejoin.cancel()
        async with COORDINATOR_LOCK:
            coordinator = COORDINATORS.get(room.room_id)
            if coordinator is None or coordinator.room is not room:
                coordinator = LiveCoordinator(room)
                COORDINATORS[room.room_id] = coordinator
        if host_rejoining:
            await coordinator.notify({'type': 'host_resumed'})
        await ws.send_json({'type':'ready','mode':principal.mode,
            'source':principal.source,'target':principal.target,
            'stream_id':room.stream_id,'mic_allowed':
                principal.mode=='conversation' or principal.role=='host',
            'streaming_audio':True,'relay_protocol':int(_relay_allowed(principal)),'provider':f'wave-{provider_mode}-provider-router',
            'tamil_input_unverified': False,
        })
        async def write_packets():
            while True:
                await ws.send_json(await member.out.get())
        writer = asyncio.create_task(write_packets())
        async def verify_session(*, force: bool = False):
            nonlocal principal, session_verified_at
            if not force and time.monotonic() - session_verified_at < AUTH_REFRESH_SECONDS:
                return
            verified = await auth.authorize(member.token, principal.room_id,
                                            principal.role)
            if verified.user_id != principal.user_id:
                raise RoomAccessError('Account changed during room')
            principal = verified
            member.principal = verified
            session_verified_at = time.monotonic()

        while True:
            try:
                event = await asyncio.wait_for(
                    ws.receive_json(), timeout=IDLE_AUTH_CHECK_SECONDS)
            except asyncio.TimeoutError:
                # Expired/closed rooms and revoked memberships are enforced
                # even when a connected phone is silent and sends no events.
                await verify_session()
                await coordinator.verify_current()
                if room.members.get(member.principal.user_id) is not member:
                    raise RoomAccessError('Room membership was revoked')
                continue
            if not isinstance(event,dict):
                continue
            kind = event.get('type')
            if kind == 'relay_lease':
                if not _relay_allowed(principal):
                    continue
                now = time.monotonic()
                if now - last_relay_request < 5:
                    continue
                last_relay_request = now
                await verify_session(force=True)
                if not _relay_allowed(principal):
                    continue
                await coordinator.verify_current()
                if room.members.get(principal.user_id) is not member:
                    raise RoomAccessError('Room membership was revoked')
                coordinator._enqueue(
                    member, _relay_grant(principal, room.stream_id, time.time()),
                )
            elif kind == 'mic_start':
                await verify_session()
                if principal.mode == 'broadcast' and principal.role != 'host':
                    raise RoomAccessError('Broadcast receivers cannot transmit microphone audio')
                microphone = True
            elif kind == 'mic_stop':
                microphone = False
                await coordinator.stop_speaker(member, drain=True)
            elif kind == 'audio':
                if not microphone:
                    raise RoomAccessError('Microphone is OFF')
                seq = event.get('sequence')
                if type(seq) is not int or seq <= last_sequence:
                    raise RoomAccessError('Invalid microphone audio sequence')
                last_sequence = seq
                encoded = event.get('pcm16_base64')
                if (event.get('source_mode') != 'MIC' or not isinstance(encoded,str) or
                    len(encoded) > MAX_SOCKET_EVENT_BYTES):
                    raise RoomAccessError('Invalid microphone frame')
                try: pcm = base64.b64decode(encoded,validate=True)
                except (binascii.Error, ValueError) as e:
                    raise RoomAccessError('Invalid microphone frame') from e
                if not pcm or len(pcm) % 2 or len(pcm) > MAX_AUDIO_FRAME_BYTES:
                    raise RoomAccessError('Invalid 16kHz mono PCM16 frame')
                total_audio += len(pcm)
                if total_audio > (time.monotonic()-first_audio_at+3)*32000:
                    raise RoomAccessError('Microphone sample rate too high')
                try:
                    await coordinator.send_source(member, pcm)
                except (TranslationCreditsUnavailable, NoCredits):
                    await coordinator.notify({'type':'credit_paused','reason':'insufficient_credit'})
                    microphone = False
                    await coordinator.stop_speaker(member)
                except RoomAccessUnavailable:
                    await coordinator.pause('room_authorization_unavailable')
                except StreamingProviderError:
                    await coordinator.pause('gemini_stream_unavailable')
            elif kind == 'token_refresh':
                token = event.get('access_token')
                if not isinstance(token,str):raise RoomAccessError('Session refresh required')
                verified = await auth.authorize(token,principal.room_id,principal.role)
                if verified.user_id != principal.user_id:
                    raise RoomAccessError('Account changed during room')
                principal = verified
                member.principal, member.token = verified, token
                session_verified_at = time.monotonic()
            elif kind == 'language':
                if principal.role != 'receiver':
                    raise RoomAccessError('Only receivers select target language')
                verified = await auth.authorize(member.token,principal.room_id,principal.role)
                if verified.user_id != principal.user_id:
                    raise RoomAccessError('Room language authorization denied')
                room.update_language(member,verified.target)
                while not member.out.empty():
                    member.out.get_nowait()
                await ws.send_json({'type':'language','target':verified.target})
            elif kind == 'resume':
                epoch=event.get('stream_epoch')
                ack=event.get('last_ack')
                if not isinstance(epoch,str) or type(ack) is not int:
                    raise RoomAccessError('Invalid recovery request')
                await coordinator.replay(member,epoch,ack)
            elif kind == 'media_ack':
                # ACK is intentionally non-billable metadata. The bounded ring
                # remains time-based; future selective retransmit can use it.
                epoch=event.get('stream_epoch');ack=event.get('last_ack')
                if not isinstance(epoch,str) or type(ack) is not int or ack < 0:
                    raise RoomAccessError('Invalid media acknowledgement')
            elif kind == 'metrics_snapshot':
                if principal.role != 'host':
                    raise RoomAccessError('Host required for metrics')
                await ws.send_json({'type':'metrics_snapshot',
                    'metrics':coordinator.metrics.snapshot()})
            elif kind == 'credit_resume':
                if principal.role != 'host': raise RoomAccessError('Host required')
                if await room.billing.available_ms(room.host_id)>=1000:
                    await coordinator.notify({'type':'credit_available'})
                else:
                    await coordinator.notify({'type':'credit_paused'})
            elif kind == 'stop':
                break
            else:
                raise RoomAccessError('Unsupported translation control')
    except WebSocketDisconnect:
        pass
    except (RoomAccessError, asyncio.TimeoutError) as exc:
        try: await ws.send_json({'type':'error','message':str(exc)})
        except Exception: pass
    except Exception:
        try: await ws.send_json({'type':'media_paused','reason':'translation_service_unavailable'})
        except Exception: pass
    finally:
        if writer:
            writer.cancel()
            await asyncio.gather(writer,return_exceptions=True)
        if coordinator and member:
            if member.principal.role == 'host' and room is not None and not coordinator._closed:
                await coordinator.notify({'type': 'host_offline', 'rejoin_window_seconds': 30})
            await coordinator.stop_speaker(member)
        if room and member:
            was_host = member.principal.role == 'host'
            await S2S_HUB.leave(room,member)
            if was_host and coordinator is not None:
                previous = HOST_REJOIN_TASKS.pop(room.room_id, None)
                if previous is not None:
                    previous.cancel()
                HOST_REJOIN_TASKS[room.room_id] = asyncio.create_task(
                    _expire_host_rejoin(room, 30), name=f'wave-host-rejoin-{room.room_id}')
            if not room.members:
                async with COORDINATOR_LOCK:
                    if COORDINATORS.get(room.room_id) is coordinator:
                        COORDINATORS.pop(room.room_id,None)
                if coordinator:
                    await coordinator.close()
        await auth.close()
        try: await ws.close()
        except Exception: pass
