import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/features/wave_call/call_room_conflict.dart';

void main() {
  testWidgets('confirmation holds the same room until explicit resume', (tester) async {
    final methods = <String>[];
    var held = false;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('wave.native/events'), (_) async => null);
    messenger.setMockMethodCallHandler(const MethodChannel('wave.native/commands'), (call) async {
      methods.add(call.method);
      if (call.method == 'holdRoomForCall' || call.method == 'resumeHeldRoom') {
        expect(call.arguments['room'], 'WAVE1234');
        held = call.method == 'holdRoomForCall';
      }
      return {'running': true, 'room': 'WAVE1234', 'feature': 'audio',
        'host': true, 'callRoomHeld': held};
    });

    final manager = CallRoomConflict.instance;
    Object? lease;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        child: const Text('Call'),
        onPressed: () async { lease = await manager.prepare(context); },
      ),
    ))));
    await tester.tap(find.text('Call'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(held, isFalse);
    expect(methods, isNot(contains('holdRoomForCall')));

    await tester.tap(find.text('Call'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pause and continue'));
    await tester.pumpAndSettle();
    expect(held, isTrue);
    expect(manager.phase, CallRoomPhase.calling);
    await manager.finish(lease!);
    expect(held, isTrue);
    expect(manager.phase, CallRoomPhase.resumeAvailable);
    expect(methods, isNot(contains('resumeHeldRoom')));
    await manager.resume();
    expect(held, isFalse);
    expect(manager.phase, CallRoomPhase.idle);
  });
}
