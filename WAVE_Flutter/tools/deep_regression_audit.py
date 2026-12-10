#!/usr/bin/env python3
"""Auditable source checks for known V2 issues; NOT Android/Flutter integration tests."""
from pathlib import Path
r=Path(__file__).resolve().parents[1]
def t(p):return (r/p).read_text(encoding='utf-8')
main=t('android/app/src/main/kotlin/com/x10think/wave/MainActivity.kt')
service=t('android/app/src/main/kotlin/com/x10think/wave/MeshForegroundService.kt')
manifest=t('android/app/src/main/AndroidManifest.xml')
lan=t('android/app/src/main/kotlin/com/x10think/wave/LanEngine.kt')
bt=t('android/app/src/main/kotlin/com/x10think/wave/MeshEngine.kt')
audio=t('android/app/src/main/kotlin/com/x10think/wave/AudioPipeline.kt')
bridge=t('lib/core/native/wave_native.dart')
controller=t('lib/state/wave_controller.dart')
media=t('lib/core/media/wave_media_playback.dart')
media_ui=t('lib/features/media/presentation/wave_media_screen.dart')
flow=t('lib/features/session_flow/flow_coordinator.dart')
waiting=t('lib/features/session_flow/presentation/live_network_widgets.dart')
checks={
 'Android 14 connected-device FGS prerequisite': 'android.permission.CHANGE_WIFI_STATE' in manifest,
 'Capture-only microphone permission': 'if(needsMic) add(Manifest.permission.RECORD_AUDIO)' in main and 'if(enabled && hosting)' in bridge and 'host: false' in bridge,
 'Foreground service adds mic type only after explicit capture': 'microphoneEnabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R' in service,
 'MediaProjection consent / FGS upgrading': 'enableMediaProjection()' in main and 'projectionEnabled = true' in service,
 'Foreground notification stop clears state': service.count('getSharedPreferences("wave_active_session"')>=2,
 'Session start race lock': '_transitionBusy = true;' in bridge and 'finally { _transitionBusy = false; }' in bridge,
 'Native authoritative refresh': 'await refresh();' in bridge and 'if (isActive())' in main,
 'Stop cleanup and UI error': 'Could not stop session:' in flow and 'Stop failed:' in waiting,
 'Live native state updates UI sessions': '_onNativeChanged()' in controller,
 'Bluetooth joined requires host clock': '"joined" to (host || (hostClockOffsetNs != null' in bt,
 'Bluetooth fresh stream origin': 'streamOrigin = UUID.randomUUID().mostSignificantBits' in bt,
 'LAN joins reject repeat after DENY': '!joinDenied &&' in lan and 'joinDenied=true' in lan,
 'LAN explicit retry': 'joinDenied = false' in lan and 'Retry Join Request' in waiting,
 'LAN ignores mismatched peer address': 'if (existing.address != sender) return' in lan,
 'LAN prunes timed-out peer records': 'now - it.lastHeard > 8000L' in lan,
 'LAN pending requests time out': 'it.value.createdAt > 30_000L' in lan,
 'LAN fresh host source ID': 'sourceId = UUID.randomUUID().toString()' in lan,
 'Audio duplicate enqueue prevention': 'if (!frames.containsKey(sequence))' in audio,
 'Media controller survives route disposal': 'static final WaveMediaPlayback instance' in media and 'media.removeListener(_refresh)' in media_ui and 'media.pause()' in media_ui and 'media.dispose()' not in media_ui,
 'Media stopped on native notification stop': 'unawaited(WaveMediaPlayback.instance.stop());' in bridge,
 'Translation API not silently fabricated': 'translation' in t('lib/features/translation/presentation/views/translation_screens.dart').lower() and 'not configured' in t('lib/features/translation/presentation/views/translation_screens.dart'),
}
for label,good in checks.items(): print(('PASS' if good else 'FAIL')+' '+label)
assert all(checks.values()),'Regression audit failed'
print(f'PASS: {len(checks)} focused source checks — NOT executable Android verification')
