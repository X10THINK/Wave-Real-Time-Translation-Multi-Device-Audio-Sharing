# Historical Build15 relay-only editing policy — superseded

This file describes the earlier WAVE 6.3.3 Build15 relay-only source freeze. It is
retained for historical traceability and is **not the active change policy**.

On 2026-12-03, the approved WAVE 6.3.7+21 implementation direction changed to
Bluetooth Direct-Only Adaptive Audio V2:

- Bluetooth Audio Share supports up to four direct Host-to-Receiver links.
- Bluetooth receiver-to-receiver admission, audio forwarding, sync forwarding,
  control forwarding and Relay QR invitations are removed.
- Logical Group A/B assignment is metadata/scheduling only; it does not create
  additional Bluetooth radios or duplicate audio engines.
- Wi-Fi/Hotspot `LanEngine` topology is preserved by this change.
- WAVE Calls remains a separate, protected engine.

Use the current verification commands instead:

```bash
python tools/direct_only_source_audit.py
python tools/test_nonrelay_lock.py
```

The compatibility command `verify_nonrelay_lock.py` now runs the Direct-Only V2
source audit. The old `BUILD15_NONRELAY_LOCK_MANIFEST.json` remains an archived
historical manifest and must not be used to reject this explicitly approved V2
implementation.
