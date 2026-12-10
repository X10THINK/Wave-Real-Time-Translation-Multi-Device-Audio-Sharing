#!/usr/bin/env python3
"""Offline packaging sanity checks, NOT a substitute for Flutter build or device tests."""
from pathlib import Path
root=Path(__file__).resolve().parents[1]
def content(name):
    p=root/name
    assert p.is_file() and p.stat().st_size>0, f'Missing {name}'
    return p.read_text(encoding='utf-8')
ui=content('lib/features/session_flow/presentation/setup_screens.dart')
flow=content('lib/features/session_flow/flow_coordinator.dart')
media=content('lib/features/media/presentation/wave_media_screen.dart')
video=content('lib/features/media/presentation/wave_video_presentation.dart')
bridge=content('lib/core/native/wave_native.dart')
main=content('android/app/src/main/kotlin/com/x10think/wave/MainActivity.kt')
lan=content('android/app/src/main/kotlin/com/x10think/wave/LanEngine.kt')
mesh=content('android/app/src/main/kotlin/com/x10think/wave/MeshEngine.kt')
translation=content('lib/features/translation/presentation/views/translation_screens.dart')
manifest=content('android/app/src/main/AndroidManifest.xml')
checks={
    'two approved feature entries':'Live Translate' in content('lib/features/home/presentation/home_screen.dart'),
    'network before role':flow.index('TransferMethodScreen')<flow.index('RoleSelectionScreen'),
    'host create and receiver join':all(x in ui for x in ['CreateSessionScreen','JoinSessionScreen','HostLobbyScreen']),
    'QR scan': 'MobileScanner' in ui,
    'physical LAN engine': all(x in lan for x in ['DatagramSocket','sendAudio(','parseControl(','JOIN','ALLOW']),
    'Bluetooth RFCOMM engine': 'BluetoothSocket' in mesh,
    'Android foreground service': 'MeshForegroundService' in main and 'FOREGROUND_SERVICE_MICROPHONE' in manifest,
    'host video + receiver audio only': 'AndroidView' in video and 'movie video to receivers' in content('android/app/src/main/kotlin/com/x10think/wave/WaveMediaService.kt') and 'WaveMediaService' in content('android/app/src/main/kotlin/com/x10think/wave/WaveMediaService.kt'),
    'consented capture': 'captureDeviceAudio' in main and 'createScreenCaptureIntent' in main,
    'no fabricated translation': 'AI gateway is not configured' in translation or 'DEVELOPER MOCK' in translation,
    'three bottom tabs': all(x in content('lib/core/ui/wave_widgets.dart') for x in ['WAVE Calls','Home','Sessions']),
    'no demo library': 'demoTracks' not in content('lib/domain/models/wave_session.dart'),
    'build instructions': 'flutter build apk --debug' in content('BUILD_WAVE_APK.bat'),
}
for name,ok in checks.items():print(('PASS' if ok else 'FAIL')+' '+name)
assert all(checks.values()),'Static source audit failed'
print(f'PASS: {len(checks)} static source checks (not a Flutter/Android build)')
