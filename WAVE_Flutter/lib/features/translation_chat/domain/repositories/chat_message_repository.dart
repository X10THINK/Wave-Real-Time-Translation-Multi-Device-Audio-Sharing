import '../entities/chat_message.dart';

abstract interface class ChatMessageRepository {
  Stream<List<ChatMessage>> get changes;
  List<ChatMessage> get messages;

  Future<void> initialize();
  Future<void> enqueue({required String language, required String text});
  Future<void> nudge();
  Future<void> close();
}
