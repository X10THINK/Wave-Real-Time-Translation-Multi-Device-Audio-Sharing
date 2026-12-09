import asyncio
import unittest

from gateway.room_orchestrator import (
    Member,
    Room,
    RoomError,
    RoomOrchestrator,
    RoutedOutput,
    TransportState,
)


def member(user_id: str, language: str) -> Member:
    return Member(user_id, language, TransportState.ONLINE_DIRECT, True)


def setup_room() -> RoomOrchestrator:
    router = RoomOrchestrator(supported_targets={"en", "hi", "es"})
    router.create_room(Room("room-1", "host", "ta", 21))
    return router


def test_group_membership_and_language_change():
    router = setup_room()
    router.authorize_join("room-1", member("one", "en"))
    router.authorize_join("room-1", member("two", "en"))
    assert router.language_groups("room-1") == {"en": frozenset({"one", "two"})}
    router.change_language("room-1", "two", "hi")
    assert router.language_groups("room-1") == {
        "en": frozenset({"one"}), "hi": frozenset({"two"})
    }


def test_rejects_unauthorized_and_unsupported_members():
    router = setup_room()
    with unittest.TestCase().assertRaises(RoomError):
        router.authorize_join(
            "room-1", Member("bad", "en", TransportState.ONLINE_DIRECT, False)
        )
    with unittest.TestCase().assertRaises(RoomError):
        router.authorize_join("room-1", member("sinhala", "si"))


def test_one_translation_per_language_group_and_source_passthrough():
    router = setup_room()
    for index in range(3):
        router.authorize_join("room-1", member(f"en-{index}", "en"))
    for index in range(12):
        router.authorize_join("room-1", member(f"ta-{index}", "ta"))
    for index in range(4):
        router.authorize_join("room-1", member(f"hi-{index}", "hi"))
    translated = []
    delivered = []

    async def translate(language, audio, stream, segment, sequence, timestamp):
        translated.append(language)
        return RoutedOutput(
            "room-1", stream, segment, language, sequence, timestamp,
            f"caption-{language}", b"translated-" + language.encode(), False,
        )

    async def deliver(user_id, output):
        delivered.append((user_id, output.language, output.passthrough))

    count = asyncio.run(router.route_segment(
        room_id="room-1", stream_id="stream", segment_id="segment",
        sequence=1, timestamp_ms=1000, source_audio=b"source",
        source_caption="Tamil caption", translate=translate, deliver=deliver,
    ))
    assert count == 2
    assert sorted(translated) == ["en", "hi"]
    assert len(delivered) == 19
    assert sum(passthrough for _, language, passthrough in delivered if language == "ta") == 12


def test_only_host_closes_room_and_cleanup_blocks_new_work():
    router = setup_room()
    with unittest.TestCase().assertRaises(RoomError):
        router.close_room("room-1", "receiver")
    router.close_room("room-1", "host")
    with unittest.TestCase().assertRaises(RoomError):
        router.language_groups("room-1")


class RoomOrchestratorTests(unittest.TestCase):
    def test_group_membership_and_language_change(self):
        test_group_membership_and_language_change()

    def test_rejects_unauthorized_and_unsupported_members(self):
        test_rejects_unauthorized_and_unsupported_members()

    def test_one_translation_per_language_group_and_source_passthrough(self):
        test_one_translation_per_language_group_and_source_passthrough()

    def test_only_host_closes_room_and_cleanup_blocks_new_work(self):
        test_only_host_closes_room_and_cleanup_blocks_new_work()


if __name__ == "__main__":
    unittest.main()
