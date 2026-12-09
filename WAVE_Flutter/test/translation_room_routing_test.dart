import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/features/translation_room/domain/entities/translation_room.dart';
import 'package:wave_flutter/features/translation_room/domain/services/language_group_router.dart';
import 'package:wave_flutter/features/translation_room/domain/services/relay_policy.dart';

void main() {
  TranslationRoom room({String source = 'ta', int capacity = 21}) =>
      TranslationRoom(
        id: 'WAVE-SECURE-ROOM',
        hostUserId: 'host',
        sourceLanguageCode: source,
        status: RoomLifecycle.live,
        createdAt: DateTime.utc(2026, 11, 22),
        capacity: capacity,
        members: {
          'host': TranslationRoomMember(
            userId: 'host',
            role: MemberRole.host,
            languageCode: source,
            transportState: ReceiverTransportState.onlineDirect,
            authorized: true,
            joinedAt: DateTime.utc(2026, 11, 22),
          ),
        },
      );

  TranslationRoomMember receiver(String id, String language) =>
      TranslationRoomMember(
        userId: id,
        role: MemberRole.receiver,
        languageCode: language,
        transportState: ReceiverTransportState.onlineDirect,
        authorized: true,
        joinedAt: DateTime.utc(2026, 11, 22),
      );

  test('same target language shares exactly one translation pipeline', () {
    final router = LanguageGroupRouter(room: room());
    router.join(receiver('en-1', 'en'));
    router.join(receiver('en-2', 'en'));
    router.join(receiver('en-3', 'en'));

    expect(router.groups['en']!.memberIds.length, 3);
    expect(router.requiredTranslationPipelines, 1);
  });

  test(
    'same-language receivers use source passthrough with no translation',
    () {
      final router = LanguageGroupRouter(room: room());
      for (var index = 0; index < 12; index++) {
        router.join(receiver('ta-$index', 'ta'));
      }

      expect(router.groups['ta']!.mode, LanguagePipelineMode.sourcePassthrough);
      expect(router.requiredTranslationPipelines, 0);
    },
  );

  test('twenty receivers are grouped, not translated per receiver', () {
    final router = LanguageGroupRouter(room: room());
    for (var i = 0; i < 3; i++) router.join(receiver('en-$i', 'en'));
    for (var i = 0; i < 12; i++) router.join(receiver('ta-$i', 'ta'));
    for (var i = 0; i < 4; i++) router.join(receiver('hi-$i', 'hi'));
    // Sinhala is a valid source/passthrough language but is not currently an
    // OpenAI realtime output target, so a Tamil->Sinhala join is rejected.
    expect(() => router.join(receiver('si-0', 'si')), throwsStateError);

    expect(router.groups['en']!.memberIds.length, 3);
    expect(router.groups['ta']!.memberIds.length, 12);
    expect(router.groups['hi']!.memberIds.length, 4);
    expect(router.requiredTranslationPipelines, 2);
  });

  test(
    'receiver language change updates groups and removes empty pipeline',
    () {
      final router = LanguageGroupRouter(room: room());
      router.join(receiver('listener', 'en'));
      expect(router.requiredTranslationPipelines, 1);
      router.changeLanguage('listener', 'ta');
      expect(router.groups.containsKey('en'), isFalse);
      expect(router.groups['ta']!.mode, LanguagePipelineMode.sourcePassthrough);
      expect(router.requiredTranslationPipelines, 0);
    },
  );

  test(
    'relay requires same room, language, authorization, health and capacity',
    () {
      final activeRoom = room();
      final offline = receiver(
        'offline',
        'en',
      ).copyWith(transportState: ReceiverTransportState.offlinePeer);
      const eligible = RelayCandidate(
        userId: 'relay',
        roomId: 'WAVE-SECURE-ROOM',
        languageCode: 'en',
        authorized: true,
        cloudStreamHealthy: true,
        connectedPeers: 1,
        capacity: 3,
      );
      expect(
        RelayPolicy.eligible(
          room: activeRoom,
          offlineReceiver: offline,
          candidate: eligible,
        ),
        isTrue,
      );
      expect(
        RelayPolicy.eligible(
          room: activeRoom,
          offlineReceiver: offline,
          candidate: const RelayCandidate(
            userId: 'wrong-language',
            roomId: 'WAVE-SECURE-ROOM',
            languageCode: 'hi',
            authorized: true,
            cloudStreamHealthy: true,
            connectedPeers: 0,
            capacity: 3,
          ),
        ),
        isFalse,
      );
    },
  );

  test('relay buffer deduplicates and restores packet order', () {
    final buffer = OrderedRelayBuffer<String>();
    expect(buffer.accept(2, 'two'), isEmpty);
    expect(buffer.accept(1, 'one'), ['one', 'two']);
    expect(buffer.accept(2, 'duplicate'), isEmpty);
    expect(buffer.accept(4, 'four'), isEmpty);
    expect(buffer.accept(3, 'three'), ['three', 'four']);
  });
  test('segmented gateway: 4 Tamil + 3 English + 3 Sinhala = 2 outputs', () {
    final router = LanguageGroupRouter(room:room(capacity:11),gatewayMode:true);
    for(var i=0;i<4;i++)router.join(receiver('ta-$i','ta'));
    for(var i=0;i<3;i++)router.join(receiver('en-$i','en'));
    for(var i=0;i<3;i++)router.join(receiver('si-$i','si'));
    expect(router.requiredTranslationPipelines,2);
    expect(router.groups['ta']!.memberIds.length,4);
    expect(router.groups['en']!.memberIds.length,3);
    expect(router.groups['si']!.memberIds.length,3);
    router.changeLanguage('en-0','si');
    expect(router.groups['si']!.memberIds.length,4);
    router.leave('en-1');
    router.leave('en-2');
    expect(router.groups.containsKey('en'),isFalse);
    expect(router.requiredTranslationPipelines,1);
  });

}
