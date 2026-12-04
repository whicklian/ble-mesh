import 'dart:typed_data';

import 'package:ble_mesh/mesh_core/crypto/hint.dart';
import 'package:ble_mesh/mesh_core/framing/chunker.dart';
import 'package:ble_mesh/mesh_core/framing/generated_protocol.dart';
import 'package:ble_mesh/mesh_core/framing/packet.dart';
import 'package:ble_mesh/mesh_core/framing/serializer.dart';
import 'package:test/test.dart';

void main() {
  group('Phase 2 Chunking & Reassembly', () {
    test('Splits a 500-character message into 3 packets and reassembles intact', () {
      final text500 = List.generate(500, (i) => String.fromCharCode(65 + (i % 26))).join();
      expect(text500.length, equals(500));

      final msgId = MessageChunker.generateMessageId();
      final packets = MessageChunker.chunkText(
        text: text500,
        messageId: msgId,
        recipientHint: RecipientHint.broadcast,
        maxChunkPayload: ProtocolConstants.defaultChunkSizeBytes, // 180 bytes
      );

      expect(packets.length, equals(3));
      expect(packets[0].payload.length, equals(180));
      expect(packets[1].payload.length, equals(180));
      expect(packets[2].payload.length, equals(140));

      // Encode & decode over wire in reverse order + duplicate chunk 1.
      final wireFrames = packets.map(PacketSerializer.encode).toList();
      for (final frame in wireFrames) {
        expect(frame.length, lessThanOrEqualTo(ProtocolConstants.maxPacketBytes));
      }

      final buffer = ReassemblyBuffer();
      expect(buffer.add(PacketSerializer.decode(wireFrames[2])), isNull);
      expect(buffer.progressFor(msgId), closeTo(1 / 3, 0.001));
      expect(buffer.add(PacketSerializer.decode(wireFrames[1])), isNull);
      expect(buffer.add(PacketSerializer.decode(wireFrames[1])), isNull); // duplicate ignored
      final assembled = buffer.add(PacketSerializer.decode(wireFrames[0]));

      expect(assembled, isNotNull);
      expect(assembled!.decodeUtf8(), equals(text500));
      expect(buffer.pendingMessageCount, equals(0));
    });

    test('Supports legacy BLE 4.2 27-byte max manufacturer payload chunking', () {
      const text = 'Legacy BLE 4.2 compatible mesh payload!';
      final packets = MessageChunker.chunkText(
        text: text,
        messageId: 777,
        recipientHint: RecipientHint.broadcast,
        maxChunkPayload: ProtocolConstants.legacyMaxChunkPayloadBytes, // 9 bytes
      );

      expect(packets.length, equals(5));
      for (final p in packets) {
        final wire = PacketSerializer.encode(p);
        expect(wire.length, lessThanOrEqualTo(ProtocolConstants.legacyMaxManufacturerPayloadBytes));
      }

      final buffer = ReassemblyBuffer();
      ReassembledMessage? result;
      for (final p in packets) {
        result = buffer.add(p);
      }
      expect(result?.decodeUtf8(), equals(text));
    });

    test('Expires stale incomplete assemblies and enforces max pending bound', () {
      final buffer = ReassemblyBuffer(maxPendingMessages: 2, reassemblyTimeoutMs: 1000);
      final p1 = MeshPacket(
        packetType: PacketType.broadcast,
        encrypted: false,
        messageId: 1,
        chunkIndex: 0,
        chunkTotal: 2,
        recipientHint: RecipientHint.broadcast,
        codec: PacketCodec.rawUtf8,
        payload: Uint8List.fromList([1, 2]),
      );
      final p2 = p1.copyWith()..validateFields();
      final p2msg = MeshPacket(
        packetType: PacketType.broadcast,
        encrypted: false,
        messageId: 2,
        chunkIndex: 0,
        chunkTotal: 2,
        recipientHint: RecipientHint.broadcast,
        codec: PacketCodec.rawUtf8,
        payload: Uint8List.fromList([3, 4]),
      );
      final p3msg = MeshPacket(
        packetType: PacketType.broadcast,
        encrypted: false,
        messageId: 3,
        chunkIndex: 0,
        chunkTotal: 2,
        recipientHint: RecipientHint.broadcast,
        codec: PacketCodec.rawUtf8,
        payload: Uint8List.fromList([5, 6]),
      );

      buffer.add(p1, nowMs: 100);
      buffer.add(p2msg, nowMs: 200);
      expect(buffer.pendingMessageCount, equals(2));

      // Adding message 3 at t=250 evicts oldest (message 1).
      buffer.add(p3msg, nowMs: 250);
      expect(buffer.pendingMessageCount, equals(2));
      expect(buffer.progressFor(1), equals(0.0));

      // At t=1500, p2 & p3 have expired.
      buffer.add(p2, nowMs: 1500);
      expect(buffer.pendingMessageCount, equals(1));
    });
  });
}
