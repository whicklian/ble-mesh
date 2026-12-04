import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const schemaPath = path.resolve(__dirname, '../packet.schema.json');
const outPath = path.resolve(__dirname, '../../../server/src/shared/generated-protocol.ts');

const schema = JSON.parse(fs.readFileSync(schemaPath, 'utf8'));
const p = schema['x-protocol'];

const content = `// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source of truth: packages/protocol/packet.schema.json
// Regenerate via: cd packages/protocol && npm run codegen

export const PROTOCOL_CONSTANTS = {
  COMPANY_ID: 0x${p.companyId.toString(16).toUpperCase().padStart(4, '0')},
  MAGIC_BYTE: 0x${p.magicByte.toString(16).toUpperCase().padStart(2, '0')},
  PROTOCOL_VERSION: ${p.protocolVersion},
  RAW_BEACON_VERSION: ${p.rawBeaconVersion},
  RAW_BEACON_LENGTH: ${p.rawBeaconLength},
  HEADER_BYTES: ${p.headerBytes},
  TRAILER_BYTES: ${p.trailerBytes},
  OVERHEAD_BYTES: ${p.overheadBytes},
  MIN_V1_PACKET_BYTES: ${p.minV1PacketBytes},
  MAX_PAYLOAD_BYTES: ${p.maxPayloadBytes},
  MAX_PACKET_BYTES: ${p.maxPacketBytes},
  LEGACY_MAX_MANUFACTURER_PAYLOAD_BYTES: ${p.legacyMaxManufacturerPayloadBytes},
  LEGACY_MAX_CHUNK_PAYLOAD_BYTES: ${p.legacyMaxChunkPayloadBytes},
  DEFAULT_CHUNK_SIZE_BYTES: ${p.defaultChunkSizeBytes},
  DEFAULT_TTL: ${p.defaultTtl},
  MAX_TTL: ${p.maxTtl},
  HINT_BYTES: ${p.hintBytes},
  PUBLIC_KEY_BYTES: ${p.publicKeyBytes},
  BROADCAST_HINT_HEX: '${p.broadcastHintHex}',
  REPLAY_WINDOW_MS: ${p.replayWindowMs},
  MAX_RELAY_QUEUE_SIZE: ${p.maxRelayQueueSize},
  MAX_SEEN_CACHE_SIZE: ${p.maxSeenCacheSize},
} as const;

export const PACKET_OFFSETS = ${JSON.stringify(p.offsets, null, 2)} as const;

export const PacketType = {
${Object.entries(p.packetTypes)
  .map(([k, v]) => `  ${k.toUpperCase()}: ${v},`)
  .join('\n')}
} as const;
export type PacketType = (typeof PacketType)[keyof typeof PacketType];

export const PacketCodec = {
${Object.entries(p.codecs)
  .map(([k, v]) => `  ${k.toUpperCase()}: ${v},`)
  .join('\n')}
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
`;

fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, content, 'utf8');
console.log(`Generated TypeScript protocol bindings -> ${outPath}`);
