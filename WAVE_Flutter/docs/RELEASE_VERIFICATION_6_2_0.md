# WAVE 6.2.0 release verification

Prepared 17 November 2026 from `Wave_V6_1_Bugfix_Source_No_Translation_API.zip`.

## Outcome

The original audit identified 65 build, state, networking, playback, accessibility, and usability findings. This release fixes the reproducible build and test blockers and addresses the actionable implementation and UX defects. Where the current protocol or intentionally missing translation service cannot support the advertised behavior, the UI now exposes the actual capability and prevents insecure behavior.

## Major repair areas

### Build and automated checks

- Fixed the Dart parser failure and controller test platform setup.
- Updated obsolete flow tests and small-screen layout coverage.
- Replaced text-fragment-only Windows checks with compilation, analysis, and behavioral tests.
- Added a reproducible Android wrapper/toolchain configuration and built the APK.

### Room lifecycle and state

- Stop events now reach Flutter, connecting routes cancel pending joins, and completed setup routes are removed.
- Join attempts can retry, validate input, time out with a useful action, and recover from permission denial.
- Session state, preferences, history, peer counts, source changes, and native recovery are persisted and reconciled.
- Participant controls are scoped to the active room and display peer names.

### Network authorization and recovery

- LAN approval and capacity decisions are made by the host for direct and relayed listeners.
- Multi-hop LAN relay approval and rejection follow the stored return route.
- Stale relayed listeners are cleaned up and election/policy state is carried to a promoted host.
- Bluetooth receivers accept a single explicitly selected direct host. Receiver relay is disabled because the protocol lacks host-signed relay identities.
- Host-only Bluetooth controls require a verified direct host link and replay-safe sequence checks.
- Bluetooth hosts can block a paired device for the active room. LAN hosts can disconnect a listener and can end the room to revoke the shared invitation.

### Audio and media

- Shared and local pause states no longer overwrite each other.
- System media controls feed the same shared playback state.
- Track changes, media recovery, audio/video classification, source switching, buffering, and player errors are reflected in the UI.
- Music library access is searchable and lazily rendered without the former hard cap.
- MediaStore queries and file probing run outside the UI thread.
- Media3 requests audio focus, responds to noisy-output events, and keeps playback state synchronized.
- The PCM bridge keeps resampling phase across buffers and uses a windowed-sinc low-pass filter before decimation.
- Optional Opus output is accepted only when its codec presentation timestamp matches the queued input frame.

### UX and accessibility

- Onboarding scrolls on small and landscape screens.
- Navigation destinations have visible labels.
- Disabled actions, contrast, typography, icon semantics, setup validation, recovery language, and profile/about claims were corrected.
- Translation controls state that the API is offline and preserve original-audio listening.
- Settings defaults apply to new sessions and translation language changes are saved.

## Verification evidence

| Check | Result |
| --- | --- |
| Flutter static analysis | No issues found |
| Flutter tests | 7 passed |
| Kotlin protocol tests | Passed |
| AES-GCM tamper, replay, wrong-key, and room tests | Passed |
| Election and split-vote tests | Passed |
| PCM conversion at 16, 24, 44.1, and 48 kHz | Passed |
| Encrypted UDP loopback | 100 of 100 frames received and decoded |
| Android APK build | Passed |
| APK signature verification | APK Signature Scheme v2 verified |
| Package metadata | `com.x10think.wave`, version `6.2.0` build 10, min SDK 26, target SDK 36 |

## Decisions and remaining validation

- The delivered APK is a debug build signed with the standard Android debug certificate. A private release keystore was not supplied.
- Bluetooth multi-hop was constrained to direct-host links to close the receiver impersonation path without inventing a new trust protocol.
- Full-band stereo and discrete theater audio require a new wire format and are not represented as available in the UI.
- Translation remains offline because the supplied project intentionally excludes a translation API.
- No phone or emulator was available. Installation, OEM background behavior, radio handoff, physical multi-phone synchronization, and screen-reader traversal were not device-tested.
