# Codex Master Prompt — WAVE Build 27 Final Validation & APK Fix Scope

You are working from the exact WAVE 6.3.7+27 source in this archive. Treat it as the baseline. Read these files before editing:

1. `docs/FINAL_PACKAGE_MANIFEST.md`
2. `docs/ANDROID_12_PLUS_SPLASH_REVIEW.md`
3. `docs/BUILD27_REAL_DEVICE_AUDIO_SYNC_TEST_PLAN.md`
4. `docs/WAVE_APK_FIX_AND_SMART_RELAY_CODEX_HANDOFF.md`
5. `docs/reference/WAVE_APK_Fix_Scope_and_Smart_Relay_Architecture_Review.pdf`
6. `docs/WAVE_BUILD27_AUDIO_SHARE_SYNC_IMPLEMENTATION_REPORT.md`
7. `docs/WAVE_BUILD27_AUDIO_SHARE_TEST_RESULTS.md`

## Non-negotiable rules

- Do not replace the existing Audio Share or WAVE Calls engines with a new engine.
- Preserve the current one-receiver Audio Share quality as the measured baseline.
- Do not introduce Bluetooth multi-hop relay.
- Keep direct cloud delivery as Live Translation's primary media path.
- Smart Relay is only an on-demand Live Translation fallback over permitted Wi-Fi/Hotspot local links, one hop, same authorized room/language/source stream.
- Do not bypass login, Host approval, consent, room membership, authorization expiry/revocation or billing.
- Do not create a second AI job or duplicate wallet charge for forwarding the same translated output.
- Do not modify unrelated UI/UX, Calls or Audio Share behavior to implement Translation Smart Relay.
- Never claim hardware latency, lip-sync, splash transition or relay acceptance without real-device evidence.

## Task A — Android 12+ splash

Run:

```bash
python tools/verify_android12_splash.py
```

The current source review is 14 PASS / 0 FAIL. The transparent 1×1 system icon and Flutter `NormalTheme` handoff are intentional. Do not add an AndroidX `postSplashScreenTheme` integration or a second splash unless a reproducible device failure proves it is needed.

On real Android 12+ devices, test clean install, first run, cold launch, warm launch and upgrade install. Capture evidence for duplicate logo, blank interval, flash, status/navigation bar mismatch and unexpected theme changes. If a real defect exists, make the smallest targeted correction and rerun the static checker plus Android build.

## Task B — Real-device Audio Share qualification

Follow `docs/BUILD27_REAL_DEVICE_AUDIO_SYNC_TEST_PLAN.md` exactly. Test:

- Bluetooth Direct: 1, 2, 3, 4 receivers.
- Wi-Fi: 1, 2, 3, 5, 10 receivers on peer-capable networks.
- Hotspot: current supported limit; verify the earlier 8-receiver target against source/device configuration.
- Music, WAVE built-in video, flash/beep lip-sync, pause/resume/seek, route changes, external Bluetooth, reconnect and 30-minute soak.

Record P50/P95/P99 audio latency, receiver skew, flash-to-beep offset, dropouts, underruns, queue depth, drift, reconnect time, battery and thermal state in `docs/real_device_audio_test_results.csv`. Attach raw evidence. If no phones are connected, report PENDING; do not simulate results.

Do not lower buffer defaults based on assumptions. Compare Build 26 and Build 27 on the same phones/routes before proposing changes.

## Task C — FIX-001 to FIX-004

Implement only after inspecting the exact source and reproducing each issue:

- FIX-001: Bluetooth 1–4 direct receiver stability, preserve one-receiver baseline, no Bluetooth multi-hop.
- FIX-002: Wi-Fi up to 10 receivers, video buffering/audio breakup isolation, reconnect recovery and 30-minute soak; peer-isolation limitations must be detected.
- FIX-003: optimize existing Hotspot playback and external Bluetooth route delay; preserve existing capacity and UI.
- FIX-004: QR action and Stop Session action must be independent; dismissing the QR surface must not terminate the room; verify receiver join and gateway/usage state separately.

For each fix, list exact changed files, root-cause evidence, tests added, tests run, tests not run and device evidence still pending.

## Task D — ARCH-001 Automatic Smart Relay for Live Translation

Implement the PDF's design as an isolated translation adapter:

- Direct cloud delivery stays primary; relay activates only after sustained cloud packet delivery failure.
- One hop only; Wi-Fi/Hotspot local forwarding only; no Bluetooth multi-hop.
- Same room, same target language, same source stream and epoch.
- Reuse the already-authorized translated audio/captions before speaker playback; do not recapture output or launch another AI request.
- Reuse compatible Audio Share transport/splitting/buffering/recovery components without replacing the Audio Share engine.
- Include stream ID, sequence, timestamps and epoch; deduplicate; reject stale packets; prevent loops and backwards playback.
- Use bounded nonblocking forwarding queue; protect receiver's own playback priority.
- Select only healthy authorized same-room peers using local reachability, stream freshness, relay load and battery.
- Use bounded retries, hysteresis, donor reselection and stable recovery to direct cloud.
- Preserve Host approval, login, consent, membership, encrypted scoped forwarding and short-lived authorization expiry/revocation.
- No peer API keys, offline-auth bypass, extra model request or duplicate wallet charge.
- Credits exhausted: pause paid translation but keep the room active.
- Offline receiver microphone uplink is out of initial scope.
- If no permitted local path exists, report relay unavailable; never silently enable radios.

Add tests for eligibility, language changes, stream epoch, sequence deduplication, stale packets, one-hop loop prevention, queue overload, donor departure, failover/recovery, authorization expiry and billing idempotency.

The PDF proposes incremental steady-state relay delay P95 ≤ 50 ms as an aim and P95 ≤ 100 ms as a release ceiling under good local conditions. These are proposed targets, not measured results. Measure failover gap separately.

## Required final report

Return a table with:

- Item / acceptance criteria
- Source files changed
- Automated test evidence
- Physical device evidence
- PASS / FAIL / BLOCKED / PENDING

Also provide the final source ZIP and debug APK only if the actual build succeeds. Production release signing must not be claimed unless configured and verified.
