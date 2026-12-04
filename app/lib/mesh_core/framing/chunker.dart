import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'generated_protocol.dart';
import 'packet.dart';

/// Result of splitting an arbitrary payload into bounded BLE mesh chunks.
class ChunkedMessage {
  const ChunkedMessage({
    required this.messageId,
    required this.packets,
  });

  final int messageId;
  final List<MeshPacket> packets;
}

/// Completed reassembly output once all chunks `0..chunkTotal-1` arrive.
class ReassembledMessage {
  const ReassembledMessage({
    required this.messageId,
    required this.packetType,
    required this.encrypted,
    required this.codec,
    required this.recipientHint,
    required this.chunkTotal,
    required this.maxHopCount,
    required this.payload,
  });

  final int messageId;
  final PacketType packetType;
  final bool encrypted;
  final PacketCodec codec;
  final Uint8List recipientHint;
  final int chunkTotal;
  final int maxHopCount;
  final Uint8List payload;

  String decodeUtf8() => utf8.decode(payload);
}

/// Splits payloads into BLE advertising packets and handles message IDs.
abstract final class MessageChunker {
  static final Random _rng = Random.secure();

  /// Generates a random non-zero uint32 message identifier.
  static int generateMessageId() {
    final value = _rng.nextInt(0x7FFFFFFF) + 1;
    return value & 0xFFFFFFFF;
  }

  /// Splits UTF-8 [text] into chunked [MeshPacket] frames.
  static List<MeshPacket> chunkText({
    required String text,
    required int messageId,
    required Uint8List recipientHint,
    PacketType packetType = PacketType.broadcast,
    bool encrypted = false,
    PacketCodec codec = PacketCodec.rawUtf8,
    int ttl = ProtocolConstants.defaultTtl,
    int priority = 1,
    int maxChunkPayload = ProtocolConstants.defaultChunkSizeBytes,
  }) {
    final bytes = Uint8List.fromList(utf8.encode(text));
    return chunkBytes(
      payload: bytes,
      messageId: messageId,
      recipientHint: recipientHint,
      packetType: packetType,
      encrypted: encrypted,
      codec: codec,
      ttl: ttl,
      priority: priority,
      maxChunkPayload: maxChunkPayload,
    );
  }

  /// Splits raw [payload] bytes into chunked [MeshPacket] frames.
  static List<MeshPacket> chunkBytes({
    required Uint8List payload,
    required int messageId,
    required Uint8List recipientHint,
    PacketType packetType = PacketType.dm,
    bool encrypted = true,
    PacketCodec codec = PacketCodec.xchacha20Poly1305Sealed,
    int ttl = ProtocolConstants.defaultTtl,
    int priority = 1,
    int maxChunkPayload = ProtocolConstants.defaultChunkSizeBytes,
  }) {
    if (maxChunkPayload < 1 || maxChunkPayload > ProtocolConstants.maxPayloadBytes) {
      throw PacketValidationException(
        PacketErrorCode.invalidBounds,
        'maxChunkPayload must be 1..${ProtocolConstants.maxPayloadBytes}, got $maxChunkPayload',
      );
    }
    if (payload.isEmpty) {
      return [
        MeshPacket(
          packetType: packetType,
          encrypted: encrypted,
          ttl: ttl,
          hopCount: 0,
          messageId: messageId,
          chunkIndex: 0,
          chunkTotal: 1,
          recipientHint: recipientHint,
          codec: codec,
          priority: priority,
          payload: Uint8List(0),
        ),
      ];
    }

    final totalChunks = (payload.length + maxChunkPayload - 1) ~/ maxChunkPayload;
    if (totalChunks > 255) {
      throw PacketValidationException(
        PacketErrorCode.invalidBounds,
        'Message exceeds max 255 chunks ($totalChunks chunks needed at $maxChunkPayload B/chunk)',
      );
    }

    final packets = <MeshPacket>[];
    for (var i = 0; i < totalChunks; i++) {
      final start = i * maxChunkPayload;
      final end = min(start + maxChunkPayload, payload.length);
      packets.add(
        MeshPacket(
          packetType: packetType,
          encrypted: encrypted,
          ttl: ttl,
          hopCount: 0,
          messageId: messageId,
          chunkIndex: i,
          chunkTotal: totalChunks,
          recipientHint: recipientHint,
          codec: codec,
          priority: priority,
          payload: payload.sublist(start, end),
        ),
      );
    }
    return packets;
  }
}

class _PendingAssembly {
  _PendingAssembly({
    required this.messageId,
    required this.chunkTotal,
    required this.packetType,
    required this.encrypted,
    required this.codec,
    required this.recipientHint,
    required this.createdAtMs,
  }) : chunks = List<Uint8List?>.filled(chunkTotal, null);

  final int messageId;
  final int chunkTotal;
  final PacketType packetType;
  final bool encrypted;
  final PacketCodec codec;
  final Uint8List recipientHint;
  final int createdAtMs;
  final List<Uint8List?> chunks;
  int receivedCount = 0;
  int maxHopCount = 0;

  bool addChunk(MeshPacket packet) {
    if (packet.chunkTotal != chunkTotal) return false;
    if (packet.hopCount > maxHopCount) {
      maxHopCount = packet.hopCount;
    }
    if (chunks[packet.chunkIndex] == null) {
      chunks[packet.chunkIndex] = packet.payload;
      receivedCount++;
    }
    return receivedCount == chunkTotal;
  }

  ReassembledMessage build() {
    var totalLen = 0;
    for (final chunk in chunks) {
      totalLen += chunk!.length;
    }
    final out = Uint8List(totalLen);
    var offset = 0;
    for (final chunk in chunks) {
      out.setRange(offset, offset + chunk!.length, chunk);
      offset += chunk.length;
    }
    return ReassembledMessage(
      messageId: messageId,
      packetType: packetType,
      encrypted: encrypted,
      codec: codec,
      recipientHint: recipientHint,
      chunkTotal: chunkTotal,
      maxHopCount: maxHopCount,
      payload: out,
    );
  }
}

/// Stateful out-of-order reassembly buffer with bounded capacity and expiry.
class ReassemblyBuffer {
  ReassemblyBuffer({
    this.maxPendingMessages = 128,
    this.reassemblyTimeoutMs = 60000,
  });

  final int maxPendingMessages;
  final int reassemblyTimeoutMs;
  final Map<int, _PendingAssembly> _pending = {};

  int get pendingMessageCount => _pending.length;

  /// Adds [packet] to the buffer. Returns [ReassembledMessage] once complete.
  ReassembledMessage? add(MeshPacket packet, {int? nowMs}) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    _evictExpired(now);

    if (packet.chunkTotal == 1) {
      return ReassembledMessage(
        messageId: packet.messageId,
        packetType: packet.packetType,
        encrypted: packet.encrypted,
        codec: packet.codec,
        recipientHint: packet.recipientHint,
        chunkTotal: 1,
        maxHopCount: packet.hopCount,
        payload: packet.payload,
      );
    }

    var assembly = _pending[packet.messageId];
    if (assembly == null) {
      if (_pending.length >= maxPendingMessages) {
        _evictOldest();
      }
      assembly = _PendingAssembly(
        messageId: packet.messageId,
        chunkTotal: packet.chunkTotal,
        packetType: packet.packetType,
        encrypted: packet.encrypted,
        codec: packet.codec,
        recipientHint: packet.recipientHint,
        createdAtMs: now,
      );
      _pending[packet.messageId] = assembly;
    }

    final completed = assembly.addChunk(packet);
    if (!completed) return null;

    _pending.remove(packet.messageId);
    return assembly.build();
  }

  /// Returns completion fraction (`0.0..1.0`) for an in-flight [messageId].
  double progressFor(int messageId) {
    final assembly = _pending[messageId];
    if (assembly == null) return 0.0;
    return assembly.receivedCount / assembly.chunkTotal;
  }

  void _evictExpired(int nowMs) {
    if (_pending.isEmpty) return;
    _pending.removeWhere((_, entry) => nowMs - entry.createdAtMs > reassemblyTimeoutMs);
  }

  void _evictOldest() {
    if (_pending.isEmpty) return;
    int? oldestKey;
    var oldestTs = 0x7FFFFFFFFFFFFFFF;
    for (final entry in _pending.entries) {
      if (entry.value.createdAtMs < oldestTs) {
        oldestTs = entry.value.createdAtMs;
        oldestKey = entry.key;
      }
    }
    if (oldestKey != null) {
      _pending.remove(oldestKey);
    }
  }

  void clear() => _pending.clear();
}
