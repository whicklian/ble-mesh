import { ValidationError } from '../../shared/errors.js';
import {
  crc8Ccitt,
  crc16Ccitt,
  PACKET_OFFSETS,
  PacketCodec,
  PacketType,
  PROTOCOL_CONSTANTS,
  type DecodedMeshPacketHeader,
} from '../../shared/generated-protocol.js';

const VALID_PACKET_TYPES = new Set<number>(Object.values(PacketType));
const VALID_CODECS = new Set<number>(Object.values(PacketCodec));

export function decodeWireInput(input: { wireBase64?: string; wireHex?: string }): Uint8Array {
  if (input.wireHex) {
    const cleaned = input.wireHex.trim();
    if (!/^[0-9a-fA-F]+$/.test(cleaned) || cleaned.length % 2 !== 0) {
      throw new ValidationError('wireHex must be even-length hexadecimal');
    }
    return new Uint8Array(Buffer.from(cleaned, 'hex'));
  }
  if (input.wireBase64) {
    const trimmed = input.wireBase64.trim();
    const buf = Buffer.from(trimmed, 'base64');
    if (buf.length === 0) {
      throw new ValidationError('wireBase64 cannot be empty');
    }
    return new Uint8Array(buf);
  }
  throw new ValidationError('Either wireBase64 or wireHex must be provided');
}

/**
 * Validates binary packet structure, bounds, and checksums ONLY.
 * Never returns, persists, or logs decrypted or plaintext message content.
 */
export function validatePacketBounds(bytes: Uint8Array): DecodedMeshPacketHeader {
  if (bytes.length < PROTOCOL_CONSTANTS.RAW_BEACON_LENGTH || bytes.length > PROTOCOL_CONSTANTS.MAX_PACKET_BYTES) {
    throw new ValidationError(
      `Packet length ${bytes.length} out of bounds (${PROTOCOL_CONSTANTS.RAW_BEACON_LENGTH}..${PROTOCOL_CONSTANTS.MAX_PACKET_BYTES})`,
    );
  }

  if (bytes[PACKET_OFFSETS.magic] !== PROTOCOL_CONSTANTS.MAGIC_BYTE) {
    throw new ValidationError(
      `Invalid magic byte 0x${bytes[PACKET_OFFSETS.magic].toString(16)}`,
    );
  }

  const versionFlags = bytes[PACKET_OFFSETS.versionFlags];
  const version = (versionFlags >> 4) & 0x0f;

  // Phase 1 raw beacon validation
  if (version === PROTOCOL_CONSTANTS.RAW_BEACON_VERSION) {
    if (bytes.length !== PROTOCOL_CONSTANTS.RAW_BEACON_LENGTH) {
      throw new ValidationError(
        `Raw beacon must be exactly ${PROTOCOL_CONSTANTS.RAW_BEACON_LENGTH} bytes`,
      );
    }
    const expectedCrc8 = crc8Ccitt(bytes.subarray(0, 15));
    if (bytes[15] !== expectedCrc8) {
      throw new ValidationError('Raw beacon CRC-8 check failed');
    }
    const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    return {
      magic: bytes[0],
      version: 0,
      encrypted: false,
      packetType: PacketType.BEACON,
      ttl: 0,
      hopCount: 0,
      messageId: view.getUint16(2, false),
      chunkIndex: 0,
      chunkTotal: 1,
      recipientHintHex: PROTOCOL_CONSTANTS.BROADCAST_HINT_HEX,
      payloadLength: 5,
      priority: 0,
      codec: PacketCodec.RAWUTF8,
      totalBytes: bytes.length,
    };
  }

  if (version !== PROTOCOL_CONSTANTS.PROTOCOL_VERSION) {
    throw new ValidationError(`Unsupported packet version: ${version}`);
  }

  if (bytes.length < PROTOCOL_CONSTANTS.MIN_V1_PACKET_BYTES) {
    throw new ValidationError(
      `v1 packet must be at least ${PROTOCOL_CONSTANTS.MIN_V1_PACKET_BYTES} bytes`,
    );
  }

  const payloadLength = bytes[PACKET_OFFSETS.payloadLength];
  const expectedTotal = PROTOCOL_CONSTANTS.OVERHEAD_BYTES + payloadLength;
  if (bytes.length !== expectedTotal || payloadLength > PROTOCOL_CONSTANTS.MAX_PAYLOAD_BYTES) {
    throw new ValidationError(
      `Declared payloadLength (${payloadLength}) expects ${expectedTotal} total bytes, got ${bytes.length}`,
    );
  }

  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const crcOffset = PROTOCOL_CONSTANTS.HEADER_BYTES + payloadLength;
  const actualCrc = view.getUint16(crcOffset, false);
  const expectedCrc = crc16Ccitt(bytes.subarray(0, crcOffset));
  if (actualCrc !== expectedCrc) {
    throw new ValidationError('CRC-16 checksum mismatch');
  }

  const ttl = bytes[PACKET_OFFSETS.ttl];
  const hopCount = bytes[PACKET_OFFSETS.hopCount];
  if (ttl > PROTOCOL_CONSTANTS.MAX_TTL || hopCount > PROTOCOL_CONSTANTS.MAX_TTL) {
    throw new ValidationError(`TTL (${ttl}) or hopCount (${hopCount}) exceeds ${PROTOCOL_CONSTANTS.MAX_TTL}`);
  }

  const chunkIndex = bytes[PACKET_OFFSETS.chunkIndex];
  const chunkTotal = bytes[PACKET_OFFSETS.chunkTotal];
  if (chunkTotal < 1 || chunkIndex >= chunkTotal) {
    throw new ValidationError(`Invalid chunk bounds (${chunkIndex}/${chunkTotal})`);
  }

  const encrypted = (versionFlags & 0x08) !== 0;
  const packetTypeCode = versionFlags & 0x07;
  if (!VALID_PACKET_TYPES.has(packetTypeCode)) {
    throw new ValidationError(`Unknown packetType code: ${packetTypeCode}`);
  }

  const codecFlags = bytes[PACKET_OFFSETS.codecFlags];
  const priority = (codecFlags >> 4) & 0x0f;
  const codecCode = codecFlags & 0x0f;
  if (priority > 3 || !VALID_CODECS.has(codecCode)) {
    throw new ValidationError(`Invalid priority (${priority}) or codec (${codecCode})`);
  }

  const recipientHintHex = Buffer.from(
    bytes.subarray(
      PACKET_OFFSETS.recipientHint,
      PACKET_OFFSETS.recipientHint + PROTOCOL_CONSTANTS.HINT_BYTES,
    ),
  ).toString('hex');

  return {
    magic: bytes[PACKET_OFFSETS.magic],
    version,
    encrypted,
    packetType: packetTypeCode as PacketType,
    ttl,
    hopCount,
    messageId: view.getUint32(PACKET_OFFSETS.messageId, false),
    chunkIndex,
    chunkTotal,
    recipientHintHex,
    payloadLength,
    priority,
    codec: codecCode as PacketCodec,
    totalBytes: bytes.length,
  };
}
