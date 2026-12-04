import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../mesh_core/crypto/hint.dart';
import '../../../mesh_core/framing/generated_protocol.dart';
import '../../../mesh_core/transport/ble_transport.dart';
import '../domain/chat_message.dart';
import '../domain/chat_repository.dart';

class ChatController extends ChangeNotifier {
  ChatController({
    required ChatRepository repository,
    required Stream<DeliveredMeshMessage> incomingMessages,
    required Future<int> Function(String text) onSendBroadcast,
    required Future<int> Function(String plaintext, Uint8List recipientPk) onSendDm,
    required Future<void> Function() onSendRawHello,
  })  : _repository = repository, // ignore: prefer_initializing_formals
        _onSendBroadcast = onSendBroadcast, // ignore: prefer_initializing_formals
        _onSendDm = onSendDm, // ignore: prefer_initializing_formals
        _onSendRawHello = onSendRawHello { // ignore: prefer_initializing_formals
    _sub = incomingMessages.listen(_handleIncoming);
  }

  final ChatRepository _repository;
  final Future<int> Function(String text) _onSendBroadcast;
  final Future<int> Function(String plaintext, Uint8List recipientPk) _onSendDm;
  final Future<void> Function() _onSendRawHello;

  StreamSubscription<DeliveredMeshMessage>? _sub;
  final List<ChatMessage> _messages = <ChatMessage>[];
  String _activePeerHintHex = ProtocolConstants.broadcastHintHex;
  bool _sending = false;
  String? _statusNotice;

  String get activePeerHintHex => _activePeerHintHex;
  bool get isBroadcastChannel =>
      _activePeerHintHex.toLowerCase() == ProtocolConstants.broadcastHintHex;
  bool get isSending => _sending;
  String? get statusNotice => _statusNotice;

  List<ChatMessage> get activeThreadMessages => _messages
      .where((m) => m.peerHintHex.toLowerCase() == _activePeerHintHex.toLowerCase())
      .toList(growable: false);

  Future<void> loadHistory() async {
    final loaded = await _repository.loadMessages();
    _messages
      ..clear()
      ..addAll(loaded);
    notifyListeners();
  }

  void selectThread(String peerHintHex) {
    _activePeerHintHex = peerHintHex.toLowerCase();
    notifyListeners();
  }

  Future<void> sendBroadcast(String text) async {
    final clean = text.trim();
    if (clean.isEmpty) return;
    _sending = true;
    notifyListeners();
    try {
      final msgId = await _onSendBroadcast(clean);
      final record = ChatMessage(
        id: 'out-$msgId',
        messageId: msgId,
        peerHintHex: ProtocolConstants.broadcastHintHex,
        isOutbound: true,
        body: clean,
        status: 'broadcast',
        hopCount: 0,
        chunkTotal: (clean.length / ProtocolConstants.defaultChunkSizeBytes).ceil().clamp(1, 255),
        encrypted: false,
        signatureVerified: false,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      _messages.add(record);
      await _repository.saveMessage(record);
    } finally {
      _sending = false;
      notifyListeners();
    }
  }

  Future<void> sendDirectMessage({
    required String plaintext,
    required Uint8List recipientPublicKey,
  }) async {
    final clean = plaintext.trim();
    if (clean.isEmpty) return;
    _sending = true;
    notifyListeners();
    try {
      final recipientHintHex = RecipientHint.deriveHex(recipientPublicKey);
      final msgId = await _onSendDm(clean, recipientPublicKey);
      final record = ChatMessage(
        id: 'out-$msgId',
        messageId: msgId,
        peerHintHex: recipientHintHex,
        isOutbound: true,
        body: clean,
        status: 'queued',
        hopCount: 0,
        chunkTotal: 1,
        encrypted: true,
        signatureVerified: true,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      _messages.add(record);
      await _repository.saveMessage(record);
    } finally {
      _sending = false;
      notifyListeners();
    }
  }

  Future<void> triggerQuickHelloBeacon() async {
    await _onSendRawHello();
    _statusNotice = 'Transmitted 16-byte Phase 1 HELLO beacon (0xFFFF / 0xA1)';
    notifyListeners();
  }

  Future<void> _handleIncoming(DeliveredMeshMessage msg) async {
    final threadHint = msg.packetType == PacketType.broadcast
        ? ProtocolConstants.broadcastHintHex
        : msg.senderHintHex.toLowerCase();
    final record = ChatMessage(
      id: 'in-${msg.messageId}',
      messageId: msg.messageId,
      peerHintHex: threadHint,
      isOutbound: false,
      body: msg.body,
      status: 'delivered',
      hopCount: msg.hopCount,
      chunkTotal: msg.chunkTotal,
      encrypted: msg.encrypted,
      signatureVerified: msg.signatureVerified,
      createdAtMs: msg.receivedAtMs,
    );
    _messages.add(record);
    await _repository.saveMessage(record);
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
