import 'package:flutter/services.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/core/navigation/main_shell.dart';
import 'package:wave_flutter/core/theme/wave_theme.dart';
import 'package:wave_flutter/core/ui/wave_widgets.dart';
import 'package:wave_flutter/data/repositories/in_memory_session_repository.dart';
import 'package:wave_flutter/state/wave_controller.dart';
import 'package:wave_flutter/state/wave_scope.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('wave.native/commands'),
          (call) async =>
              {'permissions', 'wifiReady'}.contains(call.method)
                  ? true
                  : <String, dynamic>{'running': false, 'connected': 0},
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('wave.native/events'),
          (call) async => null,
        );
  });
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });
  testWidgets('Home keeps Audio Share and has the Calls tab', (tester) async {
    final controller = WaveController(InMemorySessionRepository());
    await tester.pumpWidget(WaveScope(controller: controller,
      child: MaterialApp(theme: waveTheme(), home: const WaveMainShell())));
    expect(find.text('Audio Share'), findsWidgets);
    expect(find.text('Live Translate'), findsWidgets);
    expect(find.byType(WaveGlassBottomNav), findsOneWidget);
    expect(find.byIcon(Icons.phone_in_talk_rounded), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('new audio session requests method before role', (tester) async {
    final controller = WaveController(InMemorySessionRepository());
    await tester.pumpWidget(
      WaveScope(
        controller: controller,
        child: MaterialApp(theme: waveTheme(), home: const WaveMainShell()),
      ),
    );
    await tester.tap(find.text('Audio Share').first);
    await tester.pumpAndSettle();
    expect(find.text('Transfer Method'), findsOneWidget);
    expect(find.text('Select Your Role'), findsNothing);
    await tester.tap(find.text('Wi-Fi'));
    await tester.pumpAndSettle();
    expect(find.text('Select Your Role'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
