import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/features/translation_chat/domain/services/chat_link_status.dart';

Map<String, dynamic> room({
  bool host = true,
  bool running = true,
  bool joined = false,
  int peers = 0,
  String id = 'WAVE1234',
  String feature = 'translation',
}) => {
  'host': host,
  'running': running,
  'joined': joined,
  'connected': peers,
  'room': id,
  'feature': feature,
};

void main() {
  test('Host running with zero peers is waiting, NOT connected', () {
    final s = ChatLinkStatus.fromNative(
      state: room(),
      roomId: 'WAVE1234',
      isHost: true,
    );
    expect(s.phase, ChatLinkPhase.waitingForPeer);
    expect(s.connected, isFalse);
    expect(s.verifiedPeers, 0);
  });

  test('Host connected requires native verified peer count', () {
    final s = ChatLinkStatus.fromNative(
      state: room(peers: 1),
      roomId: 'WAVE1234',
      isHost: true,
    );
    expect(s.phase, ChatLinkPhase.connected);
    expect(s.verifiedPeers, 1);
  });

  test('Receiver needs authenticated joined state, not paired count', () {
    final pending = ChatLinkStatus.fromNative(
      state: room(host: false, joined: false, peers: 1),
      roomId: 'WAVE1234',
      isHost: false,
    );
    expect(pending.connected, isFalse);
    final joined = ChatLinkStatus.fromNative(
      state: room(host: false, joined: true, peers: 1),
      roomId: 'WAVE1234',
      isHost: false,
    );
    expect(joined.connected, isTrue);
  });

  test('Stale rooms, wrong feature and stopped native never connect', () {
    for (final snapshot in [
      room(id: 'WAVE2222', peers: 1),
      room(feature: 'audio', peers: 1),
      room(running: false, peers: 1),
      room(host: false, joined: true, peers: 1),
    ]) {
      expect(
        ChatLinkStatus.fromNative(
          state: snapshot,
          roomId: 'WAVE1234',
          isHost: true,
        ).phase,
        ChatLinkPhase.stopped,
      );
    }
  });

  test('Disconnected receiver returns to waiting while room runs', () {
    final status = ChatLinkStatus.fromNative(
      state: room(host: false),
      roomId: 'WAVE1234',
      isHost: false,
    );
    expect(status.phase, ChatLinkPhase.waitingForPeer);
  });
}
