import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/features/translation/domain/services/caption_speech_accumulator.dart';

void main() {
  test('snapshot updates speak only the newly appended text', () {
    final value = CaptionSpeechAccumulator();
    value.addSnapshot('Hello');
    expect(value.takePending(), 'Hello');
    value.addSnapshot('Hello there');
    expect(value.takePending(), 'there');
  });

  test('duplicate snapshot does not enqueue duplicate speech', () {
    final value = CaptionSpeechAccumulator();
    value.addSnapshot('Vanakkam');
    value.takePending();
    value.addSnapshot('Vanakkam');
    expect(value.takePending(), isEmpty);
  });

  test('provider correction is treated as a fresh utterance', () {
    final value = CaptionSpeechAccumulator();
    value.addSnapshot('Good morning');
    value.takePending();
    value.addSnapshot('Good evening');
    expect(value.takePending(), 'Good evening');
  });

  test('delta packets are coalesced and bounded', () {
    final value = CaptionSpeechAccumulator();
    value.addDelta('Hello ');
    value.addDelta('world.');
    expect(value.takePending(), 'Hello world.');
    value.addDelta(List<String>.filled(2500, 'x').join());
    expect(value.takePending().length, 2400);
  });
}
