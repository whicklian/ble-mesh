import 'dart:typed_data';

import 'package:ble_mesh/mesh_core/crypto/hint.dart';
import 'package:ble_mesh/mesh_core/crypto/identity.dart';
import 'package:ble_mesh/mesh_core/framing/generated_protocol.dart';
import 'package:ble_mesh/mesh_core/framing/packet.dart';
import 'package:ble_mesh/mesh_core/routing/dedup.dart';
import 'package:ble_mesh/mesh_core/routing/scheduler.dart';
import 'package:ble_mesh/mesh_core/routing/ttl.dart';
import 'package:ble_mesh/mesh_core/transport/ble_transport.dart';
import 'package:test/test.dart';

void main() {
  group('Phase 3 Store-and-Forward Routing, Dedup, and Scheduler', () {
    test('SeenPacketCache deduplicates within replay window and expires cleanly', () {
      final cache = SeenPacketCache(maxEntries: 4, replayWindowMs: 1000);
      expect(cache.markSeenOrCheckDuplicate(100, 0, nowMs: 10), isFalse);
      expect(cache.markSeenOrCheckDuplicate(100, 0, nowMs: 500), isTrue);
      expect(cache.totalDuplicatesDropped, equals(1));

      // After replay window expires, same tuple is accepted again.
      expect(cache.markSeenOrCheckDuplicate(100, 0, nowMs: 1200), isFalse);

      // Bounded LRU eviction works at maxEntries = 4.
      for (var i = 1; i <= 5; i++) {
        cache.markSeenOrCheckDuplicate(200 + i, 0, nowMs: 1300 + i);
      }
      expect(cache.size, equals(4));
      expect(cache.totalEvicted, greaterThanOrEqualTo(1));
    });

    test('RelayScheduler enforces round-robin fairness and bounded overflow eviction', () {
      final scheduler = RelayScheduler(maxQueueSize: 3, baseBackoffMs: 100, defaultMaxAttempts: 1);

      final lowPrio = MeshPacket(
        packetType: PacketType.broadcast,
        encrypted: false,
        messageId: 1,
        chunkIndex: 0,
        chunkTotal: 2,
        recipientHint: RecipientHint.broadcast,
        codec: PacketCodec.rawUtf8,
        priority: 0,
        payload: Uint8List.fromList([1]),
      );
      final lowPrio2 = lowPrio.copyWith();
      final lowPrioChunk1 = MeshPacket(
        packetType: PacketType.broadcast,
        encrypted: false,
        messageId: 1,
        chunkIndex: 1,
        chunkTotal: 2,
        recipientHint: RecipientHint.broadcast,
        codec: PacketCodec.rawUtf8,
        priority: 0,
        payload: Uint8List.fromList([2]),
      );
      final msg2 = MeshPacket(
        packetType: PacketType.dm,
        encrypted: true,
        messageId: 2,
        chunkIndex: 0,
        chunkTotal: 1,
        recipientHint: Uint8List.fromList([1, 2, 3, 4]),
        codec: PacketCodec.xchacha20Poly1305Sealed,
        priority: 2,
        payload: Uint8List.fromList([3]),
      );
      final msg3 = MeshPacket(
        packetType: PacketType.dm,
        encrypted: true,
        messageId: 3,
        chunkIndex: 0,
        chunkTotal: 1,
        recipientHint: Uint8List.fromList([5, 6, 7, 8]),
        codec: PacketCodec.xchacha20Poly1305Sealed,
        priority: 3,
        payload: Uint8List.fromList([4]),
      );

      expect(lowPrio2.messageId, equals(1));
      expect(scheduler.enqueue(lowPrio, nowMs: 10), isTrue);
      expect(scheduler.enqueue(lowPrioChunk1, nowMs: 11), isTrue);
      expect(scheduler.enqueue(msg2, nowMs: 12), isTrue);

      // Enqueueing msg3 at priority 3 when full (3/3) must evict lowest-priority oldest (msg 1 chunk 0).
      expect(scheduler.enqueue(msg3, nowMs: 13), isTrue);
      expect(scheduler.length, equals(3));
      expect(scheduler.totalEvictedOverflow, equals(1));

      // Round-robin alternates across distinct message IDs.
      final first = scheduler.nextDue(nowMs: 20)!;
      scheduler.markTransmitted(first.queueId, nowMs: 20);
      final second = scheduler.nextDue(nowMs: 20)!;
      scheduler.markTransmitted(second.queueId, nowMs: 20);
      expect(first.messageId, isNot(equals(second.messageId)));
    });

    test('Three-phone store-and-forward relay: A -> B -> (A offline) -> C with ciphertext-only relay', () async {
      final net = VirtualMeshNetwork();
      final idA = await MeshIdentity.generate(callsign: 'NODE-A');
      final idB = await MeshIdentity.generate(callsign: 'NODE-B');
      final idC = await MeshIdentity.generate(callsign: 'NODE-C');

      final nodeA = MeshNodeEngine(identity: idA, transport: net.createNode('A'));
      final nodeB = MeshNodeEngine(identity: idB, transport: net.createNode('B'));
      final nodeC = MeshNodeEngine(identity: idC, transport: net.createNode('C'));

      // Topology: A <-> B <-> C (A and C have no direct RF link).
      net.connectBidirectional('A', 'B');
      net.connectBidirectional('B', 'C');

      // C starts offline initially!
      net.setNodeOnline('C', false);

      final bReceivedClear = <DeliveredMeshMessage>[];
      final bObservedHeaders = <PacketHeaderView>[];
      final cReceivedClear = <DeliveredMeshMessage>[];

      nodeB.deliveredMessages.listen(bReceivedClear.add);
      nodeB.observedHeaders.listen(bObservedHeaders.add);
      nodeC.deliveredMessages.listen(cReceivedClear.add);

      await nodeA.start();
      await nodeB.start();
      await nodeC.start();

      const secretText = 'Store-and-forward courier payload from A to C!';
      await nodeA.sendDirectMessage(
        plaintext: secretText,
        recipientX25519PublicKey: idC.x25519PublicKey,
      );

      // A broadcasts to B while C is offline.
      await nodeA.flushRelayQueue();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // B received ciphertext packets, could NOT decrypt them, and queued them for relay!
      expect(bReceivedClear, isEmpty);
      expect(bObservedHeaders, isNotEmpty);
      expect(bObservedHeaders.every((h) => h.encrypted), isTrue);
      expect(nodeB.relayScheduler.length, greaterThanOrEqualTo(1));

      // Persist B's relay queue & seen cache across simulated app restart.
      final savedQueue = nodeB.relayScheduler.snapshot();
      final savedSeen = nodeB.seenCache.snapshot();
      final restartedB = MeshNodeEngine(identity: idB, transport: net.createNode('B2'));
      net.connectBidirectional('B2', 'C');
      restartedB.relayScheduler.restore(savedQueue);
      restartedB.seenCache.restore(savedSeen);

      // Now A goes offline and C comes online!
      net.setNodeOnline('A', false);
      net.setNodeOnline('C', true);
      await restartedB.start();
      await restartedB.flushRelayQueue();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(cReceivedClear.length, equals(1));
      expect(cReceivedClear.first.body, equals(secretText));
      expect(cReceivedClear.first.signatureVerified, isTrue);
      expect(cReceivedClear.first.senderHintHex, equals(idA.hintHex));
      expect(cReceivedClear.first.hopCount, equals(1));

      // Verify TtlPolicy drops ttl == 0 packets.
      final zeroTtl = MeshPacket(
        packetType: PacketType.broadcast,
        encrypted: false,
        ttl: 0,
        hopCount: 5,
        messageId: 999,
        chunkIndex: 0,
        chunkTotal: 1,
        recipientHint: RecipientHint.broadcast,
        codec: PacketCodec.rawUtf8,
        payload: Uint8List.fromList([65]),
      );
      expect(TtlPolicy.canRelay(zeroTtl), isFalse);

      await nodeA.dispose();
      await nodeB.dispose();
      await restartedB.dispose();
      await nodeC.dispose();
      await net.dispose();
    });
  });
}
