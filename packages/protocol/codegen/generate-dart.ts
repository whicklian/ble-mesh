import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const schemaPath = path.resolve(__dirname, '../packet.schema.json');
const outPath = path.resolve(__dirname, '../../../app/lib/mesh_core/framing/generated_protocol.dart');

interface ProtocolSpec {
  companyId: number;
  magicByte: number;
  protocolVersion: number;
  rawBeaconVersion: number;
  rawBeaconLength: number;
  headerBytes: number;
  trailerBytes: number;
  overheadBytes: number;
  minV1PacketBytes: number;
  maxPayloadBytes: number;
  maxPacketBytes: number;
  legacyMaxManufacturerPayloadBytes: number;
  legacyMaxChunkPayloadBytes: number;
  defaultChunkSizeBytes: number;
  defaultTtl: number;
  maxTtl: number;
  hintBytes: number;
  publicKeyBytes: number;
  broadcastHintHex: string;
  replayWindowMs: number;
  maxRelayQueueSize: number;
  maxSeenCacheSize: number;
  packetTypes: Record<string, number>;
  codecs: Record<string, number>;
  offsets: Record<string, number>;
}

const schema = JSON.parse(fs.readFileSync(schemaPath, 'utf8'));
const p: ProtocolSpec = schema['x-protocol'];

const packetTypeEntries = Object.entries(p.packetTypes)
  .map(([k, v]) => `  ${k}($v),`.replace('$v', String(v)))
  .join('\n');

const codecEntries = Object.entries(p.codecs)
  .map(([k, v]) => `  ${k}($v),`.replace('$v', String(v)))
  .join('\n');

const offsetConstants = Object.entries(p.offsets)
  .map(([k, v]) => `  static const int offset${k[0].toUpperCase()}${k.slice(1)} = ${v};`)
  .join('\n');

const content = `// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source of truth: packages/protocol/packet.schema.json
// Regenerate via: cd packages/protocol && npm run codegen

/// Shared protocol constants generated from \`packet.schema.json\`.
abstract final class ProtocolConstants {
  static const int companyId = 0x${p.companyId.toRadixString(16).toUpperCase().padStart(4, '0')};
  static const int magicByte = 0x${p.magicByte.toRadixString(16).toUpperCase().padStart(2, '0')};
  static const int protocolVersion = ${p.protocolVersion};
  static const int rawBeaconVersion = ${p.rawBeaconVersion};
  static const int rawBeaconLength = ${p.rawBeaconLength};
  static const int headerBytes = ${p.headerBytes};
  static const int trailerBytes = ${p.trailerBytes};
  static const int overheadBytes = ${p.overheadBytes};
  static const int minV1PacketBytes = ${p.minV1PacketBytes};
  static const int maxPayloadBytes = ${p.maxPayloadBytes};
  static const int maxPacketBytes = ${p.maxPacketBytes};
  static const int legacyMaxManufacturerPayloadBytes = ${p.legacyMaxManufacturerPayloadBytes};
  static const int legacyMaxChunkPayloadBytes = ${p.legacyMaxChunkPayloadBytes};
  static const int defaultChunkSizeBytes = ${p.defaultChunkSizeBytes};
  static const int defaultTtl = ${p.defaultTtl};
  static const int maxTtl = ${p.maxTtl};
  static const int hintBytes = ${p.hintBytes};
  static const int publicKeyBytes = ${p.publicKeyBytes};
  static const String broadcastHintHex = '${p.broadcastHintHex}';
  static const int replayWindowMs = ${p.replayWindowMs};
  static const int maxRelayQueueSize = ${p.maxRelayQueueSize};
  static const int maxSeenCacheSize = ${p.maxSeenCacheSize};

${offsetConstants}
}

/// Binary packet types defined in \`packet.schema.json\`.
enum PacketType {
${packetTypeEntries}
  ;

  const PacketType(this.code);
  final int code;

  static PacketType fromCode(int code) {
    for (final value in PacketType.values) {
      if (value.code == code) return value;
    }
    throw FormatException('Unknown PacketType code: \$code');
  }
}

/// Payload codecs defined in \`packet.schema.json\`.
enum PacketCodec {
${codecEntries}
  ;

  const PacketCodec(this.code);
  final int code;

  static PacketCodec fromCode(int code) {
    for (final value in PacketCodec.values) {
      if (value.code == code) return value;
    }
    throw FormatException('Unknown PacketCodec code: \$code');
  }
}
`;

fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, content, 'utf8');
console.log(`Generated Dart protocol bindings -> ${outPath}`);
