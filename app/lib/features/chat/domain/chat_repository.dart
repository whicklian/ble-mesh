import 'chat_message.dart';

abstract interface class ChatRepository {
  Future<List<ChatMessage>> loadMessages({String? peerHintHex});
  Future<void> saveMessage(ChatMessage message);
  Future<void> markDeliveredOrBroadcast(int messageId, String status);
  Future<void> clearAll();
}
