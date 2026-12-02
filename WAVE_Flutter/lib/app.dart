import 'package:flutter/material.dart';
import 'core/navigation/main_shell.dart';
import 'core/theme/wave_theme.dart';
import 'data/repositories/in_memory_session_repository.dart';
import 'features/intro/presentation/intro_screens.dart';
import 'state/wave_controller.dart';
import 'state/wave_scope.dart';

class WaveApp extends StatefulWidget {
  const WaveApp({super.key});
  @override
  State<WaveApp> createState() => _WaveAppState();
}

class _WaveAppState extends State<WaveApp> {
  late final WaveController controller;
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    controller = WaveController(
      InMemorySessionRepository(),
      observeNative: true,
    );
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _replaceWith(Widget next) {
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    nav.pushReplacement(MaterialPageRoute<void>(builder: (_) => next));
  }

  Future<void> _finishSplash() async {
    await controller.restorePreferences();
    if (!mounted) return;
    if (controller.introCompleted) {
      _showHome();
    } else {
      _showOnboarding();
    }
  }

  void _showOnboarding() => _replaceWith(
    WaveOnboardingScreen(
      onContinue:
          () => _replaceWith(WavePermissionsScreen(onContinue: _showHome)),
    ),
  );

  void _showHome() {
    controller.completeIntro();
    navigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const WaveMainShell()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) => WaveScope(
    controller: controller,
    child: MaterialApp(
      navigatorKey: navigatorKey,
      title: 'Wave',
      debugShowCheckedModeBanner: false,
      theme: waveTheme(),
      home: WaveSplashScreen(onFinished: _finishSplash),
    ),
  );
}
