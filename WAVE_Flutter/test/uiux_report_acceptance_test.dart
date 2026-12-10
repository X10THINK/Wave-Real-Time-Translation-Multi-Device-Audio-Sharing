import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/core/theme/wave_theme.dart';
import 'package:wave_flutter/domain/models/wave_session.dart';
import 'package:wave_flutter/features/session_flow/presentation/setup_screens.dart';
import 'package:wave_flutter/features/translation_chat/presentation/views/translation_chat_home.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var wifiEnabled = true;
  var bluetoothEnabled = true;
  var openedWifiSettings = false;

  setUp(() {
    wifiEnabled = true;
    bluetoothEnabled = true;
    openedWifiSettings = false;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('wave.native/commands'),
      (call) async {
        switch (call.method) {
          case 'wifiReady':
            return wifiEnabled;
          case 'bluetoothReady':
            return bluetoothEnabled;
          case 'wifiSettings':
            openedWifiSettings = true;
            return true;
          default:
            return <String, dynamic>{'running': false, 'connected': 0};
        }
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('wave.native/events'),
      (_) async => null,
    );
  });

  testWidgets('Live Translation transfer cards navigate directly without Continue',
      (tester) async {
    TransferMethod? chosen;
    await tester.pumpWidget(MaterialApp(
      theme: waveTheme(),
      home: TransferMethodScreen(
        feature: WaveFeature.translation,
        onContinue: (method) => chosen = method,
      ),
    ));

    expect(find.text('Continue'), findsNothing);
    await tester.tap(find.text('Wi-Fi'));
    await tester.pumpAndSettle();
    expect(chosen, TransferMethod.wifi);
    expect(find.text('Continue'), findsNothing);
  });

  testWidgets('Wi-Fi prompt revalidates after returning from Android Settings',
      (tester) async {
    wifiEnabled = false;
    TransferMethod? chosen;
    await tester.pumpWidget(MaterialApp(
      theme: waveTheme(),
      home: TransferMethodScreen(
        feature: WaveFeature.audio,
        onContinue: (method) => chosen = method,
      ),
    ));

    await tester.tap(find.text('Wi-Fi'));
    await tester.pumpAndSettle();
    expect(find.text('Turn on Wi-Fi'), findsOneWidget);
    await tester.tap(find.text('Open Settings'));
    await tester.pumpAndSettle();
    expect(openedWifiSettings, isTrue);
    expect(chosen, isNull);

    wifiEnabled = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('Turn on Wi-Fi'), findsNothing);
    expect(chosen, TransferMethod.wifi);
  });

  test('Live Translation invitation parser accepts Host language/mode suffix', () {
    final secret = List<String>.filled(22, 'a').join();
    final invite = 'W6:ROOM1234#$secret~ta-b';
    final parsed = parseSecureWaveInvite(invite);
    expect(parsed.room, 'ROOM1234');
    expect(parsed.hostSourceLanguage, 'Tamil');
    expect(parsed.roomMode, 'broadcast');
  });
}
