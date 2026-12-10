import 'dart:async';

import 'package:flutter/material.dart';
import 'core/navigation/main_shell.dart';
import 'core/config/wave_supabase.dart';
import 'features/auth/data/repositories/supabase_auth_repository.dart';
import 'features/auth/data/repositories/unconfigured_auth_repository.dart';
import 'features/auth/presentation/state/auth_scope.dart';
import 'features/auth/presentation/viewmodels/auth_view_model.dart';
import 'features/auth/presentation/views/login_screen.dart';
import 'core/theme/wave_theme.dart';
import 'core/theme/wave_appearance.dart';
import 'data/repositories/in_memory_session_repository.dart';
import 'features/intro/presentation/intro_screens.dart';
import 'features/wave_call/call_room_conflict.dart';
import 'state/wave_controller.dart';
import 'state/wave_scope.dart';

class WaveApp extends StatefulWidget {
  const WaveApp({super.key});
  @override
  State<WaveApp> createState() => _WaveAppState();
}

class _WaveAppState extends State<WaveApp> {
  late final WaveController controller;
  final appearance = WaveAppearanceStore();
  late final AuthViewModel authViewModel;
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    controller = WaveController(
      InMemorySessionRepository(),
      observeNative: true,
    );
    // Real Supabase authentication is optional to boot the free Audio Share app.
    authViewModel = AuthViewModel(const UnconfiguredAuthRepository());
    if (WaveSupabase.configured) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_initializeCloudAuth());
      });
    }
  }

  Future<void> _initializeCloudAuth() async {
    try {
      // Cloud auth is optional for Audio Share. Never block runApp or the
      // first frame while local preferences and the Home shell initialize.
      await WaveSupabase.client();
      if (!mounted) return;
      await authViewModel.useRepository(SupabaseAuthRepository());
    } catch (error) {
      // The app remains usable offline; sign-in can retry when configured.
      debugPrint('WAVE cloud authentication is unavailable: $error');
    }
  }

  @override
  void dispose() {
    appearance.dispose();
    controller.dispose();
    authViewModel.dispose();
    super.dispose();
  }

  void _replaceWith(Widget next) {
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    nav.pushReplacement(MaterialPageRoute<void>(builder: (_) => next));
  }

  Future<void> _finishSplash() async {
    await Future.wait([controller.restorePreferences(), appearance.restore()]);
    if (!mounted) return;
    if (controller.introCompleted) {
      _showHome(fromSplash: true);
    } else {
      _showOnboarding();
    }
  }

  void _showOnboarding() => _replaceWith(
    WaveOnboardingScreen(
      onContinue: () =>
          _replaceWith(WavePermissionsScreen(onContinue: _showHome)),
    ),
  );

  void _showHome({bool fromSplash = false}) {
    controller.completeIntro();
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    final animate = fromSplash && !MediaQuery.disableAnimationsOf(nav.context);
    final route = animate
        ? PageRouteBuilder<void>(
            transitionDuration: const Duration(milliseconds: 400),
            pageBuilder: (_, _, _) => const WaveMainShell(splashArrival: true),
            transitionsBuilder: (_, animation, _, child) {
              final fade = CurveTween(
                curve: const Interval(.15, 1, curve: Curves.easeOut),
              );
              final scale = animation.drive(
                Tween<double>(begin: .985, end: 1).chain(
                  CurveTween(curve: Curves.easeOutCubic),
                ),
              );
              return FadeTransition(
                opacity: animation.drive(fade),
                child: ScaleTransition(
                  scale: scale,
                  child: SlideTransition(
                    position: animation.drive(
                      Tween(
                        begin: const Offset(0, .018),
                        end: Offset.zero,
                      ).chain(CurveTween(curve: Curves.easeOutCubic)),
                    ),
                    child: child,
                  ),
                ),
              );
            },
          )
        : MaterialPageRoute<void>(builder: (_) => const WaveMainShell());
    nav.pushAndRemoveUntil(route, (_) => false);
  }

  // Settings uses the same real account system as the Translation entry gate.
  // Signing out does not prevent Audio Share or the existing Home from loading.
  Future<void> _openLogin({bool forTranslation = false}) async {
    final auth = authViewModel;
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    await nav.push<void>(
      MaterialPageRoute<void>(
        builder: (screenContext) => WaveLoginScreen(
          viewModel: auth,
          forTranslation: forTranslation,
          onAuthenticated: () {
            if (screenContext.mounted) Navigator.of(screenContext).pop();
          },
        ),
      ),
    );
  }

  Future<void> _signOut() async {
    await authViewModel.signOut();
  }

  @override
  Widget build(BuildContext context) {
    Widget app = WaveScope(
      controller: controller,
      child: WaveAppearanceScope(
        store: appearance,
        child: ListenableBuilder(
          listenable: appearance,
          builder: (context, _) {
            final settings = appearance.value;
            return MaterialApp(
              navigatorKey: navigatorKey,
              title: 'Wave',
              debugShowCheckedModeBanner: false,
              theme: waveTheme(settings),
              themeAnimationDuration: Duration.zero,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: settings.textScaler(
                    MediaQuery.textScalerOf(context),
                  ),
                ),
                child: Stack(
                  children: [
                    child!,
                    const Align(
                      alignment: Alignment.topCenter,
                      child: ResumeCallRoomBanner(),
                    ),
                  ],
                ),
              ),
              home: WaveSplashScreen(onFinished: _finishSplash),
            );
          },
        ),
      ),
    );
    return AuthScope(
      viewModel: authViewModel,
      onGoogleSignInRequested: () => _openLogin(),
      onEmailSignInRequested: () => _openLogin(),
      onSignOutRequested: _signOut,
      child: app,
    );
  }
}
