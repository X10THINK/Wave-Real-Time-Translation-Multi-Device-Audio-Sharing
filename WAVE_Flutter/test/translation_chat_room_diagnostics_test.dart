import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/features/translation_chat/presentation/views/translation_chat_home.dart';
import 'package:wave_flutter/features/translation_broadcast/group_media_controller.dart';

void main() {
  test('Wi-Fi address failure is actionable and reveals no private data', () {
    final msg = describeRoomSetupError(
      PlatformException(
        code: 'WAVE_NATIVE',
        message: 'Connect this phone to reachable Wi-Fi, then retry',
      ),
      'Starting Host wifi room',
    );
    expect(msg, contains('No usable local Wi-Fi'));
    expect(msg, contains('Starting Host wifi room'));
  });

  test('UDP bind conflict explains port failure', () {
    expect(
      describeRoomSetupError(
        PlatformException(
          code: 'WAVE_NATIVE',
          message: 'bind failed: EADDRINUSE',
        ),
        'Starting Host wifi room',
      ),
      contains('UDP port is busy'),
    );
  });

  test('Arbitrary platform messages cannot leak session tokens or invites', () {
    final output = describeRoomSetupError(
      PlatformException(
        code: 'WAVE_NATIVE',
        message: 'token=private-token W6:WAVE1234#private-secret',
      ),
      'Starting Host wifi room',
    );
    expect(output, isNot(contains('private-token')));
    expect(output, isNot(contains('private-secret')));
    expect(output, contains('invitation'));
  });

  test('Existing WAVE session is distinguished from Wi-Fi failure', () {
    expect(
      describeRoomSetupError(
        StateError('A WAVE session is already active.'),
        'Checking existing WAVE session',
      ),
      contains('Another WAVE room is active'),
    );
  });
  test('Room setup reports missing gateway URL specifically', () {
    final msg = describeRoomSetupError(
      StateError('Secure Live Translation needs WAVE_LIVE_ROOM_MEDIA_URL.'),
      'Checking secure Translation gateway',
    );
    expect(msg, contains('gateway URL is missing or invalid'));
    expect(msg, isNot(contains('Room setup failed (StateError)')));
  });

  test('Donor live gateway is a secure websocket with room-live path', () {
    final uri = Uri.parse(GroupMediaConfiguration.endpoint);
    expect(GroupMediaConfiguration.configured, isTrue);
    expect(uri.scheme, 'wss');
    expect(uri.path, '/v1/room-live');
  });

}
