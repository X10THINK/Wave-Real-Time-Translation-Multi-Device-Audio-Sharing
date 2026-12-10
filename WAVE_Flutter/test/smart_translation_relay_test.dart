import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/features/translation_broadcast/smart_translation_relay.dart';

void main() {
  test('direct media stays primary, then reclaims delivery after recovery', () {
    var now = 0;
    final delivery = TranslationDelivery(elapsedMs: () => now)..reset();
    expect(delivery.accept('stream', 1, relayed: false), isTrue);
    expect(delivery.accept('stream', 2, relayed: true), isFalse);
    now = 2100;
    expect(delivery.accept('stream', 2, relayed: true), isTrue);
    expect(delivery.usingRelay, isTrue);
    expect(delivery.accept('stream', 2, relayed: false), isFalse);
    now = 2200;
    expect(delivery.accept('stream', 3, relayed: false), isTrue);
    expect(delivery.usingRelay, isFalse);
    expect(delivery.accept('stream', 4, relayed: true), isFalse);
  });

  test('earlier epochs and duplicate sequences cannot replay audio', () {
    final delivery = TranslationDelivery(elapsedMs: () => 0)..reset();
    expect(delivery.accept('first', 4, relayed: false), isTrue);
    expect(delivery.accept('second', 1, relayed: false), isTrue);
    expect(delivery.accept('first', 100, relayed: false), isFalse);
    expect(delivery.accept('second', 1, relayed: false), isFalse);
    expect(delivery.accept('second', 2, relayed: false), isTrue);
  });
}
