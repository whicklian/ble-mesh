import '../../../infrastructure/db/daos/message_dao.dart';
import '../domain/chat_message.dart';
import '../domain/chat_repository.dart';

class ChatRepositoryImpl implements ChatRepository {
  ChatRepositoryImpl(this._dao);
  final MessageDao _dao;

  @override
  Future<List<ChatMessage>> loadMessages({String? peerHintHex}) async {
    final rows = peerHintHex == null
        ? await _dao.listAll()
        : await _dao.listByPeer(peerHintHex);
    return rows
        .map(
          (r) => ChatMessage(
            id: r.id,
            messageId: r.messageId,
            peerHintHex: r.peerHintHex,
            isOutbound: r.direction == 'outbound',
            body: r.body,
            status: r.status,
            hopCount: r.hopCount,
            chunkTotal: r.chunkTotal,
            encrypted: r.encrypted,
            signatureVerified: r.verified,
            createdAtMs: r.createdAtMs,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<void> saveMessage(ChatMessage message) async {
    await _dao.insert(
      StoredMessageRow(
        id: message.id,
        messageId: message.messageId,
        peerHintHex: message.peerHintHex,
        direction: message.isOutbound ? 'outbound' : 'inbound',
        body: message.body,
        status: message.status,
        hopCount: message.hopCount,
        chunkTotal: message.chunkTotal,
        encrypted: message.encrypted,
        verified: message.signatureVerified,
        createdAtMs: message.createdAtMs,
      ),
    );
  }

  @override
  Future<void> markDeliveredOrBroadcast(int messageId, String status) =>
      _dao.updateStatus(messageId, status);

  @override
  Future<void> clearAll() => _dao.clear();
}
