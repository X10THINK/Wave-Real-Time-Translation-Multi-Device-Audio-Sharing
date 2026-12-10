import '../entities/translation_room.dart';

class RelayCandidate {
  const RelayCandidate({
    required this.userId,
    required this.roomId,
    required this.languageCode,
    required this.authorized,
    required this.cloudStreamHealthy,
    required this.connectedPeers,
    required this.capacity,
  });
  final String userId;
  final String roomId;
  final String languageCode;
  final bool authorized;
  final bool cloudStreamHealthy;
  final int connectedPeers;
  final int capacity;
}

abstract final class RelayPolicy {
  static bool eligible({
    required TranslationRoom room,
    required TranslationRoomMember offlineReceiver,
    required RelayCandidate candidate,
  }) =>
      room.status != RoomLifecycle.closed &&
      offlineReceiver.authorized &&
      offlineReceiver.role == MemberRole.receiver &&
      candidate.authorized &&
      candidate.roomId == room.id &&
      candidate.languageCode == offlineReceiver.languageCode &&
      candidate.cloudStreamHealthy &&
      candidate.connectedPeers < candidate.capacity;
}

class OrderedRelayBuffer<T> {
  OrderedRelayBuffer({this.maxPending = 64});
  final int maxPending;
  final Map<int, T> _pending = {};
  int _next = 1;

  List<T> accept(int sequence, T packet) {
    if (sequence < _next || _pending.containsKey(sequence)) return const [];
    if (sequence > _next + maxPending) return const [];
    _pending[sequence] = packet;
    final output = <T>[];
    while (_pending.containsKey(_next)) {
      output.add(_pending.remove(_next) as T);
      _next++;
    }
    while (_pending.length > maxPending) {
      _pending.remove(_pending.keys.reduce((a, b) => a < b ? a : b));
    }
    return output;
  }

  void reset({int nextSequence = 1}) {
    _pending.clear();
    _next = nextSequence;
  }
}
