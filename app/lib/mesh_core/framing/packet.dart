import 'dart:convert';
import 'dart:typed_data';

import 'generated_protocol.dart';

/// Machine-readable framing validation error codes.
enum PacketErrorCode {
  invalidLength,
  invalidMagic,
  invalidVersion,
  invalidCrc,
  invalidBounds,
  invalidHint,
}

/// Exception thrown when encoding or decoding malformed BLE mesh frames.
class PacketValidationException implements Exception {
  const PacketValidationException(this.code, this.message);

  final PacketErrorCode code;
  final String message;

  @override
  String toString() => 'PacketValidationException(${code.name}): $message';
}

/// Computes standard CRC-16-CCITT-FALSE (`poly = 0x1021`, `init = 0xFFFF`).
int computeCrc16Ccitt(Uint8List data, [int start = 0, int? end]) {
  final stop = end ?? data.length;
  var crc = 0xFFFF;
  for (var i = start; i < stop; i++) {
    crc ^= (data[i] & 0xFF) << 8;
    for (var bit = 0; bit < 8; bit++) {
      if ((crc & 0x8000) != 0) {
        crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
      } else {
        crc = (crc << 1) & 0xFFFF;
      }
    }
  }
  return crc;
}

/// Computes CRC-8-CCITT (`poly = 0x07`, `init = 0x00`) for 16-byte raw beacons.
int computeCrc8Ccitt(Uint8List data, [int start = 0, int? end]) {
  final stop = end ?? data.length;
  var crc = 0x00;
  for (var i = start; i < stop; i++) {
    crc ^= data[i] & 0xFF;
    for (var bit = 0; bit < 8; bit++) {
      if ((crc & 0x80) != 0) {
        crc = ((crc << 1) ^ 0x07) & 0xFF;
      } else {
        crc = (crc << 1) & 0xFF;
      }
    }
  }
  return crc;
}

/// Formats bytes as lowercase hexadecimal.
String bytesToHex(Uint8List bytes) {
  final buffer = StringBuffer();
  for (final b in bytes) {
    buffer.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

/// Parses lowercase/uppercase hexadecimal string to [Uint8List].
Uint8List hexToBytes(String hex) {
  final cleaned = hex.trim();
  if (cleaned.length.isOdd) {
    throw const PacketValidationException(
      PacketErrorCode.invalidHint,
      'Hex string length must be even',
    );
  }
  final out = Uint8List(cleaned.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    final parsed = int.tryParse(cleaned.substring(i * 2, i * 2 + 2), radix: 16);
    if (parsed == null) {
      throw const PacketValidationException(
        PacketErrorCode.invalidHint,
        'Hex string contains non-hex characters',
      );
    }
    out[i] = parsed;
  }
  return out;
}

/// Phase 1 16-byte raw BLE manufacturer payload beacon (`version = 0`).
class RawBeaconFrame {
  RawBeaconFrame({
    required this.sequence,
    required Uint8List senderTag,
    required Uint8List payload,
  })  : senderTag = Uint8List.fromList(senderTag),
        payload = Uint8List.fromList(payload) {
    if (senderTag.length != 6) {
      throw const PacketValidationException(
        PacketErrorCode.invalidBounds,
        'RawBeaconFrame senderTag must be exactly 6 bytes',
      );
    }
    if (payload.length != 5) {
      throw const PacketValidationException(
        PacketErrorCode.invalidBounds,
        'RawBeaconFrame payload must be exactly 5 bytes',
      );
    }
    if (sequence < 0 || sequence > 0xFFFF) {
      throw const PacketValidationException(
        PacketErrorCode.invalidBounds,
        'RawBeaconFrame sequence must fit in uint16',
      );
    }
  }

  /// Convenience factory for Phase 1 hardcoded `HELLO` round-trip verification.
  factory RawBeaconFrame.hello({
    int sequence = 1,
    Uint8List? senderTag,
    String text = 'HELLO',
  }) {
    final tag = senderTag ?? Uint8List.fromList([0xB1, 0xE0, 0x01, 0x02, 0x03, 0x04]);
    final rawText = utf8.encode(text);
    final padded = Uint8List(5);
    for (var i = 0; i < 5 && i < rawText.length; i++) {
      padded[i] = rawText[i];
    }
    return RawBeaconFrame(sequence: sequence, senderTag: tag, payload: padded);
  }

  final int sequence;
  final Uint8List senderTag;
  final Uint8List payload;

  String get payloadAscii => utf8.decode(payload, allowMalformed: true).replaceAll('\x00', '');
  String get senderTagHex => bytesToHex(senderTag);
}

/// Zero-knowledge header projection safe to log or inspect on relay nodes.
class PacketHeaderView {
  const PacketHeaderView({
    required this.magic,
    required this.version,
    required this.encrypted,
    required this.packetType,
    required this.ttl,
    required this.hopCount,
    required this.messageId,
    required this.chunkIndex,
    required this.chunkTotal,
    required this.recipientHintHex,
    required this.payloadLength,
    required this.priority,
    required this.codec,
    required this.totalBytes,
  });

  final int magic;
  final int version;
  final bool encrypted;
  final PacketType packetType;
  final int ttl;
  final int hopCount;
  final int messageId;
  final int chunkIndex;
  final int chunkTotal;
  final String recipientHintHex;
  final int payloadLength;
  final int priority;
  final PacketCodec codec;
  final int totalBytes;

  String get dedupKey => '$messageId:$chunkIndex';

  Map<String, Object> toDiagnosticMap() => {
        'magic': '0x${magic.toRadixString(16).toUpperCase().padLeft(2, '0')}',
        'version': version,
        'encrypted': encrypted,
        'type': packetType.name,
        'ttl': ttl,
        'hopCount': hopCount,
        'messageId': messageId,
        'chunk': '${chunkIndex + 1}/$chunkTotal',
        'recipientHint': recipientHintHex,
        'payloadBytes': payloadLength,
        'priority': priority,
        'codec': codec.name,
        'totalBytes': totalBytes,
      };
}

/// Version 1 binary BLE mesh packet (`18..251` bytes).
class MeshPacket {
  MeshPacket({
    this.magic = ProtocolConstants.magicByte,
    this.version = ProtocolConstants.protocolVersion,
    required this.packetType,
    required this.encrypted,
    this.ttl = ProtocolConstants.defaultTtl,
    this.hopCount = 0,
    required this.messageId,
    required this.chunkIndex,
    required this.chunkTotal,
    required Uint8List recipientHint,
    required this.codec,
    this.priority = 1,
    required Uint8List payload,
  })  : recipientHint = Uint8List.fromList(recipientHint),
        payload = Uint8List.fromList(payload) {
    validateFields();
  }

  final int magic;
  final int version;
  final PacketType packetType;
  final bool encrypted;
  final int ttl;
  final int hopCount;
  final int messageId;
  final int chunkIndex;
  final int chunkTotal;
  final Uint8List recipientHint;
  final PacketCodec codec;
  final int priority;
  final Uint8List payload;

  String get recipientHintHex => bytesToHex(recipientHint);
  String get dedupKey => '$messageId:$chunkIndex';
  int get totalBytes => ProtocolConstants.overheadBytes + payload.length;

  void validateFields() {
    if (magic != ProtocolConstants.magicByte) {
      throw PacketValidationException(
        PacketErrorCode.invalidMagic,
        'Expected magic 0x${ProtocolConstants.magicByte.toRadixString(16)}, got $magic',
      );
    }
    if (version != ProtocolConstants.protocolVersion) {
      throw PacketValidationException(
        PacketErrorCode.invalidVersion,
        'Unsupported packet version: $version',
      );
    }
    if (ttl < 0 || ttl > ProtocolConstants.maxTtl) {
      throw PacketValidationException(
        PacketErrorCode.invalidBounds,
        'TTL out of bounds (0..${ProtocolConstants.maxTtl}): $ttl',
      );
    }
    if (hopCount < 0 || hopCount > ProtocolConstants.maxTtl) {
      throw PacketValidationException(
        PacketErrorCode.invalidBounds,
        'hopCount out of bounds (0..${ProtocolConstants.maxTtl}): $hopCount',
      );
    }
    if (messageId < 0 || messageId > 0xFFFFFFFF) {
      throw PacketValidationException(
        PacketErrorCode.invalidBounds,
        'messageId must be uint32: $messageId',
      );
    }
    if (chunkTotal < 1 || chunkTotal > 255) {
      throw PacketValidationException(
        PacketErrorCode.invalidBounds,
        'chunkTotal must be 1..255: $chunkTotal',
      );
    }
    if (chunkIndex < 0 || chunkIndex >= chunkTotal) {
      throw PacketValidationException(
        PacketErrorCode.invalidBounds,
        'chunkIndex ($chunkIndex) must be < chunkTotal ($chunkTotal)',
      );
    }
    if (recipientHint.length != ProtocolConstants.hintBytes) {
      throw PacketValidationException(
        PacketErrorCode.invalidHint,
        'recipientHint must be ${ProtocolConstants.hintBytes} bytes',
      );
    }
    if (priority < 0 || priority > 3) {
      throw PacketValidationException(
        PacketErrorCode.invalidBounds,
        'priority must be 0..3: $priority',
      );
    }
    if (payload.length > ProtocolConstants.maxPayloadBytes) {
      throw PacketValidationException(
        PacketErrorCode.invalidBounds,
        'Payload exceeds ${ProtocolConstants.maxPayloadBytes} bytes: ${payload.length}',
      );
    }
  }

  PacketHeaderView toHeaderView() => PacketHeaderView(
        magic: magic,
        version: version,
        encrypted: encrypted,
        packetType: packetType,
        ttl: ttl,
        hopCount: hopCount,
        messageId: messageId,
        chunkIndex: chunkIndex,
        chunkTotal: chunkTotal,
        recipientHintHex: recipientHintHex,
        payloadLength: payload.length,
        priority: priority,
        codec: codec,
        totalBytes: totalBytes,
      );

  MeshPacket copyWith({
    int? ttl,
    int? hopCount,
    int? priority,
    Uint8List? payload,
  }) {
    return MeshPacket(
      magic: magic,
      version: version,
      packetType: packetType,
      encrypted: encrypted,
      ttl: ttl ?? this.ttl,
      hopCount: hopCount ?? this.hopCount,
      messageId: messageId,
      chunkIndex: chunkIndex,
      chunkTotal: chunkTotal,
      recipientHint: recipientHint,
      codec: codec,
      priority: priority ?? this.priority,
      payload: payload ?? this.payload,
    );
  }
}
