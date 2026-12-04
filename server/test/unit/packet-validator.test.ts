import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { validatePacketBounds } from '../../src/modules/packets/packet.validator.js';
import { ValidationError } from '../../src/shared/errors.js';
import {
  crc8Ccitt,
  PacketType,
  PROTOCOL_CONSTANTS,
} from '../../src/shared/generated-protocol.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, '../../..');

describe('PacketValidator & Cross-Language Protocol Schema Parity', () => {
  it('validates sample-dm.json and sample-broadcast.json fixtures cleanly', () => {
    const dmFixture = JSON.parse(
      fs.readFileSync(path.join(repoRoot, 'packages/protocol/fixtures/sample-dm.json'), 'utf8'),
    );
    const bcFixture = JSON.parse(
      fs.readFileSync(path.join(repoRoot, 'packages/protocol/fixtures/sample-broadcast.json'), 'utf8'),
    );

    const dmHeader = validatePacketBounds(Buffer.from(dmFixture.wireBase64, 'base64'));
    expect(dmHeader.packetType).toBe(PacketType.DM);
    expect(dmHeader.encrypted).toBe(true);
    expect(dmHeader.recipientHintHex).toBe(dmFixture.packet.recipientHint);
    expect(dmHeader.totalBytes).toBe(dmFixture.wireByteLength);

    const bcHeader = validatePacketBounds(Buffer.from(bcFixture.wireHex, 'hex'));
    expect(bcHeader.packetType).toBe(PacketType.BROADCAST);
    expect(bcHeader.encrypted).toBe(false);
    expect(bcHeader.hopCount).toBe(1);
    expect((bcHeader as unknown as Record<string, unknown>).payload).toBeUndefined();
  });

  it('validates 16-byte Phase 1 raw beacon frames and detects CRC-8 tampering', () => {
    const raw = new Uint8Array(16);
    raw[0] = PROTOCOL_CONSTANTS.MAGIC_BYTE;
    raw[1] = 0x00;
    raw[2] = 0x00;
    raw[3] = 0x07;
    raw.set([1, 2, 3, 4, 5, 6], 4);
    raw.set(Buffer.from('HELLO'), 10);
    raw[15] = crc8Ccitt(raw.subarray(0, 15));

    const header = validatePacketBounds(raw);
    expect(header.version).toBe(0);
    expect(header.packetType).toBe(PacketType.BEACON);

    const tampered = Uint8Array.from(raw);
    tampered[12] ^= 0x01;
    expect(() => validatePacketBounds(tampered)).toThrow(ValidationError);
  });

  it('rejects out-of-bounds lengths, bad magic bytes, and CRC-16 corruption', () => {
    expect(() => validatePacketBounds(new Uint8Array(10))).toThrow(ValidationError);
    expect(() => validatePacketBounds(new Uint8Array(300))).toThrow(ValidationError);

    const dmFixture = JSON.parse(
      fs.readFileSync(path.join(repoRoot, 'packages/protocol/fixtures/sample-dm.json'), 'utf8'),
    );
    const wire = Buffer.from(dmFixture.wireBase64, 'base64');

    const badMagic = Uint8Array.from(wire);
    badMagic[0] = 0x55;
    expect(() => validatePacketBounds(badMagic)).toThrow(ValidationError);

    const badCrc = Uint8Array.from(wire);
    badCrc[badCrc.length - 1] ^= 0xff;
    expect(() => validatePacketBounds(badCrc)).toThrow(ValidationError);
  });

  it('verifies generated Dart and TS protocol constants match packet.schema.json', () => {
    const schema = JSON.parse(
      fs.readFileSync(path.join(repoRoot, 'packages/protocol/packet.schema.json'), 'utf8'),
    )['x-protocol'];
    const dartGen = fs.readFileSync(
      path.join(repoRoot, 'app/lib/mesh_core/framing/generated_protocol.dart'),
      'utf8',
    );
    expect(PROTOCOL_CONSTANTS.COMPANY_ID).toBe(schema.companyId);
    expect(PROTOCOL_CONSTANTS.MAGIC_BYTE).toBe(schema.magicByte);
    expect(dartGen).toContain('static const int companyId = 0xFFFF;');
    expect(dartGen).toContain('static const int magicByte = 0xA1;');
  });
});
