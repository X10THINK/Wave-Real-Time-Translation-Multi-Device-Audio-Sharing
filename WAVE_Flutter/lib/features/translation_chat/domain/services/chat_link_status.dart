/// WAVE local transport truth: room running is NOT proof that a peer joined.
/// Pure projection of the existing native state; no new Bluetooth/LAN protocol.
enum ChatLinkPhase { stopped, waitingForPeer, connected }

class ChatLinkStatus {
  const ChatLinkStatus._(this.phase, this.verifiedPeers);

  final ChatLinkPhase phase;
  final int verifiedPeers;
  bool get connected => phase == ChatLinkPhase.connected;

  static ChatLinkStatus fromNative({
    required Map<String, dynamic> state,
    required String roomId,
    required bool isHost,
  }) {
    final validRoom =
        state['running'] == true &&
        state['room'] == roomId &&
        state['feature'] == 'translation' &&
        state['host'] == isHost;
    if (!validRoom) {
      return const ChatLinkStatus._(ChatLinkPhase.stopped, 0);
    }
    final rawPeers = (state['connected'] as num?)?.toInt() ?? 0;
    final peers = rawPeers < 0 ? 0 : rawPeers;
    final verified = isHost ? peers > 0 : state['joined'] == true;
    return ChatLinkStatus._(
      verified ? ChatLinkPhase.connected : ChatLinkPhase.waitingForPeer,
      peers,
    );
  }
}
