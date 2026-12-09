import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/features/wave_call/wave_call_api.dart';

void main() {
  test('WAVE Numbers have twelve decimal digits and no leading zero', () {
    expect(isValidWaveNumber('123456789012'), isTrue);
    expect(isValidWaveNumber('023456789012'), isFalse);
    expect(isValidWaveNumber('12345678901'), isFalse);
    expect(isValidWaveNumber('1234567890123'), isFalse);
    expect(isValidWaveNumber('12345678901a'), isFalse);
  });
}
