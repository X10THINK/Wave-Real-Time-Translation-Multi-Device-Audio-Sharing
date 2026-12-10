# WAVE Bluetooth relay: A -> B -> D connection drop (source patch)

## Reproduced observation from user (not reproduced in this environment)
A is the host. B and C are receiver peers. When D joins B, the earlier A-B Bluetooth connection goes away. This prevents the intended A -> B -> D multi-hop audio path.

## Confirmed V5 source issues
1. `MeshEngine.kt` unconditionally closed verified peer sockets after **1,700 ms** in `write()` or **6,500 ms** with no inbound frames, even when a new connection was trying to establish. Bluetooth radio/SDP activity may temporarily stall existing RFCOMM communications. This is a plausible software-induced A-B drop; device logs are required for proof.
2. Both endpoints placed an authenticated neighbor in the auto-reconnect list. Following a disconnect, both could dial at once and create duplicate RFCOMM attempts. This increases connection-race instability.
3. The old status did not keep a useful last-disconnect cause on the live network panel.

## Fixes in this source archive
- Keep independent peer sockets; accepting D on B does not replace/close socket A-B.
- Extend a short link-protection grace window after successful incoming peer accept/verification and manual new-connection attempts. Do not extend indefinitely for automatic reconnects.
- Replace the overly aggressive 1.7s/6.5s forced closures with conservative **35 s peer inactivity** / **25 s blocked write** thresholds, suppressed during a bounded 45 s join grace window. Real EOF/read/write errors still close promptly. This favors existing links over overly fast timeout heuristics and may increase dead-link detection time in some cases.
- Make only one end of each previously validated link auto-redial, based on stable unsigned node ID ordering. Manual peer connections still work.
- Surface last socket close cause in the Live Network Panel (`Bluetooth last link event`) and peer slot in native state.

## Four-phone test to isolate the real failure
Install this same new APK on A, B, C, D (not old V5). Start one Bluetooth Host session on A and three separate Receiver sessions on B/C/D using the same complete WAVE secure invitation.
1. Connect B -> A and C -> A. Keep B in its Receiver session; do NOT restart B as Host.
2. Check A peers=2, B peers=1. Verify audio reaches B and C.
3. On D, connect to B (not A) using the paired peer picker. D and B must be paired in Android Settings.
4. Expected after verification: A peers=2, B peers=2 (A and D), D peers=1, B `relay=true`, and B `forwarded` counts increase while Host broadcasts.
5. If A-B drops, collect B's Live Network `lastDisconnectReason` and `logs`. If close reason is `watchdog: ...`, timeout logic remains involved; `reader failed` / `writer failed` suggests a lower-layer socket error. Capture Android Logcat around the disconnect and phone models to distinguish app logic from radio/stack limits.
6. Also test A->B->D alone (without C) to isolate 2-link relay capacity, and retest with C added.

## Scope and limits
- This is a **source-level reliability patch**, not proof the Bluetooth chip/vendor implementation can maintain simultaneous Classic RFCOMM links for the selected phones. Android Bluetooth device hardware and vendor behavior vary.
- The transport remains verified-neighbor packet flooding with hop count and deduplication; not fully automatic peer discovery, full mesh route election, or guaranteed ultra-low-latency audio.
- No Azure Translation API is added or configured.
- A full Flutter Android build and physical handset tests were not available in this container. Rebuild and verify with real phones.
