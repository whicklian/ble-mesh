import 'dart:typed_data';

import 'generated_protocol.dart';
import 'packet.dart';

/// Binary encoder/decoder for Phase 1 raw beacons and v1 BLE mesh packets.
abstract final class PacketSerializer {
  /// Encodes a Phase 1 16-byte [RawBeaconFrame] with trailing CRC-8.
  static Uint8List encodeRawBeacon(RawBeaconFrame beacon) {
    final out = Uint8List(ProtocolConstants.rawBeaconLength);
    out[0] = ProtocolConstants.magicByte;
    out[1] = 0x00; // version 0 raw beacon
    out[2] = (beacon.sequence >> 8) & 0xFF;
    out[3] = beacon.sequence & 0xFF;
    out.setRange(4, 10, beacon.senderTag);
    out.setRange(10, 15, beacon.payload);
    out[15] = computeCrc8Ccitt(out, 0, 15);
    return out;
  }

  /// Decodes and validates a 16-byte Phase 1 [RawBeaconFrame].
  static RawBeaconFrame decodeRawBeacon(Uint8List bytes) {
    if (bytes.length != ProtocolConstants.rawBeaconLength) {
      throw PacketValidationException(
        PacketErrorCode.invalidLength,
        'Raw beacon must be ${ProtocolConstants.rawBeaconLength} bytes, got ${bytes.length}',
      );
    }
    if (bytes[0] != ProtocolConstants.magicByte) {
      throw PacketValidationException(
        PacketErrorCode.invalidMagic,
        'Invalid beacon magic byte: 0x${bytes[0].toRadixString(16)}',
      );
    }
    final version = (bytes[1] >> 4) & 0x0F;
    if (version != ProtocolConstants.rawBeaconVersion) {
      throw PacketValidationException(
        PacketErrorCode.invalidVersion,
        'Expected raw beacon version 0, got $version',
      );
    }
    final expectedCrc = computeCrc8Ccitt(bytes, 0, 15);
    if (bytes[15] != expectedCrc) {
      throw PacketValidationException(
        PacketErrorCode.invalidCrc,
        'Raw beacon CRC-8 mismatch (expected $expectedCrc, got ${bytes[15]})',
      );
    }
    final sequence = (bytes[2] << 8) | bytes[3];
    return RawBeaconFrame(
      sequence: sequence,
      senderTag: bytes.sublist(4, 10),
      payload: bytes.sublist(10, 15),
    );
  }

  /// Encodes a v1 [MeshPacket] into wire bytes (`18 + payload.length`).
  static Uint8List encode(MeshPacket packet) {
    packet.validateFields();
    final total = ProtocolConstants.overheadBytes + packet.payload.length;
    final out = Uint8List(total);
    final data = ByteData.sublistView(out);

    out[ProtocolConstants.offsetMagic] = packet.magic;
    out[ProtocolConstants.offsetVersionFlags] =
        ((packet.version & 0x0F) << 4) |
            (packet.encrypted ? 0x08 : 0x00) |
            (packet.packetType.code & 0x07);
    out[ProtocolConstants.offsetTtl] = packet.ttl;
    out[ProtocolConstants.offsetHopCount] = packet.hopCount;
    data.setUint32(ProtocolConstants.offsetMessageId, packet.messageId, Endian.big);
    out[ProtocolConstants.offsetChunkIndex] = packet.chunkIndex;
    out[ProtocolConstants.offsetChunkTotal] = packet.chunkTotal;
    out.setRange(
      ProtocolConstants.offsetRecipientHint,
      ProtocolConstants.offsetRecipientHint + ProtocolConstants.hintBytes,
      packet.recipientHint,
    );
    out[ProtocolConstants.offsetPayloadLength] = packet.payload.length;
    out[ProtocolConstants.offsetCodecFlags] =
        ((packet.priority & 0x0F) << 4) | (packet.codec.code & 0x0F);

    if (packet.payload.isNotEmpty) {
      out.setRange(
        ProtocolConstants.offsetPayload,
        ProtocolConstants.offsetPayload + packet.payload.length,
        packet.payload,
      );
    }

    final crcOffset = ProtocolConstants.headerBytes + packet.payload.length;
    final crc = computeCrc16Ccitt(out, 0, crcOffset);
    data.setUint16(crcOffset, crc, Endian.big);
    return out;
  }

  /// Decodes and CRC-validates a v1 [MeshPacket] from wire bytes.
  static MeshPacket decode(Uint8List bytes) {
    if (bytes.length < ProtocolConstants.minV1PacketBytes ||
        bytes.length > ProtocolConstants.maxPacketBytes) {
      throw PacketValidationException(
        PacketErrorCode.invalidLength,
        'Packet length ${bytes.length} out of bounds (${ProtocolConstants.minV1PacketBytes}..${ProtocolConstants.maxPacketBytes})',
      );
    }
    if (bytes[ProtocolConstants.offsetMagic] != ProtocolConstants.magicByte) {
      throw PacketValidationException(
        PacketErrorCode.invalidMagic,
        'Invalid magic byte: 0x${bytes[ProtocolConstants.offsetMagic].toRadixString(16)}',
      );
    }

    final versionFlags = bytes[ProtocolConstants.offsetVersionFlags];
    final version = (versionFlags >> 4) & 0x0F;
    if (version != ProtocolConstants.protocolVersion) {
      throw PacketValidationException(
        PacketErrorCode.invalidVersion,
        'Unsupported protocol version: $version',
      );
    }

    final payloadLength = bytes[ProtocolConstants.offsetPayloadLength];
    final expectedTotal = ProtocolConstants.overheadBytes + payloadLength;
    if (bytes.length != expectedTotal) {
      throw PacketValidationException(
        PacketErrorCode.invalidLength,
        'Declared payloadLength ($payloadLength) expects $expectedTotal total bytes, got ${bytes.length}',
      );
    }

    final crcOffset = ProtocolConstants.headerBytes + payloadLength;
    final data = ByteData.sublistView(bytes);
    final actualCrc = data.getUint16(crcOffset, Endian.big);
    final expectedCrc = computeCrc16Ccitt(bytes, 0, crcOffset);
    if (actualCrc != expectedCrc) {
      throw PacketValidationException(
        PacketErrorCode.invalidCrc,
        'CRC-16 mismatch (expected 0x${expectedCrc.toRadixString(16)}, got 0x${actualCrc.toRadixString(16)})',
      );
    }

    final encrypted = (versionFlags & 0x08) != 0;
    final packetTypeCode = versionFlags & 0x07;
    final PacketType packetType;
    try {
      packetType = PacketType.fromCode(packetTypeCode);
    } on FormatException catch (e) {
      throw PacketValidationException(PacketErrorCode.invalidBounds, e.message);
    }

    final codecFlags = bytes[ProtocolConstants.offsetCodecFlags];
    final priority = (codecFlags >> 4) & 0x0F;
    final codecCode = codecFlags & 0x0F;
    final PacketCodec codec;
    try {
      codec = PacketCodec.fromCode(codecCode);
    } on FormatException catch (e) {
      throw PacketValidationException(PacketErrorCode.invalidBounds, e.message);
    }

    return MeshPacket(
      magic: bytes[ProtocolConstants.offsetMagic],
      version: version,
      packetType: packetType,
      encrypted: encrypted,
      ttl: bytes[ProtocolConstants.offsetTtl],
      hopCount: bytes[ProtocolConstants.offsetHopCount],
      messageId: data.getUint32(ProtocolConstants.offsetMessageId, Endian.big),
      chunkIndex: bytes[ProtocolConstants.offsetChunkIndex],
      chunkTotal: bytes[ProtocolConstants.offsetChunkTotal],
      recipientHint: bytes.sublist(
        ProtocolConstants.offsetRecipientHint,
        ProtocolConstants.offsetRecipientHint + ProtocolConstants.hintBytes,
      ),
      codec: codec,
      priority: priority,
      payload: bytes.sublist(
        ProtocolConstants.offsetPayload,
        ProtocolConstants.offsetPayload + payloadLength,
      ),
    );
  }

  /// Inspects only structural header fields without instantiating plaintext views.
  static PacketHeaderView inspectHeaderOnly(Uint8List bytes) {
    final packet = decode(bytes);
    return packet.toHeaderView();
  }

  /// Returns `true` if [bytes] begins with the Phase 1 raw beacon header (`0xA1`, version 0).
  static bool isRawBeacon(Uint8List bytes) {
    return bytes.length == ProtocolConstants.rawBeaconLength &&
        bytes[0] == ProtocolConstants.magicByte &&
        ((bytes[1] >> 4) & 0x0F) == ProtocolConstants.rawBeaconVersion;
  }

  /// Prepends little-endian BLE Company ID `0xFFFF` (`[0xFF, 0xFF]`) when needed.
  static Uint8List wrapWithCompanyId(Uint8List manufacturerPayload) {
    final out = Uint8List(2 + manufacturerPayload.length);
    out[0] = ProtocolConstants.companyId & 0xFF;
    out[1] = (ProtocolConstants.companyId >> 8) & 0xFF;
    out.setRange(2, out.length, manufacturerPayload);
    return out;
  }

  /// Strips little-endian BLE Company ID `0xFFFF` prefix if present.
  static Uint8List unwrapCompanyId(Uint8List bytesWithCompanyId) {
    if (bytesWithCompanyId.length < 3 ||
        bytesWithCompanyId[0] != (ProtocolConstants.companyId & 0xFF) ||
        bytesWithCompanyId[1] != ((ProtocolConstants.companyId >> 8) & 0xFF)) {
      throw const PacketValidationException(
        PacketErrorCode.invalidMagic,
        'Missing BLE Company ID 0xFFFF prefix',
      );
    }
    return bytesWithCompanyId.sublist(2);
  }
}
