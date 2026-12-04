class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.messageId,
    required this.peerHintHex,
    required this.isOutbound,
    required this.body,
    required this.status,
    required this.hopCount,
    required this.chunkTotal,
    required this.encrypted,
    required this.signatureVerified,
    required this.createdAtMs,
  });

  final String id;
  final int messageId;
  final String peerHintHex;
  final bool isOutbound;
  final String body;
  final String status;
  final int hopCount;
  final int chunkTotal;
  final bool encrypted;
  final bool signatureVerified;
  final int createdAtMs;

  ChatMessage copyWith({String? status}) {
    return ChatMessage(
      id: id,
      messageId: messageId,
      peerHintHex: peerHintHex,
      isOutbound: isOutbound,
      body: body,
      status: status ?? this.status,
      hopCount: hopCount,
      chunkTotal: chunkTotal,
      encrypted: encrypted,
      signatureVerified: signatureVerified,
      createdAtMs: createdAtMs,
    );
  }
}
