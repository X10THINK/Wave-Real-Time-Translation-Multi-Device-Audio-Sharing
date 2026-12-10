"""Build 31 room-close/rejoin regression tests; no live Supabase or provider calls."""
import asyncio
import json
import httpx
import pytest

from gateway.group_media import RoomAuthorizer, RoomHub, GroupMediaRoom, Listener, RoomPrincipal
from gateway.room_live_s2s import end_live_room


class Link:
    def __init__(self):
        self.closed = False
    async def close(self, **_):
        self.closed = True


class Ledger:
    async def reserve(self, *_): return True
    async def settle(self, *_): return None


class Processor:
    async def close(self): self.closed = True
    def __init__(self): self.closed = False


@pytest.mark.asyncio
async def test_room_authorizer_close_is_idempotent_and_only_targets_active_room(monkeypatch):
    monkeypatch.setenv("SUPABASE_URL", "https://example.supabase.co")
    monkeypatch.setenv("SUPABASE_PUBLISHABLE_KEY", "public")
    monkeypatch.setenv("SUPABASE_SERVICE_ROLE_KEY", "private")
    requests = []
    def handler(request):
        requests.append(request)
        return httpx.Response(204)
    client = httpx.AsyncClient(transport=httpx.MockTransport(handler))
    auth = RoomAuthorizer(client)
    try:
        await auth.close_room("WAVE1234")
    finally:
        await client.aclose()
    assert len(requests) == 1
    assert requests[0].method == "PATCH"
    assert requests[0].url.params.get("room_id") == "eq.WAVE1234"
    assert requests[0].url.params.get("status") == "eq.active"
    payload = json.loads(requests[0].content)
    assert payload["status"] == "closed"
    assert payload["ended_at"]


@pytest.mark.asyncio
async def test_room_hub_end_removes_room_members_and_closes_provider(monkeypatch):
    hub = RoomHub()
    processor = Processor()
    room = GroupMediaRoom("WAVE1234", "host", "broadcast", "ta", 8, processor, Ledger())
    host = Listener(RoomPrincipal("host", "host", "host", "WAVE1234", "broadcast", "ta", "ta", 8), Link())
    receiver = Listener(RoomPrincipal("rx", "host", "receiver", "WAVE1234", "broadcast", "ta", "en", 8), Link())
    room.subscribe(host); room.subscribe(receiver)
    hub.rooms[room.room_id] = room
    members = await hub.end_room(room)
    assert {m.principal.user_id for m in members} == {"host", "rx"}
    assert room.room_id not in hub.rooms
    assert room.members == {}
    assert room.owner_active is False
    assert processor.closed is True


@pytest.mark.asyncio
async def test_end_live_room_notifies_and_closes_every_connected_socket(monkeypatch):
    import gateway.room_live_s2s as live

    class Connection:
        def __init__(self): self.closed = False
        async def close(self, **_): self.closed = True

    class Member:
        def __init__(self):
            self.connection = Connection()
            self.out = asyncio.Queue(maxsize=8)

    member = Member()
    room = type("Room", (), {"room_id": "WAVE1234", "members": {"rx": member}})()
    class Coordinator:
        def __init__(self): self.room = room; self.messages = []; self.closed = False
        async def notify(self, packet): self.messages.append(packet)
        async def close(self): self.closed = True
    coordinator = Coordinator()
    class Hub:
        async def end_room(self, target):
            assert target is room
            return (member,)
    monkeypatch.setattr(live, "S2S_HUB", Hub())
    monkeypatch.setattr(live, "COORDINATORS", {"WAVE1234": coordinator})
    monkeypatch.setattr(live, "HOST_REJOIN_TASKS", {})
    ended = await end_live_room("WAVE1234", reason="host_ended")
    assert ended is True
    assert coordinator.messages == [{"type": "room_ended", "reason": "host_ended"}]
    assert coordinator.closed is True
    assert member.connection.closed is True
    assert "WAVE1234" not in live.COORDINATORS

@pytest.mark.asyncio
async def test_receiver_rejoin_is_blocked_while_host_is_offline(monkeypatch):
    from datetime import datetime, timedelta, timezone
    from gateway.group_media import RoomAccessError
    monkeypatch.setenv("SUPABASE_URL", "https://example.supabase.co")
    monkeypatch.setenv("SUPABASE_PUBLISHABLE_KEY", "public")
    monkeypatch.setenv("SUPABASE_SERVICE_ROLE_KEY", "private")
    async def handler(request):
        if request.url.path.endswith("/auth/v1/user"):
            return httpx.Response(200, json={"id": "receiver-1", "is_anonymous": False})
        if request.url.path.endswith("/rest/v1/translation_rooms"):
            return httpx.Response(200, json=[{
                "room_id": "WAVE1234", "owner_user_id": "host-1", "status": "active",
                "expires_at": (datetime.now(timezone.utc)+timedelta(hours=1)).isoformat(),
                "host_offline_until": (datetime.now(timezone.utc)+timedelta(seconds=20)).isoformat(),
                "max_participants": 8, "source_language": "ta", "room_mode": "broadcast",
                "relay_transport": "wifi",
            }])
        raise AssertionError(f"unexpected request {request.url}")
    client = httpx.AsyncClient(transport=httpx.MockTransport(handler))
    auth = RoomAuthorizer(client)
    try:
        with pytest.raises(RoomAccessError, match="temporarily offline"):
            await auth.authorize("jwt", "WAVE1234", "receiver")
    finally:
        await client.aclose()


@pytest.mark.asyncio
async def test_host_can_rejoin_before_grace_deadline(monkeypatch):
    from datetime import datetime, timedelta, timezone
    monkeypatch.setenv("SUPABASE_URL", "https://example.supabase.co")
    monkeypatch.setenv("SUPABASE_PUBLISHABLE_KEY", "public")
    monkeypatch.setenv("SUPABASE_SERVICE_ROLE_KEY", "private")
    async def handler(request):
        if request.url.path.endswith("/auth/v1/user"):
            return httpx.Response(200, json={"id": "host-1", "is_anonymous": False})
        if request.url.path.endswith("/rest/v1/translation_rooms"):
            return httpx.Response(200, json=[{
                "room_id": "WAVE1234", "owner_user_id": "host-1", "status": "active",
                "expires_at": (datetime.now(timezone.utc)+timedelta(hours=1)).isoformat(),
                "host_offline_until": (datetime.now(timezone.utc)+timedelta(seconds=20)).isoformat(),
                "max_participants": 8, "source_language": "ta", "room_mode": "broadcast",
                "relay_transport": "wifi",
            }])
        if request.url.path.endswith("/rest/v1/room_memberships"):
            return httpx.Response(200, json=[{
                "member_role": "host", "target_language": "ta", "approved": True,
                "connection_state": "reconnecting",
            }])
        raise AssertionError(f"unexpected request {request.url}")
    client = httpx.AsyncClient(transport=httpx.MockTransport(handler))
    auth = RoomAuthorizer(client)
    try:
        principal = await auth.authorize("jwt", "WAVE1234", "host")
        assert principal.role == "host"
        assert principal.user_id == "host-1"
    finally:
        await client.aclose()


@pytest.mark.asyncio
async def test_host_rejoin_is_rejected_after_grace_deadline(monkeypatch):
    from datetime import datetime, timedelta, timezone
    from gateway.group_media import RoomAccessError
    monkeypatch.setenv("SUPABASE_URL", "https://example.supabase.co")
    monkeypatch.setenv("SUPABASE_PUBLISHABLE_KEY", "public")
    monkeypatch.setenv("SUPABASE_SERVICE_ROLE_KEY", "private")
    async def handler(request):
        if request.url.path.endswith("/auth/v1/user"):
            return httpx.Response(200, json={"id": "host-1", "is_anonymous": False})
        if request.url.path.endswith("/rest/v1/translation_rooms"):
            return httpx.Response(200, json=[{
                "room_id": "WAVE1234", "owner_user_id": "host-1", "status": "active",
                "expires_at": (datetime.now(timezone.utc)+timedelta(hours=1)).isoformat(),
                "host_offline_until": (datetime.now(timezone.utc)-timedelta(seconds=1)).isoformat(),
                "max_participants": 8, "source_language": "ta", "room_mode": "broadcast",
                "relay_transport": "wifi",
            }])
        raise AssertionError(f"unexpected request {request.url}")
    client = httpx.AsyncClient(transport=httpx.MockTransport(handler))
    auth = RoomAuthorizer(client)
    try:
        with pytest.raises(RoomAccessError, match="rejoin window expired"):
            await auth.authorize("jwt", "WAVE1234", "host")
    finally:
        await client.aclose()
