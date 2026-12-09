#!/usr/bin/env python3
"""Source-level regression audit for the Build 30 post-test defect work order.

This does not replace Flutter analysis, Android compilation, gateway deployment,
acoustic measurements or physical-device acceptance.
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
def read(path): return (ROOT / path).read_text(encoding='utf-8')

pubspec = read('pubspec.yaml')
lan = read('android/app/src/main/kotlin/com/x10think/wave/LanEngine.kt')
mesh = read('android/app/src/main/kotlin/com/x10think/wave/MeshEngine.kt')
audio = read('android/app/src/main/kotlin/com/x10think/wave/AudioPipeline.kt')
media_tap = read('android/app/src/main/kotlin/com/x10think/wave/MediaPcmBridge.kt')
media_service = read('android/app/src/main/kotlin/com/x10think/wave/WaveMediaService.kt')
call_player = read('android/app/src/main/kotlin/com/x10think/wave/CallTranslatedAudioPlayer.kt')
controller = read('lib/features/translation_broadcast/group_media_controller.dart')
translate_ui = read('lib/features/translation_broadcast/translation_group_room_screen.dart')
call_media = read('lib/features/wave_call/wave_call_translated_media.dart')
call_ui = read('lib/features/wave_call/wave_call_pages.dart')
provider = read('translation_gateway/gateway/gemini_live_s2s.py')
room_gateway = read('translation_gateway/gateway/room_live_s2s.py')
room_access = read('supabase/functions/translation-room-access/index.ts')
call_gateway = read('../wave-calling-gateway/gateway/call_translate_app.py')

checks = {
    'Candidate version is Build 31 baseline or Build 32 successor': bool(re.search(r'^version: 6\.3\.7\+(?:31|32)$', pubspec, re.M)),
    'Wi-Fi/Hotspot Host stamps per-peer playout delay': 'peer.playoutDelayMs' in lan and 'sendAudioFrame(' in lan,
    'LAN does not compute a slowest-receiver group delay': 'groupDelay' not in lan and 'maxOfOrNull { it.playoutDelayMs }' not in lan,
    'Bluetooth Host-direct sends each peer its own delay': 'group.sortedBy { it.groupId }' in mesh and 'peer.playoutDelayMs' in mesh[mesh.index('private fun emitMicAudio'):mesh.index('fun setMic(')],
    'Bluetooth direct-only capacity remains four': '"directCapacity" to 4' in mesh and '"directOnly" to true' in mesh,
    'Audio output and input route callbacks are registered': 'registerAudioDeviceCallback' in audio and 'GET_DEVICES_INPUTS' in audio and 'GET_DEVICES_OUTPUTS' in audio,
    'Route changes recover only local capture/playback': 'WaveLocalAudioOutputRouteRecovery' in audio and 'WaveLocalAudioInputRouteRecovery' in audio and 'if (playbackRunning.get()) stopPlayback()' in audio,
    'First-audio timeout has a bounded three-attempt limit': 'firstAudioRecoveryAttempts >= 3' in audio and 'recoverFirstAudioTimeout' in audio,
    'Media tap measures queue age and stale drops': 'maxQueueAgeMs' in media_tap and 'staleBuffers' in media_tap and 'ageMs > 180L' in media_tap,
    'Media service exposes media-tap diagnostics': 'mediaTapMaxQueueAgeMs' in media_service and 'mediaTapStaleDrops' in media_service,
    'Media3 observes Host output-route changes without seeking the shared timeline': 'registerAudioDeviceCallback' in media_service and 'WAVE_MEDIA_ROUTE' in media_service,
    'Live Translation does not silently drop on 8-frame overflow': "_activateCaptionFallback('live PCM backlog exceeded 320 ms')" in controller,
    'Live Translation has mid-stream PCM starvation watchdog': '_armMidStreamAudioWatchdog' in controller and 'mid-stream translated PCM starvation' in controller,
    'Live Translation has stale-frame age handling': 'ageMs > 280' in controller and '_droppedStaleLiveFrames' in controller,
    'Live Translation transcript has no 80-message rolling cut-off': '_history.length > 80' not in controller,
    'Live Translation caption is not capped at 1600 chars': 'liveCaption.length > 1600' not in controller,
    'Provider emits caption turn boundaries': "yield (\"caption_end\", None)" in provider,
    'Translation gateway flushes PCM tail before caption_end': 'Flush the final sub-40ms PCM tail' in room_gateway,
    'Translation gateway immediately broadcasts terminal room event': "'type': 'room_ended'" in room_gateway and 'async def end_live_room' in room_gateway,
    'Host offline rejoin grace is 30 seconds': "'rejoin_window_seconds': 30" in room_gateway and '_expire_host_rejoin(room, 30)' in room_gateway,
    'Edge Function distinguishes Host offline from End for everyone': '"host_offline"' in room_access and 'gateway_notified' in room_access and 'host_offline_until' in room_access and (ROOT / 'supabase/migrations/20261208093000_wave_translation_host_rejoin_window.sql').is_file(),
    'Call AudioTrack observes external route changes': 'registerAudioDeviceCallback' in call_player and 'audio_route_changed' in call_player,
    'Calls have first-audio and mid-stream caption TTS fallback': '_firstAudioWatchdog' in call_media and '_midStreamAudioWatchdog' in call_media and '_activateCaptionTtsFallback' in call_media,
    'Calls captions are not capped at 400 characters': 'caption.length > 400' not in call_ui,
    'Calls render separate full transcript bubbles': 'captionMessages' in call_ui and 'for (final item in captionMessages)' in call_ui,
    'Calls gateway forwards caption turn boundaries': 'caption_end' in call_gateway and '"language": receiver.language' in call_gateway,
    'Translate UI shows the active caption without ellipsis truncation': 'Text(media.liveCaption, style:' in translate_ui and 'TextOverflow.ellipsis' not in translate_ui[translate_ui.find('media.liveCaption')-300:translate_ui.find('media.liveCaption')+300],
    'Wi-Fi/Hotspot/BT capacities remain defined in the source': 'directCapacity' in mesh and '"capacity" to capacity' in lan,
}

for name, ok in checks.items(): print(('PASS' if ok else 'FAIL') + ' ' + name)
failed = [name for name, ok in checks.items() if not ok]
print(f'\nSummary: {len(checks)-len(failed)}/{len(checks)} Build 31/32 post-test source checks passed.')
print('LIMIT: static source checks only; no Flutter build, deployment or physical-device acceptance is implied.')
if failed: sys.exit(1)
