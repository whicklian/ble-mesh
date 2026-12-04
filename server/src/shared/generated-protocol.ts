// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source of truth: packages/protocol/packet.schema.json
// Regenerate via: cd packages/protocol && npm run codegen

export const PROTOCOL_CONSTANTS = {
  COMPANY_ID: 0xFFFF,
  MAGIC_BYTE: 0xA1,
  PROTOCOL_VERSION: 1,
  RAW_BEACON_VERSION: 0,
  RAW_BEACON_LENGTH: 16,
  HEADER_BYTES: 16,
  TRAILER_BYTES: 2,
  OVERHEAD_BYTES: 18,
  MIN_V1_PACKET_BYTES: 18,
  MAX_PAYLOAD_BYTES: 233,
  MAX_PACKET_BYTES: 251,
  LEGACY_MAX_MANUFACTURER_PAYLOAD_BYTES: 27,
  LEGACY_MAX_CHUNK_PAYLOAD_BYTES: 9,
  DEFAULT_CHUNK_SIZE_BYTES: 180,
  DEFAULT_TTL: 5,
  MAX_TTL: 15,
  HINT_BYTES: 4,
  PUBLIC_KEY_BYTES: 32,
  BROADCAST_HINT_HEX: 'ffffffff',
  REPLAY_WINDOW_MS: 300000,
  MAX_RELAY_QUEUE_SIZE: 256,
  MAX_SEEN_CACHE_SIZE: 4096,
} as const;

export const PACKET_OFFSETS = {
  "magic": 0,
  "versionFlags": 1,
  "ttl": 2,
  "hopCount": 3,
  "messageId": 4,
  "chunkIndex": 8,
  "chunkTotal": 9,
  "recipientHint": 10,
  "payloadLength": 14,
  "codecFlags": 15,
  "payload": 16
} as const;

export const PacketType = {
  BEACON: 0,
  DM: 1,
  BROADCAST: 2,
  ACK: 3,
  KEYANNOUNCE: 4,
} as const;
export type PacketType = (typeof PacketType)[keyof typeof PacketType];

export const PacketCodec = {
  RAWUTF8: 0,
  XCHACHA20POLY1305SEALED: 1,
  ED25519SIGNED: 2,
} as const;
export type PacketCodec = (typeof PacketCodec)[keyof typeof PacketCodec];

export interface DecodedMeshPacketHeader {
  magic: number;
  version: number;
  encrypted: boolean;
  packetType: PacketType;
  ttl: number;
  hopCount: number;
  messageId: number;
  chunkIndex: number;
  chunkTotal: number;
  recipientHintHex: string;
  payloadLength: number;
  priority: number;
  codec: PacketCodec;
  totalBytes: number;
}

export function crc16Ccitt(bytes: Uint8Array): number {
  let crc = 0xffff;
  for (let i = 0; i < bytes.length; i++) {
    crc ^= bytes[i] << 8;
    for (let bit = 0; bit < 8; bit++) {
      if ((crc & 0x8000) !== 0) {
        crc = ((crc << 1) ^ 0x1021) & 0xffff;
      } else {
        crc = (crc << 1) & 0xffff;
      }
    }
  }
  return crc;
}

export function crc8Ccitt(bytes: Uint8Array): number {
  let crc = 0x00;
  for (let i = 0; i < bytes.length; i++) {
    crc ^= bytes[i];
    for (let bit = 0; bit < 8; bit++) {
      if ((crc & 0x80) !== 0) {
        crc = ((crc << 1) ^ 0x07) & 0xff;
      } else {
        crc = (crc << 1) & 0xff;
      }
    }
  }
  return crc;
}
