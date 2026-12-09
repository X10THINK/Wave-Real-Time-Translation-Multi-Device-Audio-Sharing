import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/features/translation/data/services/microphone_input.dart';

Uint8List _pcm(List<int> samples) {
  final bytes = Uint8List(samples.length * 2);
  final data = ByteData.sublistView(bytes);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(i * 2, samples[i], Endian.little);
  }
  return bytes;
}

double _rms(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  var energy = 0.0;
  final count = bytes.length ~/ 2;
  for (var i = 0; i < count; i++) {
    final value = data.getInt16(i * 2, Endian.little).toDouble();
    energy += value * value;
  }
  return math.sqrt(energy / count);
}

void main() {
  test('attenuates steady low-level room noise', () {
    final enhancer = PcmSpeechEnhancer();
    final noise = _pcm(List<int>.generate(1600, (i) => i.isEven ? 180 : -180));
    Uint8List result = noise;
    for (var i = 0; i < 8; i++) {
      result = enhancer.process(noise);
    }
    expect(_rms(result), lessThan(_rms(noise) * 0.2));
  });

  test('keeps a clear speech-level signal audible', () {
    final enhancer = PcmSpeechEnhancer();
    final speech = _pcm(
      List<int>.generate(
        1600,
        (i) => (5000 * math.sin(2 * math.pi * 220 * i / 16000)).round(),
      ),
    );
    final result = enhancer.process(speech);
    expect(result.length, speech.length);
    expect(_rms(result), greaterThan(1800));
  });
}
