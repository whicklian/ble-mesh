import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ble_mesh/mesh_core/framing/generated_protocol.dart';
import 'package:ble_mesh/mesh_core/framing/packet.dart';
import 'package:ble_mesh/mesh_core/framing/serializer.dart';
import 'package:test/test.dart';

void main() {
  group('Phase 1 Raw Beacon & Phase 2 Binary Framing', () {
    test('Phase 1 hardcoded 16-byte HELLO payload round-trips cleanly', () {
      final beacon = RawBeaconFrame.hello(sequence: 42);
      final encoded = PacketSerializer.encodeRawBeacon(beacon);

      expect(encoded.length, equals(16));
      expect(encoded[0], equals(ProtocolConstants.magicByte)); // 0xA1
      expect((encoded[1] >> 4) & 0x0F, equals(0));
      expect(PacketSerializer.isRawBeacon(encoded), isTrue);

      final wrapped = PacketSerializer.wrapWithCompanyId(encoded);
      expect(wrapped[0], equals(0xFF));
      expect(wrapped[1], equals(0xFF));
      final unwrapped = PacketSerializer.unwrapCompanyId(wrapped);

      final decoded = PacketSerializer.decodeRawBeacon(unwrapped);
      expect(decoded.sequence, equals(42));
      expect(decoded.payloadAscii, equals('HELLO'));
      expect(decoded.senderTagHex, equals(beacon.senderTagHex));
    });

    test('Raw beacon detects CRC-8 corruption', () {
      final encoded = PacketSerializer.encodeRawBeacon(RawBeaconFrame.hello());
      encoded[11] ^= 0x01; // flip bit inside HELLO
      expect(
        () => PacketSerializer.decodeRawBeacon(encoded),
        throwsA(isA<PacketValidationException>().having(
          (e) => e.code,
          'code',
          PacketErrorCode.invalidCrc,
        )),
      );
    });

    test('v1 MeshPacket round-trips with CRC-16 and header-only projection', () {
      final payload = Uint8List.fromList(utf8.encode('Relay heartbeat ping'));
      final packet = MeshPacket(
        packetType: PacketType.broadcast,
        encrypted: false,
        ttl: 5,
        hopCount: 1,
        messageId: 0x12345678,
        chunkIndex: 0,
        chunkTotal: 1,
        recipientHint: Uint8List.fromList([0xFF, 0xFF, 0xFF, 0xFF]),
        codec: PacketCodec.rawUtf8,
        priority: 2,
        payload: payload,
      );

      final wire = PacketSerializer.encode(packet);
      expect(wire.length, equals(18 + payload.length));
      expect(wire[0], equals(0xA1));

      final decoded = PacketSerializer.decode(wire);
      expect(decoded.messageId, equals(0x12345678));
      expect(decoded.ttl, equals(5));
      expect(decoded.hopCount, equals(1));
      expect(decoded.priority, equals(2));
      expect(decoded.codec, equals(PacketCodec.rawUtf8));
      expect(utf8.decode(decoded.payload), equals('Relay heartbeat ping'));

      final header = PacketSerializer.inspectHeaderOnly(wire);
      expect(header.recipientHintHex, equals('ffffffff'));
      expect(header.payloadLength, equals(payload.length));
      expect(header.toDiagnosticMap().containsKey('payload'), isFalse);
    });

    test('Rejects invalid magic byte, length mismatch, and CRC-16 tampering', () {
      final packet = MeshPacket(
        packetType: PacketType.dm,
        encrypted: true,
        ttl: 4,
        hopCount: 0,
        messageId: 99,
        chunkIndex: 0,
        chunkTotal: 1,
        recipientHint: Uint8List.fromList([0xAA, 0xBB, 0xCC, 0xDD]),
        codec: PacketCodec.xchacha20Poly1305Sealed,
        payload: Uint8List.fromList([1, 2, 3, 4]),
      );
      final wire = PacketSerializer.encode(packet);

      final badMagic = Uint8List.fromList(wire)..[0] = 0x00;
      expect(
        () => PacketSerializer.decode(badMagic),
        throwsA(isA<PacketValidationException>().having(
          (e) => e.code,
          'code',
          PacketErrorCode.invalidMagic,
        )),
      );

      final badCrc = Uint8List.fromList(wire)..[17] ^= 0x80;
      expect(
        () => PacketSerializer.decode(badCrc),
        throwsA(isA<PacketValidationException>().having(
          (e) => e.code,
          'code',
          PacketErrorCode.invalidCrc,
        )),
      );

      expect(
        () => PacketSerializer.decode(wire.sublist(0, 10)),
        throwsA(isA<PacketValidationException>().having(
          (e) => e.code,
          'code',
          PacketErrorCode.invalidLength,
        )),
      );
    });

    test('Decodes shared protocol fixtures sample-dm.json and sample-broadcast.json', () {
      final dmFile = File('../packages/protocol/fixtures/sample-dm.json');
      final bcFile = File('../packages/protocol/fixtures/sample-broadcast.json');
      expect(dmFile.existsSync(), isTrue);
      expect(bcFile.existsSync(), isTrue);

      final dmJson = jsonDecode(dmFile.readAsStringSync()) as Map<String, dynamic>;
      final dmBytes = hexToBytes(dmJson['wireHex'] as String);
      final dmDecoded = PacketSerializer.decode(dmBytes);
      expect(dmDecoded.packetType, equals(PacketType.dm));
      expect(dmDecoded.encrypted, isTrue);
      expect(dmDecoded.recipientHintHex, equals((dmJson['packet'] as Map)['recipientHint']));
      expect(base64Encode(dmDecoded.payload), equals((dmJson['packet'] as Map)['payload']));

      final bcJson = jsonDecode(bcFile.readAsStringSync()) as Map<String, dynamic>;
      final bcBytes = hexToBytes(bcJson['wireHex'] as String);
      final bcDecoded = PacketSerializer.decode(bcBytes);
      expect(bcDecoded.packetType, equals(PacketType.broadcast));
      expect(bcDecoded.encrypted, isFalse);
      expect(utf8.decode(bcDecoded.payload), equals(bcJson['plaintextUtf8']));
    });

    test('Architecture guard: mesh_core imports zero Flutter, infrastructure, or features code', () {
      final meshCoreDir = Directory('lib/mesh_core');
      final files = meshCoreDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));

      for (final file in files) {
        final content = file.readAsStringSync();
        expect(content.contains('package:flutter/'), isFalse, reason: '${file.path} imports Flutter');
        expect(content.contains('infrastructure/'), isFalse, reason: '${file.path} imports infrastructure');
        expect(content.contains('features/'), isFalse, reason: '${file.path} imports features');
      }
    });
  });
}
