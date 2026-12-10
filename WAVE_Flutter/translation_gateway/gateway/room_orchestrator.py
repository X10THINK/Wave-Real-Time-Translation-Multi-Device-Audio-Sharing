"""Authorized one-source, many-language room routing.

This module is transport-neutral. It owns membership and ensures one processing
pipeline per active target language, never one pipeline per receiver. It does
not persist audio and does not contain provider credentials.
"""
from __future__ import annotations

import asyncio
from collections import defaultdict
from dataclasses import dataclass, field
from enum import StrEnum
from typing import Awaitable, Callable


class RoomError(ValueError):
    pass


class TransportState(StrEnum):
    ONLINE_DIRECT = "ONLINE_DIRECT"
    ONLINE_RELAY = "ONLINE_RELAY"
    OFFLINE_PEER = "OFFLINE_PEER"
    CONNECTING = "CONNECTING"
    RECONNECTING = "RECONNECTING"
    DISCONNECTED = "DISCONNECTED"


@dataclass(slots=True)
class Member:
    user_id: str
    target_language: str
    transport: TransportState
    authorized: bool = False


@dataclass(slots=True)
class Room:
    room_id: str
    host_user_id: str
    source_language: str
    capacity: int
    live: bool = True
    members: dict[str, Member] = field(default_factory=dict)


@dataclass(frozen=True, slots=True)
class RoutedOutput:
    room_id: str
    stream_id: str
    segment_id: str
    language: str
    sequence: int
    timestamp_ms: int
    caption: str
    audio: bytes
    passthrough: bool


Pipeline = Callable[[str, bytes, str, str, int, int], Awaitable[RoutedOutput]]
Deliver = Callable[[str, RoutedOutput], Awaitable[None]]


class RoomOrchestrator:
    """Concurrency-safe language grouping and fan-out."""

    def __init__(self, *, supported_targets: set[str]) -> None:
        self._targets = frozenset(supported_targets)
        self._rooms: dict[str, Room] = {}
        self._locks: defaultdict[str, asyncio.Lock] = defaultdict(asyncio.Lock)

    def create_room(self, room: Room) -> None:
        if not room.room_id or not room.host_user_id or room.capacity not in range(2, 101):
            raise RoomError("Invalid room")
        if room.room_id in self._rooms:
            raise RoomError("Room already exists")
        room.members[room.host_user_id] = Member(
            room.host_user_id,
            room.source_language,
            TransportState.ONLINE_DIRECT,
            True,
        )
        self._rooms[room.room_id] = room

    def authorize_join(self, room_id: str, member: Member) -> None:
        room = self._require_live(room_id)
        if not member.authorized:
            raise RoomError("Membership authorization required")
        if len(room.members) >= room.capacity and member.user_id not in room.members:
            raise RoomError("Room is full")
        if member.target_language != room.source_language and member.target_language not in self._targets:
            raise RoomError("Unsupported target language")
        room.members[member.user_id] = member

    def change_language(self, room_id: str, user_id: str, language: str) -> None:
        room = self._require_live(room_id)
        member = room.members.get(user_id)
        if member is None or not member.authorized or user_id == room.host_user_id:
            raise RoomError("Authorized receiver required")
        if language != room.source_language and language not in self._targets:
            raise RoomError("Unsupported target language")
        member.target_language = language

    def language_groups(self, room_id: str) -> dict[str, frozenset[str]]:
        room = self._require_live(room_id)
        groups: defaultdict[str, set[str]] = defaultdict(set)
        for user_id, member in room.members.items():
            if user_id != room.host_user_id and member.authorized:
                groups[member.target_language].add(user_id)
        return {language: frozenset(ids) for language, ids in groups.items()}

    async def route_segment(
        self,
        *,
        room_id: str,
        stream_id: str,
        segment_id: str,
        sequence: int,
        timestamp_ms: int,
        source_audio: bytes,
        source_caption: str,
        translate: Pipeline,
        deliver: Deliver,
    ) -> int:
        if sequence < 1 or not source_audio or len(source_audio) > 2_000_000:
            raise RoomError("Invalid source segment")
        async with self._locks[room_id]:
            room = self._require_live(room_id)
            groups = self.language_groups(room_id)
            outputs: dict[str, RoutedOutput] = {}
            for language in groups:
                if language == room.source_language:
                    outputs[language] = RoutedOutput(
                        room_id, stream_id, segment_id, language, sequence,
                        timestamp_ms, source_caption, source_audio, True,
                    )
                else:
                    outputs[language] = await translate(
                        language, source_audio, stream_id, segment_id,
                        sequence, timestamp_ms,
                    )
            await asyncio.gather(*(
                deliver(user_id, outputs[language])
                for language, user_ids in groups.items()
                for user_id in user_ids
            ))
            return sum(language != room.source_language for language in groups)

    def close_room(self, room_id: str, requesting_user_id: str) -> None:
        room = self._require_live(room_id)
        if requesting_user_id != room.host_user_id:
            raise RoomError("Only the host can close the room")
        room.live = False
        room.members.clear()

    def _require_live(self, room_id: str) -> Room:
        room = self._rooms.get(room_id)
        if room is None or not room.live:
            raise RoomError("Room is unavailable")
        return room
