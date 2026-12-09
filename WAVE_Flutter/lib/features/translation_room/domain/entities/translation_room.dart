enum RoomLifecycle { lobby, live, reconnecting, closed }

enum MemberRole { host, receiver }

enum ReceiverTransportState {
  onlineDirect,
  onlineRelay,
  offlinePeer,
  connecting,
  reconnecting,
  disconnected,
}

enum LanguagePipelineMode { sourcePassthrough, realtimeTranslation }

class TranslationRoomMember {
  const TranslationRoomMember({
    required this.userId,
    required this.role,
    required this.languageCode,
    required this.transportState,
    required this.authorized,
    required this.joinedAt,
  });
  final String userId;
  final MemberRole role;
  final String languageCode;
  final ReceiverTransportState transportState;
  final bool authorized;
  final DateTime joinedAt;

  TranslationRoomMember copyWith({
    String? languageCode,
    ReceiverTransportState? transportState,
    bool? authorized,
  }) => TranslationRoomMember(
    userId: userId,
    role: role,
    languageCode: languageCode ?? this.languageCode,
    transportState: transportState ?? this.transportState,
    authorized: authorized ?? this.authorized,
    joinedAt: joinedAt,
  );
}

class TranslationRoom {
  const TranslationRoom({
    required this.id,
    required this.hostUserId,
    required this.sourceLanguageCode,
    required this.status,
    required this.createdAt,
    required this.capacity,
    required this.members,
  });
  final String id;
  final String hostUserId;
  final String sourceLanguageCode;
  final RoomLifecycle status;
  final DateTime createdAt;
  final int capacity;
  final Map<String, TranslationRoomMember> members;
}

class LanguageGroupSnapshot {
  const LanguageGroupSnapshot({
    required this.languageCode,
    required this.mode,
    required this.memberIds,
  });
  final String languageCode;
  final LanguagePipelineMode mode;
  final Set<String> memberIds;
}
