/// Role-aware projection of encrypted WAVE caption state.
/// Each device sends its LOCAL language in the opposite direction.
class ChatDuplexRoute {
  const ChatDuplexRoute({required this.isHost, required this.hostSource});

  final bool isHost;
  final String hostSource;

  String get hostTarget => hostSource == 'Tamil' ? 'English' : 'Tamil';
  String get localSource => isHost ? hostSource : hostTarget;
  String get localTarget => isHost ? hostTarget : hostSource;
  String get incomingLanguage => isHost ? hostSource : hostTarget;
  String get outgoingCode => localTarget == 'Tamil' ? 'ta' : 'en';
  String get incomingCode => incomingLanguage == 'Tamil' ? 'ta' : 'en';

  ChatNativeCaption? read(Map<String, dynamic> state, int seenRevision) {
    final prefix = isHost ? 'translationReply' : 'translation';
    final revisionKey = isHost
        ? 'translationReplyRevision'
        : 'translationRevision';
    final revision = (state[revisionKey] as num?)?.toInt() ?? 0;
    if (revision <= seenRevision) return null;
    return ChatNativeCaption(
      revision: revision,
      text: state['${prefix}Text'] is String
          ? state['${prefix}Text'] as String
          : '',
      code: state['${prefix}Language'] is String
          ? state['${prefix}Language'] as String
          : '',
    );
  }
}

class ChatNativeCaption {
  const ChatNativeCaption({
    required this.revision,
    required this.text,
    required this.code,
  });
  final int revision;
  final String text;
  final String code;
}
