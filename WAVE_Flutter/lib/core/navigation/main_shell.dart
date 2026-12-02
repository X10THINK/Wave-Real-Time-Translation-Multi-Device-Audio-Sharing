import 'package:flutter/material.dart';
import '../../features/audio/presentation/audio_dashboard_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/sessions/presentation/sessions_dashboard_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/session_flow/flow_coordinator.dart';
import '../../domain/models/wave_session.dart';
import '../ui/wave_background.dart';
import '../ui/wave_widgets.dart';

class WaveMainShell extends StatefulWidget {
  const WaveMainShell({super.key});
  @override
  State<WaveMainShell> createState() => _WaveMainShellState();
}

class _WaveMainShellState extends State<WaveMainShell> {
  int current = 1; // Center Home is selected on first launch.
  void select(int next) => setState(() => current = next);
  void _settings() => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
  );
  void _resume(WaveSession s) => WaveFlow.resume(context, s);
  void _details(WaveSession s) => WaveFlow.details(context, s);
  @override
  Widget build(BuildContext context) => Scaffold(
    body: WaveBackground(
      child: SafeArea(
        child: Stack(
          children: [
            IndexedStack(
              index: current,
              children: [
                AudioDashboardScreen(
                  onStart:
                      () => WaveFlow.start(
                        context,
                        WaveFeature.audio,
                        forceNew: true,
                      ),
                  onResume: _resume,
                  onDetails: _details,
                ),
                WaveHomeScreen(
                  onAudio:
                      () => WaveFlow.fromHome(
                        context,
                        WaveFeature.audio,
                        onExisting: () => select(0),
                      ),
                  onTranslate:
                      () => WaveFlow.fromHome(
                        context,
                        WaveFeature.translation,
                        onExisting: () => select(2),
                      ),
                  onMusic: () => WaveFlow.musicLibrary(context),
                  onSessions: () => select(2),
                  onCreate: () => WaveFlow.chooseFeature(context),
                  onProfile: _settings,
                ),
                SessionsDashboardScreen(
                  onResume: _resume,
                  onDetails: _details,
                  onHistory: () => WaveFlow.history(context),
                ),
              ],
            ),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Center(
                child: WaveGlassBottomNav(
                  selectedIndex: current,
                  onSelected: select,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
