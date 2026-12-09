#!/usr/bin/env python3
"""Current WAVE V6 integration checks, including Bluetooth Direct-Only V2."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
def read(path): return (ROOT / path).read_text(encoding="utf-8")

flow = read("lib/features/session_flow/flow_coordinator.dart")
setup = read("lib/features/session_flow/presentation/setup_screens.dart")
host_ui = read("lib/features/audio/presentation/audio_live_screens.dart")
controls = read("lib/features/session_flow/presentation/live_network_widgets.dart")
native = read("android/app/src/main/kotlin/com/x10think/wave/MainActivity.kt")
lan = read("android/app/src/main/kotlin/com/x10think/wave/LanEngine.kt")
mesh = read("android/app/src/main/kotlin/com/x10think/wave/MeshEngine.kt")
audio = read("android/app/src/main/kotlin/com/x10think/wave/AudioPipeline.kt")
translation = read("lib/features/translation/presentation/views/translation_screens.dart")
manifest = read("android/app/src/main/AndroidManifest.xml")

checks = {
    "Audio and Translation transfer cards navigate directly without Continue":
        "widget.onContinue(method)" in setup
        and "choose(TransferMethod.wifi)" in setup
        and "choose(TransferMethod.bluetooth)" in setup
        and "choose(TransferMethod.hotspot)" in setup
        and "footer: WavePrimaryButton" not in setup[setup.index("class _TransferMethodScreenState"):setup.index("class RoleSelectionScreen")],
    "Host and Receiver roles use the session coordinator":
        "_activateHost(context, draft)" in flow and "_activateReceiver(context, draft)" in flow,
    "Audio Host exposes Music, Video and external-app audio sources":
        all(term in host_ui for term in ("Music Player", "Video Player", "External App Audio Share")),
    "No Audio Share microphone source tile":
        "title: 'Microphone'" not in host_ui,
    "Host receiver control sheet remains":
        "ParticipantControlsSheet" in controls and "controlReceiver" in controls,
    "LAN authenticated control propagation remains":
        '"RCMD" ->' in lan and "clients.values.forEach {child->" in lan,
    "Bluetooth direct per-peer control remains":
        "fun controlReceiver(address:String" in mesh and "c.origin==upstreamHostId" in mesh,
    "Bluetooth Audio Share is direct-only":
        "if (a.hops != 0) return" in mesh and "if (req.hops != 0 || !host" in mesh,
    "Bluetooth supports four Host-direct receivers":
        "private val SLOTS = (1..4)" in mesh and "directCapacity" in mesh,
    "No Bluetooth relay invitation surface remains":
        "relayInvite" not in native and "relayInvite" not in host_ui and "relayAddress" not in native,
    "Host gain remains separate from receiver local gain":
        "volume * hostVolume" in audio and "hostPlaybackEnabled" in audio,
    "Receiver pause/resume and stream reset remain":
        "togglePause" in host_ui and "resetPlaybackStream()" in audio,
    "Theater placement helper remains removed from Audio Share UI":
        "WaveReceiverPosition()" not in host_ui,
    "Movie lifecycle handling remains":
        "didChangeAppLifecycleState" in read("lib/features/media/presentation/wave_media_screen.dart"),
    "Host global playback stop remains":
        "stopSharedAudio" in native and "stopSharedAudio" in host_ui,
    "LAN offline connectivity preflight remains":
        "usableLanAddress()!=null" in native,
    "Translation provider reports missing configuration explicitly":
        "not configured" in translation.lower(),
    "Installed app label remains Wave":
        'android:label="Wave"' in manifest,
    "Bluetooth ready method is dispatched once":
        native.count('"bluetoothReady"->') == 1,
    "No secret committed in native source":
        "AZURE_SPEECH_KEY=" not in native,
}
failed = []
for label, passed in checks.items():
    print(("PASS " if passed else "FAIL ") + label)
    if not passed:
        failed.append(label)
if failed:
    raise SystemExit(f"{len(failed)} V6 source audit check(s) failed")
print(f"PASS: {len(checks)} V6 static checks (not an APK build or phone test)")
