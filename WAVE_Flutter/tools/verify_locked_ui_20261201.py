#!/usr/bin/env python3
"""Source-level acceptance checks for WAVE approved UI/UX changes 01-15.
These checks do not replace Flutter analysis, Android compilation, or device tests.
"""
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]

def load(name):
    path = ROOT / name
    if not path.is_file():
        raise AssertionError(f"Missing source file: {name}")
    return path.read_text(encoding="utf-8")

def require(value, description):
    if not value:
        raise AssertionError(description)
    print("PASS:", description)

nav = load('lib/core/navigation/main_shell.dart')
common = load('lib/core/ui/wave_widgets.dart')
home = load('lib/features/home/presentation/home_screen.dart')
calling = load('lib/features/wave_call/wave_call_pages.dart')
call_ui = load('lib/features/wave_call/wave_call_ui.dart')
api = load('lib/features/wave_call/wave_call_api.dart')
audio = load('lib/features/audio/presentation/audio_live_screens.dart')
setup = load('lib/features/session_flow/presentation/setup_screens.dart')
native = load('lib/core/native/wave_native.dart')
media = load('lib/features/media/presentation/wave_media_screen.dart')
music = load('lib/features/media/presentation/wave_music_presentation.dart')
video = load('lib/features/media/presentation/wave_video_presentation.dart')
playback = load('lib/core/media/wave_media_playback.dart')
settings = load('lib/features/settings/presentation/display_customization_screen.dart')
translation_room = load('lib/features/translation_broadcast/translation_group_room_screen.dart')
translation_chat = load('lib/features/translation_chat/presentation/views/translation_chat_home.dart')
manifest = load('android/app/src/main/AndroidManifest.xml')
main_activity = load('android/app/src/main/kotlin/com/x10think/wave/MainActivity.kt')
media_service = load('android/app/src/main/kotlin/com/x10think/wave/WaveMediaService.kt')
mesh_service = load('android/app/src/main/kotlin/com/x10think/wave/MeshForegroundService.kt')
call_notifications = load('android/app/src/main/kotlin/com/x10think/wave/WaveCallNotifications.kt')
floating_overlay = load('android/app/src/main/kotlin/com/x10think/wave/WaveFloatingOverlayController.kt')
app = load('lib/app.dart')

require('WaveCallDialPage(' in nav and 'embedded: true' in nav and 'PageView(' in nav,
        'CHANGE 01: WAVE Calls is the left navigation page and remains swipeable')
require("_navItem(context, 0, Icons.phone_in_talk_rounded, 'WAVE Calls')" in common and
        "_navItem(context, 1, Icons.home_rounded, 'Home')" in common and
        "_navItem(context, 2, Icons.sensors_rounded, 'Sessions')" in common,
        'CHANGE 01: Calls/Home/Sessions tab labels are correct')
require("title: 'Audio Share'" in home and "title: 'WAVE Calls'" not in home and
        '_HomeMusicPlayerCard' in home,
        'CHANGE 01/08: Home retains Audio Share and Live Translate, replaces Sessions tile with Music Player')
require('_HomeGreeting(displayName: state.displayName)' in home and
        'Share audio and original speech' in home and 'Now playing' not in home.split('class _HomeGreeting')[1].split('class _HomeMusicPlayerCard')[0],
        'CHANGE 02 V2 cancelled / CHANGE 09: greeting remains static while music plays')
require('_media.addListener(_refresh)' in home and "assets/images/music.png" in home and
        "_media.skipLibraryTrack(-1)" in home and "_media.skipLibraryTrack(1)" in home and
        "onPressed: _media.stop" in home,
        'CHANGE 08: Home Music Player card reflects real playback and has previous/play/next/stop controls')
require("'No active session'" not in home and 'Active Session' not in home,
        'CHANGE 09: Home no-active-session card removed')
require('WaveMediaPlayback.instance' in home and 'WaveGlassCard(' in home and 'WavePearlIcon(' in call_ui,
        'WAVE shared components and playback engine are reused')
require('Theater Speaker Placement' not in audio and 'theater_setup_screen.dart' not in audio and
        not (ROOT/'lib/features/audio/presentation/theater_setup_screen.dart').exists() and
        'assignSpeaker' not in native,
        'CHANGE 04: Theater Setup UI and bridge references removed')
require('Limits: Bluetooth 4 direct' not in setup,
        'CHANGE 03: static device-limit information card removed')
require('SizedBox(\n                      height: previewHeight' in settings and
        'Expanded(\n                      child: ListView(' in settings,
        'CHANGE 07: Live Preview remains fixed above the independently scrollable controls')
require('PopScope<Object?>(' in nav and 'canPop: current == 1' in nav and
        'if (!didPop && current != 1) select(1)' in nav,
        'CHANGE 10: main tabs return to Home; Home is the root exit point')
require('showConnectedDevices: false' in setup and
        'HostInviteCard(session: session)' in setup,
        'CHANGE 15B: Host QR/lobby hides connected-device list while preserving secure invite QR')
require("subtitle: 'Audio listening'" in audio and
        "'Your local pause and volume do not affect" not in audio and
        'WaveReceiverPosition()' not in audio and
        'togglePause' in audio and 'setVolume' in audio,
        'CHANGE 15D: receiver keeps Audio Listening and actual controls while removing relay explanation')
require('LiveNetworkPanel(showApproval: true, showConnectedDevices: false)' in audio,
        'CHANGE 15C: Host media page hides Connected Devices but keeps participant/session entry points')
require("title: 'Participants & Controls'" in audio and "title: 'Session Details'" in audio,
        'CHANGE 15C: Host media screen retains Participants and Session Details')
session_details = load('lib/features/sessions/presentation/session_management_screens.dart').split('class SessionDetailsScreen')[1].split('class ParticipantsScreen')[0]
require("title: s.role == SessionRole.host ? 'End Session' : 'Leave Session'" in session_details and
        "title: 'Resume Session'" not in session_details and "title: 'Participants'" not in session_details,
        'CHANGE 15C: Session Details exposes only End/Leave Session action')
require("_MusicCategory.albums" in music and "_MusicCategory.folders" in music and
        "'Unknown Album'" in music and "'Unknown Folder'" in music,
        'CHANGE 15C: Albums and Folders are populated from the device music library')
require('_AudioSharePanel(' not in music and '_MediaSpeed(' not in video and
        "'Playback speed'" not in video,
        'CHANGE 15C: Music Player Audio Share card and Video Player 1.0x speed control removed')
require('audio/*' in manifest and 'video/*' in manifest and
        'Intent.ACTION_SEND' in main_activity and 'WaveSharedMediaService' in load('lib/core/media/wave_shared_media.dart'),
        'CHANGE 12: Android audio/video Sharesheet entry and WAVE content-URI handler are present')
require('MediaSession.Builder' in media_service and 'setTitle(mediaTitle)' in media_service and
        'setArtist(mediaArtist)' in media_service and 'WaveMediaService.PLAY' in mesh_service,
        'CHANGE 11A: Android MediaSession metadata and playback service controls are present')
require('WAVE Audio Share' in mesh_service and 'WAVE Live Translation' in mesh_service and
        'ACTION_TOGGLE_AUDIO' in mesh_service,
        'CHANGE 11B: Audio Share/Translation ongoing notification and quick control are present')
require('WaveCallForegroundService' in manifest and 'WaveFloatingOverlayController' in floating_overlay and
        'ACTION_SHOW_OVERLAY' in mesh_service and 'ACTION_SHOW_OVERLAY' in main_activity and
        'wave.translation/overlay_control' in translation_room and
        'WaveTranslationOverlayService' in manifest,
        'Build 27 keeps separate controls for Translation, Audio Share and Calls')
require('Notification.CallStyle.forIncomingCall' in call_notifications and
        'setFullScreenIntent' in call_notifications and
        'WaveCallIncomingMonitor' in nav,
        'CHANGE 13: Android CallStyle/lock-screen alert path is present (FCM process-dead wake remains external setup)')
require('transitionDuration: const Duration(milliseconds: 400)' in app and
        'android:windowSplashScreenBackground' in load('android/app/src/main/res/values-v31/styles.xml') and
        'wave_splash_transparent' in load('android/app/src/main/res/values-v31/styles.xml'),
        'BUILD 26: the native system splash blends into the single retained Flutter WAVE splash')
require("'Private room with live translated chat bubbles.'" in translation_chat and
        'I consent to cloud microphone translation' in translation_room and '_TranslationRoundControl' in translation_room,
        'CHANGE 05/15A: translation chat and room controls remain present')
require('CallTranslatedAudioPlayer' in main_activity and
        'wave.call/translated_audio' in main_activity and
        main_activity.count('override fun onDestroy') == 1,
        'Translated-call native player is integrated with a single MainActivity cleanup path')
print('PASS: WAVE approved changes 01–15 source-level acceptance checks')
