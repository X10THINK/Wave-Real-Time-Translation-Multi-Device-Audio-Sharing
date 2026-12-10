# WAVE 6.3.7+21 — Bluetooth Direct-Only Adaptive Audio V2

**Implementation baseline:** `WAVE_6.3.7+21_Dual_Audio_Engine_Merged_2026-12-03(1).zip`  
**Approved decisions:** logical engine separation; four direct receivers; automatic migration; Bluetooth relay removed; WAVE Calls preserved.

## 1. Implemented architecture

- One Bluetooth Host session owner and one shared AudioPipeline capture source.
- Four Host-owned RFCOMM listener slots; Receivers are dial-only and connect to the selected Host.
- One independent `DirectPeerOutbox` and socket reader/writer pair per direct Receiver.
- Logical Group A/B metadata managed by `DirectGroupManager`; these are not separate radios or duplicate audio engines.
- Three verified Receivers start in Group A. The fourth is admitted to Group B (3+1). Once the new peer has been connected for at least 2.5 seconds, has sent a direct clock-sync request, has a measured RTT, has no recent audio drops and has a shallow queue, one low-risk Group A peer is logically reassigned to B (2+2). No Bluetooth socket is closed or reconnected.
- The Host encodes each PCM frame once, then creates per-peer packets carrying each Receiver's own playout delay.

## 2. Latency and buffering changes

| Area | Previous source | V2 source |
|---|---:|---:|
| Host per-peer regular queue | 12 items | 8 items |
| Maximum queued audio age | 320 ms | 200 ms |
| Receiver jitter/reorder map | 40 frames | 24 frames for Bluetooth |
| Initial Bluetooth playout target | 420 ms | 300 ms |
| Adaptive lower target | 360 ms or 460 ms based only on Wi-Fi radio state | 220 ms minimum, RTT-derived floor up to 320 ms |
| Join protection grace | 45 seconds | 8 seconds |
| Heartbeat idle timeout | 35 seconds | 15 seconds |
| Writer stall timeout | 25 seconds | 12 seconds |
| Reconnect base | 4 seconds | 2 seconds, bounded exponential backoff |

- Per-peer adaptation uses that peer's RTT, new audio drops and queue depth. Merely having Wi-Fi enabled no longer forces every Bluetooth Receiver to a 460 ms target.
- AudioTrack writes now loop over short positive writes, count partial writes, surface zero/negative write failures, and expose diagnostics.
- A failed Receiver AudioTrack can be recreated by a bounded recovery path (up to three automatic attempts per session).
- Stale audio is discarded rather than played after a long RFCOMM stall.
- Opus remains optional and disabled by default. No unverified codec is forced on devices.

These are source-level policy changes, not measured latency guarantees. Physical-device tests are required to determine the real improvement.

## 3. Bluetooth relay removal

Removed from Bluetooth Audio Share:

- Receiver-side RFCOMM server listeners.
- Receiver child admission and receiver-as-parent connections.
- Audio forwarding, clock-sync forwarding and remote-control forwarding.
- Hop-based Bluetooth routing.
- Relay invitation secret/address native methods.
- Relay QR generation and Relay QR invitation UI.
- Relay-specific state fields and relay outbox/policy names.

The shared `MeshProtocol` still carries a hop field because `LanEngine` uses that protocol for its existing LAN topology. Bluetooth `MeshEngine` now rejects every non-zero hop value and never forwards a received audio, sync or control packet. This preserves the existing Wi-Fi/Hotspot wire behavior.

## 4. Protected scope

- `LanEngine.kt`, `LanRuntime.kt`, LAN quality/timeline policies and Wi-Fi/Hotspot UI limits are unchanged.
- WAVE Calls playback, queue, PCM helper, call Flutter feature, gateway and translated-audio channels are unchanged.
- `MainActivity.kt` has a narrow edit only to remove the obsolete Bluetooth relay method-channel endpoints; Call-specific channel implementations are retained.

## 5. Added diagnostics

Native Audio Share state now exposes:

- `directOnly`, `directCapacity`, `configuredCapacity`
- `groupAReceivers`, `groupBReceivers`, `groupAssignments`
- Per-peer `groupId`, `playoutDelayMs`, `clockSyncSeen`, `rttMs`, queue depth and audio drops
- AudioTrack partial-write count, write-error count, last write error, playback state and recovery attempts

## 6. Verification

Source and pure-JVM tests completed in this environment:

- DirectPeerPolicy / DirectPeerOutbox tests — PASS
- DirectGroupManager 3+1 → 2+2 tests — PASS
- AdaptivePlayoutPolicy tests — PASS
- Shared MeshProtocol framing/clock/dedup test — PASS
- Direct-only source audit — 21 checks PASS

Not run in this environment:

- Flutter `pub get`, `analyze` and Flutter tests (Flutter/Dart SDK not available on PATH)
- Android Gradle build/APK (Android SDK and `android.jar` unavailable)
- Physical Android Bluetooth tests, four-phone load tests, real RTT/underrun/latency measurements

Therefore the source implementation is prepared, but no claim is made that the APK has been built or that physical latency/buffering improvements have been measured.

## 7. Physical test acceptance

1. One Host + 1, 2, 3 and 4 direct Receivers.
2. Verify fourth join produces 3+1 first, then stable 2+2 without socket reconnection.
3. Run microphone and Media3 music/video for at least 10 minutes.
4. Join/disconnect/rejoin Receiver 4 while Receivers 1–3 play.
5. Record per-peer RTT, queue depth, audio drops, playout delay, AudioTrack underruns and write errors.
6. Verify Host/Receiver backgrounding, screen lock and Bluetooth radio off/on recovery.
7. Regression-test Wi-Fi, Hotspot and WAVE Calls separately.
