#!/usr/bin/env python3
"""Static-only regression checks: not equivalent to Android compile or phone tests."""
from pathlib import Path
root=Path(__file__).resolve().parents[1]
k=root/'android/app/src/main/kotlin/com/x10think/wave'
read=lambda name:(k/name).read_text()
main=read('MainActivity.kt');service=read('WaveMediaService.kt');lan=read('LanEngine.kt');mesh=read('MeshEngine.kt')
checks={
 'Seek stream reset follows Media3 discontinuity': 'override fun onPositionDiscontinuity(' in service and 'lan.mediaDiscontinuity()' in service and 'mesh.mediaDiscontinuity()' in service,
 'No eager reset before asynchronous Media3 seek': '"mediaSeek" -> {WaveInternalMediaTap.reset()' not in main and '"mediaSeek" -> {' in main,
 'Fullscreen uses XML Media3 view': 'R.layout.wave_native_video_surface' in service,
 'Video uses TextureView': 'app:surface_type="texture_view"' in (root/'android/app/src/main/res/layout/wave_native_video_surface.xml').read_text(),
 'Single-surface view handoff remains': 'PlayerView.switchTargetView' in service,
 'LAN repeated Play is idempotent': 'enabled && internalMediaSinkAttached && audio.sourceKind=="internalMedia"' in lan,
 'BT repeated Play is idempotent': 'enabled && internalMediaSinkAttached && audio.sourceKind=="internalMedia"' in mesh,
 'LAN stable IP retained when interface still exists': 'addresses.any { it.second==previous }' in lan,
 'BT relay four direct slots retained': 'private val SLOTS = (1..4)' in mesh,
 'LAN receiver admission remains': 'capacity = 10' in lan,
 'Previous glass navbar preserved': 'WaveGlassBottomNav' in (root/'lib/features/media/presentation/wave_media_screen.dart').read_text(),
}
for name,okay in checks.items():print(('PASS' if okay else 'FAIL')+' '+name)
assert all(checks.values()), 'Static code audit failure'
print(f'PASS {sum(checks.values())}/{len(checks)} source checks (NOT a device test)')
