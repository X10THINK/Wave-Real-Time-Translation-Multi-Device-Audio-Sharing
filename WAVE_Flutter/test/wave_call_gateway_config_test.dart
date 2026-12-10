import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/features/wave_call/wave_call_translated_media.dart';

void main() {
  test('Default WAVE build configures translated calls', () {
    expect(WaveCallTranslatedMedia.configured, isTrue);
  });
}
