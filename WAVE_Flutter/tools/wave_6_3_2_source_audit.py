#!/usr/bin/env python3
"""Static change checks only: NOT Flutter analyze, APK or real-device verification."""
from pathlib import Path
import re,hashlib
r=Path(__file__).resolve().parents[1]
def s(path):return (r/path).read_text()
m=s('android/app/src/main/kotlin/com/x10think/wave/MeshEngine.kt')
lan=s('android/app/src/main/kotlin/com/x10think/wave/LanEngine.kt')
main=s('android/app/src/main/kotlin/com/x10think/wave/MainActivity.kt')
ctrl=s('lib/core/native/wave_native.dart')
flow=s('lib/features/session_flow/flow_coordinator.dart')
setup=s('lib/features/session_flow/presentation/setup_screens.dart')
receiver=s('lib/features/audio/presentation/audio_live_screens.dart')
player=s('lib/features/media/presentation/wave_media_screen.dart')
widgets=s('lib/core/ui/wave_widgets.dart')
media=s('lib/core/media/wave_media_playback.dart')
policy=s('android/app/src/main/kotlin/com/x10think/wave/AdaptivePlayoutPolicy.kt')

def segment(source,start,end):
    i=source.index(start);j=source.find(end,i)
    return source[i:j if j>=0 else len(source)]
# Original approved nav hashes embedded; makes this audit portable after ZIP extraction.
nav_sha='50b4ff289ee4cfe864c8bd0547c7e38534b3c4825d9b90f88680e9c9e8ab6502'
shell_sha='96d6d6390cfbaa24a5aa1090325cad3218c8261df8f2213596ad0ec7c6f82f1b'
nav=segment(widgets,'class WaveGlassBottomNav','class WaveIconTile')
nav_ok=(hashlib.sha256(nav.encode()).hexdigest()==nav_sha and
        hashlib.sha256((r/'lib/core/navigation/main_shell.dart').read_bytes()).hexdigest()==shell_sha)
checks={
 'Actual old-glass navbar implementation unchanged':nav_ok,
 'Four distinct Bluetooth RFCOMM services':'SLOTS = (1..4)' in m,
 'Host Bluetooth direct admission clamps at four':'capacity=maxUsers.coerceIn(1,4)' in m and 'capacity.coerceAtMost(4)' in m,
 'Receiver relay inbound admission only via verified parent':'parentVerified = selectedHost?.let { peers[it]?.verified?.get() } == true' in m and 'upstreamNeedsApproval' in m,
 'Receiver relay share has permission/approval guard':'relayInviteSecret()' in m and '!upstreamNeedsApproval' in m,
 'Relay QR communicates via actual native command':'"relayInvite" ->' in main and "'relayInvite'" in ctrl and 'QrImageView(data:code' in receiver,
 'QR bluetooth MAC/address parse or paired fallback':'bluetoothRelayAddress' in flow and 'BluetoothPeerPicker' in s('lib/features/session_flow/presentation/live_network_widgets.dart'),
 'Bluetooth global/reset controls forward through relay':'c.action in 5..7' in m and 'it.enqueue(packet)' in m and 'action in 1..7' in s('android/app/src/main/kotlin/com/x10think/wave/MeshProtocol.kt'),
 'Seek/stop initiates native stream-reset on both methods':(('"mediaSeek" -> {WaveInternalMediaTap.reset()' in main and main.count('mediaDiscontinuity()')>=6) or ('override fun onPositionDiscontinuity(' in s('android/app/src/main/kotlin/com/x10think/wave/WaveMediaService.kt') and 'lan.mediaDiscontinuity()' in s('android/app/src/main/kotlin/com/x10think/wave/WaveMediaService.kt') and 'mesh.mediaDiscontinuity()' in s('android/app/src/main/kotlin/com/x10think/wave/WaveMediaService.kt') and main.count('mediaDiscontinuity()')>=4)),
 'LAN receiver clears old buffered audio':'timeline.resetAt(cutoff)' in lan and 'timeline.accept(frame.origin, frame.capturedAtNs)' in lan,
 'LAN media changes use new stream epochs':'streamOrigin = UUID.randomUUID().mostSignificantBits' in lan and 'MeshProtocol.audio(origin,seq' in lan,
 'Wi-Fi cap 10 and Hotspot cap 8':'if(isHotspot) 8 else 10' in lan,
 'BT coexistence adaptive playout bound up to 600ms':'wifiRadioOn()' in m and 'targetDelayMs=AdaptivePlayoutPolicy.bluetoothDelay' in m and 'coerceAtMost(600)' in policy,
 'UI create room shows mode-specific caps':'widget.method == TransferMethod.bluetooth ? 4' in setup and 'widget.method == TransferMethod.hotspot ? 8 : 10' in setup,
 'Music player polished + local volume':'Your Music' in player and 'skipLibraryTrack' in media and 'setLocalVolume' in media and 'mediaVolume' in main,
 'Scanner is live animated camera overlay':'MobileScanner(controller:scanner' in setup and 'AnimationController(vsync:this' in setup and 'Toggle Flash' in setup,
 'No decorative forward arrows on primary buttons and option tiles':'if (forward) ...[' not in widgets and 'Icons.chevron_right_rounded' not in widgets,
 'Android launcher icon uses generated mipmaps':'@mipmap/ic_launcher' in s('android/app/src/main/AndroidManifest.xml') and all((r/f'android/app/src/main/res/mipmap-{x}/ic_launcher.png').exists() for x in ['mdpi','hdpi','xhdpi','xxhdpi','xxxhdpi']),
 'Sihan translation still integrated':(r/'lib/features/translation/engine/session_controller.dart').exists() and (r/'translation_gateway').exists(),
 'App installed name Wave':'android:label="Wave"' in s('android/app/src/main/AndroidManifest.xml'),
 'Release notes and test matrix included':(r/'docs/WAVE_6_3_2_RELAY_SYNC_FIELD_TEST_REPORT.md').is_file(),
}
for k,v in checks.items():print(('PASS' if v else 'FAIL'),k)
assert all(checks.values()),f'{sum(not x for x in checks.values())} audits failed'
print(f'PASS {len(checks)}/{len(checks)} static 6.3.2 checks (NOT compilation/device tests)')
