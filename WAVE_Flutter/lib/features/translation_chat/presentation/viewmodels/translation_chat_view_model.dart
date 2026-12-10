import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/entities/chat_message.dart';
import '../../domain/repositories/chat_message_repository.dart';

class TranslationChatViewModel extends ChangeNotifier {
  TranslationChatViewModel({
    required ChatMessageRepository repository,
    required this.localRole,
  }) : _repository = repository;

  final ChatMessageRepository _repository;
  final String localRole;
  StreamSubscription<List<ChatMessage>>? _subscription;
  List<ChatMessage> _incomingMessages = const [];
  List<ChatMessage> _allMessages = const [];
  bool _disposed = false;

  List<ChatMessage> get incomingMessages => _incomingMessages;
  List<ChatMessage> get allMessages => _allMessages;

  Future<void> initialize() async {
    _subscription = _repository.changes.listen(_accept);
    await _repository.initialize();
    _accept(_repository.messages);
  }

  Future<void> send({required String language, required String text}) =>
      _repository.enqueue(language: language, text: text);

  Future<void> reconnect() => _repository.nudge();

  void _accept(List<ChatMessage> messages) {
    _allMessages = List.unmodifiable(messages);
    _incomingMessages = List.unmodifiable(
      messages.where((message) => message.senderRole != localRole),
    );
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    unawaited(_repository.close());
    super.dispose();
  }
}
