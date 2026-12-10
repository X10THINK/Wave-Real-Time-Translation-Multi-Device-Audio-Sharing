import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/core/theme/wave_theme.dart';
import 'package:wave_flutter/core/ui/wave_widgets.dart';
import 'package:wave_flutter/core/ui/wave_legacy_onboarding_widgets.dart';
import 'package:wave_flutter/features/intro/presentation/intro_screens.dart';

void main() {
  testWidgets('Glass Nav retains WAVE Calls, Home and Sessions',
      (tester) async {
    var selected = -1;
    await tester.pumpWidget(MaterialApp(
      theme: waveTheme(),
      home: Scaffold(body: Center(child: WaveGlassBottomNav(
        selectedIndex: 1,
        onSelected: (value) => selected = value,
      ))),
    ));
    expect(find.byIcon(Icons.phone_in_talk_rounded), findsOneWidget);
    expect(find.byIcon(Icons.home_rounded), findsOneWidget);
    expect(find.byIcon(Icons.sensors_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.sensors_rounded));
    expect(selected, 2);
  });

  testWidgets('Continue button omits decorative arrows and handles a tap',
      (tester) async {
    var pressed = 0;
    await tester.pumpWidget(MaterialApp(
      theme: waveTheme(),
      home: Scaffold(body: Center(child: WavePrimaryButton(
        title: 'Continue →',
        icon: Icons.arrow_forward_rounded,
        onPressed: () => pressed++,
      ))),
    ));
    expect(find.byIcon(Icons.arrow_forward_rounded), findsNothing);
    expect(find.text('Continue'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    expect(pressed, 1);
  });

  testWidgets('Disabled capsule button remains disabled', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: waveTheme(),
      home: const Scaffold(body: WavePrimaryButton(
        title: 'Unavailable', onPressed: null,
      )),
    ));
    expect(find.text('Unavailable'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Capsule selected source retains original tap handler',
      (tester) async {
    var selected = false;
    await tester.pumpWidget(MaterialApp(
      theme: waveTheme(),
      home: Scaffold(body: WaveOptionTile(
        title: 'Music Player',
        subtitle: 'Local media',
        icon: Icons.music_note,
        selected: true,
        onTap: () => selected = true,
      )),
    ));
    expect(tester.widget<WaveIconTile>(find.byType(WaveIconTile)).active, isTrue);
    await tester.tap(find.text('Music Player'));
    expect(selected, isTrue);
  });

  testWidgets('Secondary top-level pages reuse the original bottom bar',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: waveTheme(),
      home: const WavePage(
        title: 'Session History',
        showMainTabs: true,
        mainTabIndex: 2,
        children: [WaveNote('Session history')],
      ),
    ));
    expect(find.byType(WaveGlassBottomNav), findsOneWidget);
    expect(find.text('Session History'), findsOneWidget);
  });

  testWidgets('Onboarding shows its legacy cards and can continue after scrolling',
      (tester) async {
    var continued = false;
    await tester.pumpWidget(MaterialApp(
      theme: waveTheme(),
      home: WaveOnboardingScreen(onContinue: () => continued = true),
    ));
    expect(find.byType(WaveLegacyGlassCard), findsNWidgets(2));
    await tester.scrollUntilVisible(find.text('Get Started'), 200);
    expect(find.byType(WaveLegacyPrimaryButton), findsOneWidget);
    expect(find.text('Get Started'), findsOneWidget);
    await tester.tap(find.text('Get Started'));
    expect(continued, isTrue);
  });
}
