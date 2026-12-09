import 'dart:async';
import '../../features/translation_broadcast/translation_group_room_screen.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/media/presentation/wave_media_screen.dart';
import '../../features/wave_call/wave_call_pages.dart';
import '../../features/wave_call/wave_call_incoming_monitor.dart';
import '../../features/sessions/presentation/sessions_dashboard_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/session_flow/flow_coordinator.dart';
import '../../domain/models/wave_session.dart';
import '../../state/wave_scope.dart';
import '../media/wave_media_playback.dart';
import '../native/wave_native.dart';
import '../media/wave_shared_media.dart';
import '../theme/wave_theme.dart';
import '../ui/wave_background.dart';
import '../ui/wave_widgets.dart';
import 'wave_tab_intent.dart';

class WaveMainShell extends StatefulWidget {
  const WaveMainShell({super.key, this.splashArrival = false});

  final bool splashArrival;
  @override
  State<WaveMainShell> createState() => _WaveMainShellState();
}

class _WaveMainShellState extends State<WaveMainShell> {
  int current = 1; // Center Home is selected on first launch.
  final _pages = PageController(initialPage: 1);
  StreamSubscription<WaveSharedMediaItem>? _sharedMediaSubscription;
  static const MethodChannel _appActions = MethodChannel('wave.app/notification_actions');

  void select(int next) {
    if (next < 0 || next > 2) return;
    if (!_pages.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pages.hasClients) select(next);
      });
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(next);
    } else {
      unawaited(
        _pages.animateToPage(
          next,
          duration: const Duration(milliseconds: 325),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  void _pageChanged(int next) {
    if (current != next) setState(() => current = next);
  }

  @override
  void initState() {
    super.initState();
    WaveTabIntent.onSelect = select;
    _sharedMediaSubscription = WaveSharedMediaService.instance.events.listen(_handleSharedMedia);
    unawaited(WaveSharedMediaService.instance.initialize());
    _appActions.setMethodCallHandler(_handleAppAction);
    unawaited(_consumePendingAppAction());
  }

  @override
  void dispose() {
    WaveTabIntent.onSelect = null;
    unawaited(_sharedMediaSubscription?.cancel());
    _appActions.setMethodCallHandler(null);
    _pages.dispose();
    super.dispose();
  }

  Future<void> _consumePendingAppAction() async {
    try {
      final action = await _appActions.invokeMethod<String>('getPendingAction');
      if (action != null && mounted) {
        await _appActions.invokeMethod<void>('clearPendingAction');
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_openNotificationAction(action));
        });
      }
    } catch (_) {}
  }

  Future<void> _handleAppAction(MethodCall call) async {
    if (call.method != 'openAction' || !mounted) return;
    final action = call.arguments?.toString() ?? '';
    try { await _appActions.invokeMethod<void>('clearPendingAction'); } catch (_) {}
    await _openNotificationAction(action);
  }

  Future<void> _openNotificationAction(String action) async {
    if (!mounted) return;
    if (action == 'music') {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => const WaveMediaScreen(movie: false, startNowPlaying: true)),
      );
      return;
    }
    if (action != 'translation' && action != 'session') return;

    // Never trust a notification tap or cached session history as proof that
    // a room is still active. The native foreground service is authoritative.
    try {
      await WaveNative.instance.refresh();
    } catch (_) {
      waveToast(context, 'Could not verify the WAVE session status.');
      return;
    }
    if (!mounted) return;
    final native = WaveNative.instance;
    if (!native.running || native.currentRoom.isEmpty) {
      waveToast(context, action == 'translation'
          ? 'The translation room is no longer active.'
          : 'There is no active WAVE session.');
      return;
    }
    if (action == 'translation' && native.currentFeature != 'translation') {
      waveToast(context, 'There is no active Translation room.');
      return;
    }
    final session = WaveScope.of(context).getSession(native.currentRoom);
    if (session == null || !session.isActive) {
      waveToast(context, 'The session has ended or is still restoring.');
      return;
    }
    if (action == 'translation') {
      final retained = TranslationGroupRoomScreen.active;
      if (retained != null && retained.roomId == native.currentRoom) {
        await TranslationGroupRoomScreen.show(context, retained);
        return;
      }
      // Rebuild the correct Translation entry route from the restored native
      // session. Its Resume action reconnects the existing secure room.
      _resume(session);
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: const Color(0xFFEAFEFF),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('WAVE · Active Session', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: WaveColors.ink)),
              const SizedBox(height: 8),
              Text(session.name, style: const TextStyle(color: WaveColors.muted)),
              const SizedBox(height: 12),
              WaveOptionTile(
                title: 'Open Session',
                subtitle: 'Return to participants and session controls',
                icon: Icons.open_in_new_rounded,
                onTap: () {
                  Navigator.pop(sheetContext);
                  _resume(session);
                },
              ),
              WavePrimaryButton(
                title: session.role == SessionRole.host ? 'End Session' : 'Leave Session',
                destructive: true,
                icon: Icons.stop_circle_rounded,
                onPressed: () async {
                  Navigator.pop(sheetContext);
                  await WaveNative.instance.stop();
                  if (mounted) WaveScope.of(context).endSession(session.id);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleSharedMedia(WaveSharedMediaItem item) async {
    if (!mounted) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    if (item.isVideo) {
      final opened = await WaveMediaPlayback.instance.openPath(
        item.uri,
        name: item.name,
        asMovie: true,
      );
      if (!mounted) return;
      if (!opened) {
        waveToast(context, 'This video could not be opened in WAVE.');
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => const WaveMediaScreen(movie: true)),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: const Color(0xFFEAFEFF),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Open with WAVE', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: WaveColors.ink)),
              const SizedBox(height: 5),
              Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: WaveColors.muted)),
              const SizedBox(height: 14),
              WaveOptionTile(
                title: 'Play Now',
                subtitle: 'Open this audio in WAVE Music Player',
                icon: Icons.play_circle_fill_rounded,
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final opened = await WaveMediaPlayback.instance.openPath(
                    item.uri, name: item.name, asMovie: false,
                  );
                  if (!mounted) return;
                  if (!opened) {
                    waveToast(context, 'This audio could not be opened in WAVE.');
                    return;
                  }
                  await WaveMediaPlayback.instance.play();
                  if (!mounted) return;
                  await Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(builder: (_) => const WaveMediaScreen(movie: false, startNowPlaying: true)),
                  );
                },
              ),
              WaveOptionTile(
                title: 'Audio Share',
                subtitle: 'Start a nearby audio-sharing session',
                icon: Icons.headphones_rounded,
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final opened = await WaveMediaPlayback.instance.openPath(
                    item.uri, name: item.name, asMovie: false,
                  );
                  if (!mounted) return;
                  if (!opened) {
                    waveToast(context, 'This audio could not be opened in WAVE.');
                    return;
                  }
                  WaveFlow.start(context, WaveFeature.audio);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _settings() => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
  );
  void _resume(WaveSession s) => WaveFlow.resume(context, s);
  void _details(WaveSession s) => WaveFlow.details(context, s);
  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: current == 1,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop && current != 1) select(1);
    },
    child: Scaffold(
    body: WaveBackground(
      child: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              bottom: 87,
              child: PageView(
                controller: _pages,
                onPageChanged: _pageChanged,
                children: <Widget>[
                  WaveCallDialPage(
                    embedded: true,
                    onBack: () => select(1),
                  ),
                  WaveHomeScreen(
                    splashArrival: widget.splashArrival,
                    onAudio: () => WaveFlow.fromHome(
                      context,
                      WaveFeature.audio,
                      onExisting: () {
                        final currentAudio = WaveScope.of(context)
                            .activeFor(WaveFeature.audio);
                        if (currentAudio != null) _resume(currentAudio);
                      },
                    ),
                    onTranslate: () => WaveFlow.fromHome(
                      context,
                      WaveFeature.translation,
                      onExisting: () => select(2),
                    ),
                    onMusic: () => WaveFlow.musicLibrary(context),
                    onProfile: _settings,
                  ),
                  SessionsDashboardScreen(
                    onResume: _resume,
                    onDetails: _details,
                    onHistory: () => WaveFlow.history(context),
                  ),
                ].map((tab) => _RetainedWaveTab(child: tab)).toList(),
              ),
            ),
            Positioned(
              bottom: 15,
              left: 0,
              right: 0,
              child: Center(
                child: WaveGlassBottomNav(
                  selectedIndex: current,
                  onSelected: select,
                ),
              ),
            ),
            // Signed-in incoming-call watcher; native CallStyle notifications
            // are used when the app is backgrounded and the process is alive.
            const WaveCallIncomingMonitor(),
          ],
        ),
      ),
    ),
    ),
  );
}

class _RetainedWaveTab extends StatefulWidget {
  const _RetainedWaveTab({required this.child});

  final Widget child;

  @override
  State<_RetainedWaveTab> createState() => _RetainedWaveTabState();
}

class _RetainedWaveTabState extends State<_RetainedWaveTab>
    with AutomaticKeepAliveClientMixin<_RetainedWaveTab> {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
