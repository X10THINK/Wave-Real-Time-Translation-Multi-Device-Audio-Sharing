# WAVE — Final Product Decision Locks (08 December 2026)

These decisions are approved product constraints. Codex must implement them as written and must not reopen them as questions unless the source proves a technical impossibility. If a technical limitation exists, report the exact evidence and a safe fallback rather than silently changing the product decision.

## FIX-016 — WAVE Calls / Active Room Conflict

**Decision: OPTION A — APPROVED & LOCKED**

When a one-to-one WAVE Call is initiated or answered while Audio Share or Live Translation is active:

1. Explain that the active room will be paused/held while the call uses the device microphone/audio focus.
2. For an outgoing call, ask the user to confirm before pausing the active room and starting the call. Cancel must leave the room untouched.
3. For an incoming call, the user may decline without changing the room. If the user chooses Accept, pause/hold the active room first, then accept/start the call. Do not silently end the incoming call because a room is active.
4. Preserve the existing room identity and state: Room ID, Host/Receiver role, authorized membership, selected language, invite/QR identity, transport/session metadata and billing ledger. Do not create a replacement room.
5. Pause the local media/microphone path that conflicts with the call. Keep remote membership and authorization alive. If the local device is Host, publish a room-paused state to participants where the existing protocol supports it. If the local device is Receiver, pause that device's local playback while preserving its membership.
6. WAVE Calls remain one-to-one only. Do not add Group Calls.
7. While the call owns the microphone/audio focus, the active room must not capture microphone audio or compete for the same local audio resource.
8. When the call ends, disconnects, or fails after the room was paused, show a visible **Resume Session** action.
9. The user must tap **Resume Session**. Never automatically restart microphone capture, shared-media playback or translation capture.
10. Resume the same room and existing membership. For Live Translation Host, ask for microphone permission/consent again if required. For Audio Share Host, resume the previous media item only after explicit user action. For Receiver, resume that receiver's playback only after explicit user action.
11. If pause/hold fails, do not start/accept the call; explain the failure and preserve the room. If resume fails, keep the room record and show a retry/recovery explanation; do not create a new room.
12. Make pause/resume transitions idempotent and race-safe across notification, lock-screen, in-app, Android Back, app background and process recreation.
13. Do not charge translation credits for media that was not processed during the paused interval. Preserve existing wallet reservation/settlement rules and avoid duplicate settlement.
14. Keep the Audio Share, Live Translation and WAVE Calls notifications separate. The active room notification should clearly say **Paused for WAVE Call** while held; the Calls notification owns active-call actions. Restore the correct room notification after the user resumes.
15. Acceptance must cover outgoing and incoming calls for Audio Share Host, Audio Share Receiver, Translation Host and Translation Receiver; cancel/decline; call failure; call end; user resume; process/background transitions; microphone exclusivity; membership retention; and no duplicate billing.

## Bluetooth topology — previously approved lock

- Bluetooth Audio Share remains Host-direct only, up to four direct Receivers.
- No Receiver-to-Receiver Bluetooth forwarding or multi-hop relay.
- In-app discovery and pairing are supported, but Android's native secure bond confirmation remains controlled by Android.
- Do not enable or silently restart Bluetooth/Wi-Fi/Hotspot radios without user consent.

## Wi-Fi / Hotspot relay

- Existing Wi-Fi and Hotspot Audio Share relay topology may remain.
- Live Translation Smart Relay may use a single authorized local forwarding hop over Wi-Fi/Hotspot only, after the direct cloud stream has sustained delivery failure.
- Healthy direct-cloud receivers remain on direct delivery.
- Forward already-generated translated PCM/captions; do not create a second AI request or duplicate Host credit charge.
- Preserve same-room, same-language, same-stream/epoch, membership, consent, expiry/revocation, encryption, bounded queues, sequence/deduplication and loop-prevention controls.

## Offline boundary

- A Receiver without its own mobile data may receive fresh translated output only if another authorized device still has a working path to the translation gateway and can forward the already-generated output over a permitted local Wi-Fi/Hotspot link.
- If every device loses access to the translation gateway, no new cloud AI translation can be generated. Only already-authorized, still-valid buffered output may be forwarded; do not claim fully offline ASR/translation/TTS.

## Existing WAVE product locks retained

- WAVE Calls are one-to-one only; Group Calls are out of scope.
- Audio Share limits remain Bluetooth 4 direct Receivers, Wi-Fi 10 Receivers, Hotspot 8 Receivers, subject to Android/device/network capability and physical qualification.
- Existing Audio Share and WAVE Calls engines must be preserved; make the smallest isolated changes needed.
- Do not weaken login, Host approval, room membership, consent, authorization, wallet or secure media controls.
- Do not change the approved white/light + teal/aqua UI direction, notification separation, Audio Share lock-screen/media controls, or single Flutter splash without explicit authorization.
