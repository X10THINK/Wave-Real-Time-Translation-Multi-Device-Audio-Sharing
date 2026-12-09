import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/core/theme/wave_theme.dart';
import 'package:wave_flutter/features/wave_call/wave_call_ui.dart';

void main() {
  testWidgets('Aqua dialer uses reusable WAVE pearl actions', (tester) async {
    var selectedLanguage = false;
    await tester.pumpWidget(MaterialApp(
      theme: waveTheme(),
      home: Scaffold(body: Center(child: SizedBox(width: 340,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          WaveCallPill(text: 'Language', icon: Icons.language_rounded,
            onTap: () => selectedLanguage = true),
          const SizedBox(height: 18),
          const WaveCallPeer(number: '123456789012', status: 'Ringing…'),
        ]),
      ))),
    ));
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Ringing…'), findsOneWidget);
    await tester.tap(find.text('Language'));
    expect(selectedLanguage, isTrue);
  });

  testWidgets('Call control dock dispatches real callbacks', (tester) async {
    var bluetooth = false;
    var ended = false;
    var speaker = false;
    await tester.pumpWidget(MaterialApp(
      theme: waveTheme(),
      home: Scaffold(body: Center(child: WaveCallControlDock(
        onBluetooth: () => bluetooth = true,
        onEnd: () => ended = true,
        onSpeaker: () => speaker = true,
        speaker: false,
      ))),
    ));
    await tester.tap(find.byTooltip('Bluetooth settings'));
    await tester.tap(find.byTooltip('End call'));
    await tester.tap(find.byTooltip('Switch to speaker'));
    expect(bluetooth, isTrue);
    expect(ended, isTrue);
    expect(speaker, isTrue);
  });
}
