import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/features/translation_chat/domain/services/chat_caption_assembler.dart';
import 'package:wave_flutter/features/translation_chat/presentation/views/translation_chat_home.dart';

void main() {
  test(
    'frozen cumulative caption snapshots never repeat previously sent text',
    () {
      final a = ChatCaptionAssembler();
      expect(a.observe('Hel'), isEmpty);
      expect(a.observe('Hello there.'), ['Hello there.']);
      expect(a.observe('Hello there.'), isEmpty);
      expect(a.observe('Hello there. How are'), isEmpty);
      expect(a.observe('Hello there. How are you?'), ['How are you?']);
      expect(a.flushIdle(), isEmpty);
    },
  );

  test('idle tail is forwarded once', () {
    final a = ChatCaptionAssembler();
    expect(a.observe('We are testing live audio'), isEmpty);
    expect(a.flushIdle(), ['We are testing live audio']);
    expect(a.flushIdle(), isEmpty);
    expect(a.observe('We are testing live audio'), isEmpty);
  });

  test('UTF-8 phrase is kept together and under Bluetooth limit', () {
    final a = ChatCaptionAssembler();
    expect(a.observe('வணக்கம் நண்பர்களே.'), ['வணக்கம் நண்பர்களே.']);
    expect(a.observe('வணக்கம் நண்பர்களே.'), isEmpty);
  });

  test(
    'rolling caption left truncation uses overlap and no duplicated output',
    () {
      final a = ChatCaptionAssembler();
      expect(a.observe('Hello friends. How are'), ['Hello friends.']);
      expect(a.observe('friends. How are you?'), ['How are you?']);
    },
  );

  test('unknown caption reset is not silently rebroadcast', () {
    final a = ChatCaptionAssembler();
    expect(a.observe('Hello world.'), ['Hello world.']);
    expect(a.observe('Unrelated text.'), isEmpty);
    expect(a.observedGap, isTrue);
  });

  test('secure W6 invitation needs room and cryptographic secret', () {
    final joined = parseSecureWaveInvite('W6:WAVE1234#abcdefghijklmNOPQR');
    expect(joined.room, 'WAVE1234');
    expect(joined.secret, 'abcdefghijklmNOPQR');
    expect(joined.hostSourceLanguage, isNull);

    final tamilHost = parseSecureWaveInvite(
      translationInviteWithHostLanguage(
        'W6:WAVE1234#abcdefghijklmNOPQR',
        'Tamil',
      ),
    );
    expect(tamilHost.hostSourceLanguage, 'Tamil');
    expect(tamilHost.secret, 'abcdefghijklmNOPQR');
    expect(joined.hostIp, isNull);
    expect(() => parseSecureWaveInvite('WAVE1234'), throwsFormatException);
    expect(
      () => parseSecureWaveInvite('W6:WAVE1234#123'),
      throwsFormatException,
    );
  });
}
