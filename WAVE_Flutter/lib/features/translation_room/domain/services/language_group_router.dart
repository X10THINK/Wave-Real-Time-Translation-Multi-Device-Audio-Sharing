import '../entities/room_language.dart';
import '../entities/translation_room.dart';

class LanguageGroupRouter {
  LanguageGroupRouter({required this.room, this.gatewayMode = false});

  TranslationRoom room;
  /// Group WSS gateway supports Tamil, English and Sinhala segmented output.
  /// The separate OpenAI Realtime target list is intentionally unchanged.
  final bool gatewayMode;

  bool supportsTarget(String code) {
    if (code == room.sourceLanguageCode) return true;
    if (gatewayMode) return const {'ta', 'en', 'si'}.contains(code);
    return RoomLanguageCatalog.byCode(code).realtimeOutput;
  }

  Map<String, LanguageGroupSnapshot> get groups {
    final grouped = <String, Set<String>>{};
    for (final member in room.members.values) {
      if (member.role != MemberRole.receiver || !member.authorized) continue;
      grouped
          .putIfAbsent(member.languageCode, () => <String>{})
          .add(member.userId);
    }
    return {
      for (final entry in grouped.entries)
        entry.key: LanguageGroupSnapshot(
          languageCode: entry.key,
          mode: entry.key == room.sourceLanguageCode
              ? LanguagePipelineMode.sourcePassthrough
              : LanguagePipelineMode.realtimeTranslation,
          memberIds: Set.unmodifiable(entry.value),
        ),
    };
  }

  int get requiredTranslationPipelines => groups.values
      .where((group) => group.mode == LanguagePipelineMode.realtimeTranslation)
      .length;

  void join(TranslationRoomMember member) {
    if (!member.authorized)
      throw StateError('Room membership is not authorized');
    if (room.status == RoomLifecycle.closed) throw StateError('Room is closed');
    if (room.members.length >= room.capacity) throw StateError('Room is full');
    RoomLanguageCatalog.byCode(member.languageCode);
    if (!supportsTarget(member.languageCode)) {
      throw StateError(
        'Selected language is not available as translated output',
      );
    }
    room = TranslationRoom(
      id: room.id,
      hostUserId: room.hostUserId,
      sourceLanguageCode: room.sourceLanguageCode,
      status: room.status,
      createdAt: room.createdAt,
      capacity: room.capacity,
      members: {...room.members, member.userId: member},
    );
  }

  void leave(String userId) {
    if (userId == room.hostUserId) {
      throw StateError('Only the Host may close a translation room');
    }
    if (!room.members.containsKey(userId)) return;
    final updated = {...room.members}..remove(userId);
    room = TranslationRoom(
      id:room.id,hostUserId:room.hostUserId,
      sourceLanguageCode:room.sourceLanguageCode,status:room.status,
      createdAt:room.createdAt,capacity:room.capacity,members:updated,
    );
  }

  void changeLanguage(String userId, String languageCode) {
    final member = room.members[userId];
    if (member == null ||
        member.role != MemberRole.receiver ||
        !member.authorized) {
      throw StateError('Authorized receiver membership required');
    }
    RoomLanguageCatalog.byCode(languageCode);
    if (!supportsTarget(languageCode)) {
      throw StateError(
        'Selected language is not available as translated output',
      );
    }
    room = TranslationRoom(
      id: room.id,
      hostUserId: room.hostUserId,
      sourceLanguageCode: room.sourceLanguageCode,
      status: room.status,
      createdAt: room.createdAt,
      capacity: room.capacity,
      members: {
        ...room.members,
        userId: member.copyWith(languageCode: languageCode),
      },
    );
  }
}
