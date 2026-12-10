enum ChatDeliveryState { pending, delivered }

class ChatMessage {
  const ChatMessage({
    required this.clientMessageId,
    required this.roomId,
    required this.senderRole,
    required this.language,
    required this.text,
    required this.createdAt,
    required this.delivery,
  });

  final String clientMessageId;
  final String roomId;
  final String senderRole;
  final String language;
  final String text;
  final DateTime createdAt;
  final ChatDeliveryState delivery;

  ChatMessage copyWith({ChatDeliveryState? delivery}) => ChatMessage(
    clientMessageId: clientMessageId,
    roomId: roomId,
    senderRole: senderRole,
    language: language,
    text: text,
    createdAt: createdAt,
    delivery: delivery ?? this.delivery,
  );
}
