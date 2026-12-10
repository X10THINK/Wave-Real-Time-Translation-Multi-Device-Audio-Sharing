import asyncio

import pytest

from gateway.room_live_s2s import StreamCreditMeter


class FakeLedger:
    def __init__(self, reserve_delay=0.0, settle_delay=0.0):
        self.reserve_delay = reserve_delay
        self.settle_delay = settle_delay
        self.reservations = []
        self.settlements = []

    async def reserve(self, host_id, key, ms):
        if self.reserve_delay:
            await asyncio.sleep(self.reserve_delay)
        self.reservations.append((host_id, key, ms))
        return True

    async def _rpc(self, name, payload):
        if self.settle_delay:
            await asyncio.sleep(self.settle_delay)
        assert name == "wave_settle_live_translation_credit"
        self.settlements.append(payload)
        return {"settled": True}


class FakeProvider:
    def __init__(self):
        self.sent = []

    async def send_audio(self, pcm):
        self.sent.append(bytes(pcm))


@pytest.mark.asyncio
async def test_credit_meter_prefetches_next_reservation_before_current_block_ends():
    ledger = FakeLedger(reserve_delay=0.01, settle_delay=0.05)
    provider = FakeProvider()
    meter = StreamCreditMeter(ledger, "host", "room-stream")

    # Two 250 ms writes cross the half-second prefetch threshold.
    await meter.forward(b"\x01\x00" * 4000, provider)
    await meter.forward(b"\x01\x00" * 4000, provider)
    await asyncio.sleep(0.02)
    assert len(ledger.reservations) == 2

    # Consume the rest of the first 1s reservation. The already-prefetched
    # second reservation is promoted without a new reserve RPC at the boundary.
    await meter.forward(b"\x01\x00" * 8000, provider)
    assert len(ledger.reservations) == 2
    assert meter.current is not None
    assert meter.current["used_bytes"] == 0

    await meter.finish()
    assert len(ledger.settlements) == 2
    assert sorted(item["p_processed_ms"] for item in ledger.settlements) == [0, 1000]
    assert sum(len(chunk) for chunk in provider.sent) == 32_000


@pytest.mark.asyncio
async def test_credit_meter_settles_partial_and_unused_prefetch_on_mic_off():
    ledger = FakeLedger()
    provider = FakeProvider()
    meter = StreamCreditMeter(ledger, "host", "partial-stream")

    await meter.forward(b"\x02\x00" * 8000, provider)  # 500 ms
    await asyncio.sleep(0)
    assert len(ledger.reservations) == 2
    await meter.finish()

    assert sorted(item["p_processed_ms"] for item in ledger.settlements) == [0, 500]


@pytest.mark.asyncio
async def test_credit_meter_does_not_charge_audio_that_provider_did_not_accept():
    class FailingProvider:
        async def send_audio(self, _pcm):
            raise RuntimeError("provider unavailable")

    ledger = FakeLedger()
    meter = StreamCreditMeter(ledger, "host", "failed-stream")
    with pytest.raises(RuntimeError):
        await meter.forward(b"\x03\x00" * 1600, FailingProvider())
    await meter.finish()
    assert ledger.settlements[0]["p_processed_ms"] == 0

@pytest.mark.asyncio
async def test_receiver_queue_drop_is_exposed_in_live_metrics():
    from types import SimpleNamespace
    from gateway.room_live_s2s import LiveCoordinator, LiveMetrics

    coordinator = object.__new__(LiveCoordinator)
    coordinator.metrics = LiveMetrics()
    member = SimpleNamespace(out=asyncio.Queue(maxsize=2))
    coordinator._enqueue(member, {"type": "audio_delta", "sequence": 1})
    coordinator._enqueue(member, {"type": "audio_delta", "sequence": 2})
    coordinator._enqueue(member, {"type": "audio_delta", "sequence": 3})

    assert coordinator.metrics.receiver_queue_drops == 1
    assert coordinator.metrics.peak_receiver_queue_depth == 2
    assert [member.out.get_nowait()["sequence"] for _ in range(2)] == [2, 3]
