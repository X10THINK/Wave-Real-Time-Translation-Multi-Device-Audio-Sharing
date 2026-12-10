import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../../core/theme/wave_theme.dart';
import '../../../core/ui/wave_background.dart';
import '../../../core/ui/wave_widgets.dart';
import '../../../core/ui/wave_startup_brand.dart';
import '../../../core/ui/wave_legacy_onboarding_widgets.dart';
import '../../../core/theme/wave_legacy_onboarding_theme.dart';

class WaveSplashScreen extends StatefulWidget {
  const WaveSplashScreen({super.key, required this.onFinished});

  final Future<void> Function() onFinished;

  @override
  State<WaveSplashScreen> createState() => _WaveSplashScreenState();
}

class _WaveSplashScreenState extends State<WaveSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1050),
  );
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await widget.onFinished();
      if (!mounted) return;
      _loading = false;
      _wave.stop();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) || !_loading) {
      _wave.stop();
    } else if (!_wave.isAnimating) {
      _wave.repeat();
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: WaveBackground(
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, size) {
            final width = math.min(182.0, size.maxWidth * .57);
            final height = math.min(144.0, size.maxHeight * .33);
            return Stack(
              fit: StackFit.expand,
              children: [
                Align(
                  alignment: const Alignment(0, -.16),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        WaveStartupBrand(
                          inHeader: false,
                          animateArrival: true,
                          splashWidth: width,
                          splashHeight: height,
                        ),
                        const SizedBox(height: 9),
                        const Text(
                          'Audio Share  •  Live Translation',
                          style: TextStyle(
                            color: WaveColors.deepTeal,
                            fontSize: 13,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
                Align(
                  alignment: const Alignment(0, .62),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        label: 'Loading WAVE',
                        child: CustomPaint(
                          size: const Size(128, 20),
                          painter: _StartupWave(_wave),
                        ),
                      ),
                      SizedBox(height: math.min(32.0, size.maxHeight * .04)),
                      const Text(
                        'by ZAEROX',
                        style: TextStyle(
                          color: WaveColors.deepTeal,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 2.5,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _StartupWave extends CustomPainter {
  _StartupWave(this.phase) : super(repaint: phase);

  final Animation<double> phase;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    for (var step = 0; step <= 60; step++) {
      final t = step / 60;
      final envelope = math.sin(t * math.pi);
      final y =
          size.height / 2 +
          math.sin((t * 1.4 - phase.value) * 2 * math.pi) * 6.0 * envelope;
      final x = size.width * t;
      if (step == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 4.5
        ..shader = const LinearGradient(
          colors: [
            Colors.transparent,
            WaveColors.turquoise,
            WaveColors.teal,
            Colors.transparent,
          ],
          stops: [0, .23, .68, 1],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant _StartupWave oldDelegate) =>
      oldDelegate.phase != phase;
}

class WaveOnboardingScreen extends StatelessWidget {
  final VoidCallback onContinue;
  const WaveOnboardingScreen({super.key, required this.onContinue});
  @override
  Widget build(BuildContext context) => Theme(
    data: waveLegacyOnboardingTheme(),
    child: Scaffold(
      body: WaveBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: ListView(
              children: [
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Text(
                      'WAVE',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        color: WaveColors.deepTeal,
                      ),
                    ),
                    const SizedBox(height: 20),
                    TextButton(
                      onPressed: onContinue,
                      child: const Text('Skip'),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                const Text(
                  'Share Audio &\nConnect Locally',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 29,
                    height: 1.15,
                    fontWeight: FontWeight.w900,
                    color: WaveColors.ink,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Share music, movie audio or original speech with nearby listeners.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: WaveColors.muted,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 20),
                WaveLegacyGlassCard(
                  colors: const [Color(0xFFB0F8F5), Color(0xFFDEFAFF)],
                  child: Column(
                    children: [
                      Image.asset(
                        'assets/images/headphones.png',
                        height: 155,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Audio Share',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: WaveColors.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      const Text(
                        'Broadcast voice & music to listeners.',
                        style: TextStyle(color: WaveColors.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                WaveLegacyGlassCard(
                  child: Row(
                    children: [
                      Image.asset(
                        'assets/images/translate.png',
                        width: 83,
                        height: 75,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Live Translate',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: WaveColors.ink,
                              ),
                            ),
                            Text(
                              'Unavailable in this no-API edition.',
                              style: TextStyle(
                                color: WaveColors.muted,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                WaveLegacyPrimaryButton(
                  title: 'Get Started',
                  icon: Icons.arrow_forward_rounded,
                  onPressed: onContinue,
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class WavePermissionsScreen extends StatelessWidget {
  final VoidCallback onContinue;
  const WavePermissionsScreen({super.key, required this.onContinue});
  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Permission Setup',
    subtitle: 'Allow access only when each feature needs it.',
    back: false,
    children: [
      const SizedBox(height: 12),
      Row(
        children: [
          Image.asset('assets/images/wave_icon.png', width: 64, height: 64),
          const SizedBox(width: 14),
          const Expanded(
            child: Text(
              'Permissions are requested only when needed.',
              style: TextStyle(
                color: WaveColors.ink,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 24),
      WaveOptionTile(
        title: 'Microphone',
        subtitle: 'Requested when you start speaking.',
        icon: Icons.mic_rounded,
        onTap: () => waveToast(
          context,
          'Microphone permission is requested in the native audio integration.',
        ),
      ),
      WaveOptionTile(
        title: 'Bluetooth / Nearby',
        subtitle: 'Requested when Bluetooth is selected.',
        icon: Icons.bluetooth_rounded,
        onTap: () => waveToast(
          context,
          'Bluetooth access will be requested by the native connectivity service.',
        ),
      ),
      WaveOptionTile(
        title: 'Camera',
        subtitle: 'Requested when scanning a QR code.',
        icon: Icons.camera_alt_rounded,
        onTap: () => waveToast(
          context,
          'Camera permission is requested by the QR scanning plugin when used.',
        ),
      ),
      WaveOptionTile(
        title: 'Music Files',
        subtitle: 'Requested when you choose local music.',
        icon: Icons.library_music_rounded,
        onTap: () => waveToast(
          context,
          'Android file picker opens local audio and movie files when selected.',
        ),
      ),
      const SizedBox(height: 10),
      const WaveNote(
        'Android permission prompts appear only when needed. Background audio uses a visible ongoing foreground service notification.',
      ),
    ],
    footer: WavePrimaryButton(
      title: 'Continue to WAVE',
      icon: Icons.arrow_forward_rounded,
      onPressed: onContinue,
    ),
  );
}
