# WAVE APK Fix Scope & Smart Relay — Codex Implementation Handoff

**Source:** `reference/WAVE_APK_Fix_Scope_and_Smart_Relay_Architecture_Review.pdf` (07 Dec 2026, V1.0)  
**Baseline:** Build 27 source ZIP supplied for this task  
**Status:** Approved scope / implementation and APK validation pending

This handoff preserves the uploaded engineering review's terminology and scope. It does not claim that these fixes or Smart Relay are already implemented.

## 1. Decision

Add Automatic Smart Relay to Live Translation. Direct cloud delivery remains the primary path. Reuse compatible Audio Share engine components only when local fallback is needed.

## 2. Scope register

| ID | Work | Classification / observed state |
|---|---|---|
| FIX-001 | Bluetooth Audio Share | Existing defect: 1 receiver clear; 2 intermittently stop/reconnect; 3 major issues; target 4 |
| FIX-002 | Wi-Fi Audio Share | Existing defect: music works; video buffering/audio breakup, session degradation and slow reconnect; target 10 |
| FIX-003 | Hotspot Audio Share | Optimization: generally works; optimize and reduce external Bluetooth output delay; preserve current capacity |
| FIX-004 | Live Translation join | Existing blocker: QR action does not work correctly; Stop/QR actions cross-trigger; dismissing QR ends the room |
| ARCH-001 | Automatic Smart Relay | New approved enhancement: on-demand local translation fallback, approved in principle on 07 Dec |

The uploaded review says the APK observations are user-reported. The exact APK build, root causes, deployed gateway and runtime model were not independently verified in that review.

## 3. FIX-001 — Bluetooth Audio Share

- Preserve measured single-receiver quality while qualifying 1, 2, 3 and 4 simultaneous receivers.
- Preserve music and video; improve built-in video lip-sync without degrading the one-receiver path.
- Reduce extra delay from external Bluetooth headphones, earbuds and speakers.
- Distinguish transport latency from device-specific output-route latency.
- Maintain playback with Wi-Fi, hotspot and external Bluetooth also active wherever Android/device radio concurrency permits.
- Detect unsupported radio combinations clearly.
- Prevent repeated reconnect loops, interruptions and accumulating playback backlog.
- Do not introduce Bluetooth multi-hop relay.

Acceptance evidence: four-receiver music/video tests, comparison with the one-receiver baseline, reconnect duration, dropouts, lip-sync error and external Bluetooth route latency.

## 4. FIX-002 — Wi-Fi Audio Share

- Preserve music as the current reference baseline.
- Stabilize video and audio; prevent intermittent playback breakup.
- Isolate video-source failures so they do not corrupt the rest of the session.
- Detect link failure and recover automatically where possible.
- Qualify host + up to 10 receivers on compatible public/private/local Wi-Fi.
- Do not promise every public Wi-Fi network: client isolation, captive portals and firewall rules may block peer-to-peer traffic.
- Test 1, 2, 3, 5 and 10 receivers, music/video transitions, external Bluetooth output and a 30-minute soak.

## 5. FIX-003 — Hotspot Audio Share

- Treat hotspot as generally working, not as a new capacity feature.
- Optimize existing playback, continuity and external Bluetooth output latency.
- Preserve current capacity and UI.
- The review records 8 as a prior design target, but requires verification against the current source/device configuration before treating it as a confirmed limit.

## 6. FIX-004 — Live Translation joining blocker

Observed:
- Tapping QR has no visible action.
- Tapping Stop Session opens the previously requested QR card.
- Closing/dismissing the QR card after scanning terminates the session.
- Screenshot evidence shows room `WAVE9646`, Wi-Fi, two-way Tamil/English, Connecting, Gateway disconnected and processed minutes unavailable.
- Translation audio quality, accuracy, latency and internal flow were not yet tested in that APK.

Required:
- QR opens only from its own action.
- Dismissing QR does not end the room.
- Stop Session invokes only the authorized session-termination flow.
- Receiver scan/join, existing authentication/Host approval and connected state work.
- Repeated QR open/close is safe.
- Investigate action handlers/modal navigation lifecycle separately from gateway/auth configuration.
- After joining works, separately verify gateway connectivity, processed-minutes retrieval, microphone consent, translated audio and captions.
- Do not assume the QR defect caused the gateway disconnect.

## 7. ARCH-001 — Automatic Smart Relay for Live Translation

### Primary/fallback behavior

- Direct cloud delivery remains the default and primary path.
- Relay activates only when sustained cloud delivery failure is detected.
- Relay is a local fallback inside the same authorized translation room; no new room and no mandatory QR scan.
- Initial transport scope is Wi-Fi / Hotspot local forwarding only. No Bluetooth multi-hop.
- If no permitted compatible local path exists, report relay unavailable; do not silently enable radios.

### Eligible peer and stream scope

- Same room, same target language, same source stream/epoch only.
- Select a healthy authorized same-room peer using local reachability, stream freshness, relay load and battery conditions.
- Re-evaluate after language switch.
- One hop only.
- Forward the existing authorized translated audio and captions; do not recapture speaker output or start a second AI job.
- Branch incoming translated packets before speaker playback into local playback and a bounded forwarding queue.
- Reuse compatible Audio Share transport, splitting, buffering and recovery components through an isolated translation adapter.

### Packet integrity and recovery

- Carry stream ID, sequence, timestamps and epoch.
- Deduplicate; reject stale packets; prevent loops.
- Preserve receiver's own playback priority.
- Use health-based peer selection, bounded retries, hysteresis and stable return to direct cloud delivery.
- Reconcile direct and relay streams without duplicate or backward playback.
- Disable/drop forwarding under overload.
- Donor departure triggers reselection; unhealthy or low-battery peers must be released.
- If no peer qualifies, show degraded/unavailable status.

### Security, consent and billing

- Preserve existing Host approval, login, consent, room membership and access controls.
- Authenticated membership and scoped encrypted forwarding.
- Short-lived authorization with expiry/revocation.
- No API keys on peers and no offline-auth bypass.
- Forward existing generated output only: no extra model request and no duplicate wallet charge for identical forwarded output.
- Server-side metering and idempotent settlement.
- Credits exhausted: pause paid translation but keep the room active.
- Initial scope is downlink fallback. Offline receiver microphone uplink is a separate path requiring consent, authorization and validation.
- If all internet processing paths are unavailable, do not claim fresh cloud translation is possible; already-authorized local forwarding may continue only while authorization remains valid.

### Isolation

- No unrelated UI/UX, WAVE Calls or Audio Share behavior changes.
- Preserve the existing Audio Share engine; add an isolated translation adapter, not a second full engine.
- Background relay respects existing permissions and session lifecycle.

## 8. Proposed measurable targets — not measured results

The uploaded review proposes:
- Aim for incremental steady-state relay delay P95 ≤ 50 ms.
- Proposed release ceiling P95 ≤ 100 ms under good local conditions.
- Measure cloud-to-relay failover gap separately.
- Direct playback must show no material regression against the G0 baseline.
- No duplicate charges or unauthorized playback.

These are proposed acceptance criteria, not measured results.

## 9. Dependency-ordered release gates

| Gate | Required evidence |
|---|---|
| G0 / Baseline | Exact source ZIP, APK build ID/hash, deployed gateway route/model, billing config, device/network matrix and logs |
| G1 / Join blocker | QR and Stop independent; QR dismiss safe; valid join and gateway/usage state verified |
| G2 / Audio stability | Bluetooth 1–4, Wi-Fi 1–10, hotspot current limit; music/video transitions, reconnect, external BT and 30-minute soak |
| G3 / Direct translation | One-to-one and one-to-many; Tamil/English/Sinhala where supported; voice/captions, processed usage and credit exhaustion |
| G4 / Relay | Five-receiver scenario; weak/no data, no local link, donor exit, language change, recovery and duplicate prevention; no extra model jobs/charges |
| G5 / Regression | Direct-only, donor and relayed devices; Audio Share, Calls, background, battery/CPU, authorization and session cleanup |

## 10. Implementation rules for Codex

1. Inspect Build 27's actual source paths and existing engine before editing. The PDF's root causes are hypotheses until confirmed.
2. Produce a file-level plan and identify the exact existing implementation for each acceptance item.
3. Keep the Audio Share and WAVE Calls engines unchanged unless a specific defect is proven and the user authorizes the change.
4. Implement translation Smart Relay as an isolated adapter and policy; do not replace direct cloud delivery.
5. Do not add Bluetooth multi-hop relay.
6. Do not change billing, authorization or provider calls to make tests pass.
7. Add unit/integration tests for policy eligibility, sequence/epoch deduplication, stale packet rejection, one-hop loop prevention, donor departure, language changes, failover/recovery and queue overload.
8. Do not mark physical acceptance gates PASS without real-device evidence.
9. Report implemented, not implemented, blocked and unverified items separately.
