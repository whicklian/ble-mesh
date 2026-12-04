// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source of truth: packages/protocol/packet.schema.json
// Regenerate via: cd packages/protocol && npm run codegen

/// Shared protocol constants generated from `packet.schema.json`.
abstract final class ProtocolConstants {
  static const int companyId = 0xFFFF;
  static const int magicByte = 0xA1;
  static const int protocolVersion = 1;
  static const int rawBeaconVersion = 0;
  static const int rawBeaconLength = 16;
  static const int headerBytes = 16;
  static const int trailerBytes = 2;
  static const int overheadBytes = 18;
  static const int minV1PacketBytes = 18;
  static const int maxPayloadBytes = 233;
  static const int maxPacketBytes = 251;
  static const int legacyMaxManufacturerPayloadBytes = 27;
  static const int legacyMaxChunkPayloadBytes = 9;
  static const int defaultChunkSizeBytes = 180;
  static const int defaultTtl = 5;
  static const int maxTtl = 15;
  static const int hintBytes = 4;
  static const int publicKeyBytes = 32;
  static const String broadcastHintHex = 'ffffffff';
  static const int replayWindowMs = 300000;
  static const int maxRelayQueueSize = 256;
  static const int maxSeenCacheSize = 4096;

  static const int offsetMagic = 0;
  static const int offsetVersionFlags = 1;
  static const int offsetTtl = 2;
  static const int offsetHopCount = 3;
  static const int offsetMessageId = 4;
  static const int offsetChunkIndex = 8;
  static const int offsetChunkTotal = 9;
  static const int offsetRecipientHint = 10;
  static const int offsetPayloadLength = 14;
  static const int offsetCodecFlags = 15;
  static const int offsetPayload = 16;
}

/// Binary packet types defined in `packet.schema.json`.
enum PacketType {
  beacon(0),
  dm(1),
  broadcast(2),
  ack(3),
  keyAnnounce(4),
  ;

  const PacketType(this.code);
  final int code;

  static PacketType fromCode(int code) {
    for (final value in PacketType.values) {
      if (value.code == code) return value;
    }
    throw FormatException('Unknown PacketType code: $code');
  }
}

/// Payload codecs defined in `packet.schema.json`.
enum PacketCodec {
  rawUtf8(0),
  xchacha20Poly1305Sealed(1),
  ed25519Signed(2),
  ;

  const PacketCodec(this.code);
  final int code;

  static PacketCodec fromCode(int code) {
    for (final value in PacketCodec.values) {
      if (value.code == code) return value;
    }
    throw FormatException('Unknown PacketCodec code: $code');
  }
}
