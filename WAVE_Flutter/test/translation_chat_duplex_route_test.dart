import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/features/translation_chat/domain/services/chat_duplex_route.dart';

void main() {
  test('Tamil Host and English Receiver have inverse directions', () {
    const host = ChatDuplexRoute(isHost: true, hostSource: 'Tamil');
    const receiver = ChatDuplexRoute(isHost: false, hostSource: 'Tamil');
    expect(host.localSource, 'Tamil');
    expect(host.localTarget, 'English');
    expect(host.outgoingCode, 'en');
    expect(receiver.localSource, 'English');
    expect(receiver.localTarget, 'Tamil');
    expect(receiver.outgoingCode, 'ta');
    expect(host.incomingCode, receiver.outgoingCode);
    expect(receiver.incomingCode, host.outgoingCode);
  });

  test('English Host and Tamil Receiver invert directions', () {
    const host = ChatDuplexRoute(isHost: true, hostSource: 'English');
    const receiver = ChatDuplexRoute(isHost: false, hostSource: 'English');
    expect(host.outgoingCode, 'ta');
    expect(receiver.outgoingCode, 'en');
    expect(host.incomingCode, 'en');
    expect(receiver.incomingCode, 'ta');
  });

  test('Host receives reply state and Receiver receives forward state', () {
    const host = ChatDuplexRoute(isHost: true, hostSource: 'Tamil');
    const receiver = ChatDuplexRoute(isHost: false, hostSource: 'Tamil');
    final native = <String, dynamic>{
      'translationRevision': 5,
      'translationText': 'Hello.',
      'translationLanguage': 'en',
      'translationReplyRevision': 8,
      'translationReplyText': 'வணக்கம்.',
      'translationReplyLanguage': 'ta',
    };
    expect(host.read(native, 0)?.text, 'வணக்கம்.');
    expect(host.read(native, 8), isNull);
    expect(receiver.read(native, 0)?.text, 'Hello.');
    expect(receiver.read(native, 5), isNull);
    expect(host.read(native, 0)?.code, host.incomingCode);
    expect(receiver.read(native, 0)?.code, receiver.incomingCode);
  });

  test('Missing revisions and partial packets do not create messages', () {
    const host = ChatDuplexRoute(isHost: true, hostSource: 'Tamil');
    expect(host.read({'translationReplyText': 'text'}, 0), isNull);
    expect(host.read({'translationReplyRevision': 2}, 3), isNull);
  });
}
