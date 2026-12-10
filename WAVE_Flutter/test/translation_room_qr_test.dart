import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wave_flutter/core/config/wave_supabase.dart';
import 'package:wave_flutter/domain/models/wave_session.dart';
import 'package:wave_flutter/features/translation_broadcast/translation_group_room_screen.dart';

void main() {
  testWidgets('Closing or backing out of the room QR keeps the room active',
      (tester) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('wave.native/events'),
          (_) async => null,
        );
    const room = TranslationGroupRoomScreen(
      roomId: 'TEST001',
      method: TransferMethod.wifi,
      role: SessionRole.host,
      mode: 'broadcast',
      source: 'ta',
      target: 'en',
      roomProof: 'test-room-proof',
      capacity: 2,
      inviteCode: 'W6:TEST001#test-room-proof',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => TranslationGroupRoomScreen.show(context, room),
            child: const Text('Open room'),
          ),
        ),
      ),
    );
    try {
      await tester.tap(find.text('Open room'));
      await tester.pumpAndSettle();

      final qr = find.byTooltip('Show room QR');
      await tester.tap(qr);
      await tester.pumpAndSettle();
      expect(find.text('Secure WAVE room QR').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Secure WAVE room QR'), findsNothing);
      expect(qr.hitTestable(), findsOneWidget);
      expect(TranslationGroupRoomScreen.active, same(room));

      await tester.tap(qr);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Secure WAVE room QR'), findsNothing);
      expect(find.byTooltip('End session').hitTestable(), findsOneWidget);
      expect(TranslationGroupRoomScreen.active, same(room));

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Open room').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Open room'));
      await tester.pumpAndSettle();
      expect(qr.hitTestable(), findsOneWidget);
      expect(TranslationGroupRoomScreen.active, same(room));
    } finally {
      TranslationGroupRoomScreen.finish();
      await tester.pumpWidget(const SizedBox.shrink());
      if (WaveSupabase.configured) {
        Supabase.instance.client.auth.stopAutoRefresh();
      }
    }
  });
}
