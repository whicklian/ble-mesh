import 'dart:typed_data';

import 'package:ble_mesh/mesh_core/crypto/box.dart';
import 'package:ble_mesh/mesh_core/crypto/hint.dart';
import 'package:ble_mesh/mesh_core/crypto/identity.dart';
import 'package:ble_mesh/mesh_core/framing/chunker.dart';
import 'package:ble_mesh/mesh_core/framing/generated_protocol.dart';
import 'package:ble_mesh/mesh_core/framing/packet.dart';
import 'package:ble_mesh/mesh_core/framing/serializer.dart';
import 'package:ble_mesh/mesh_core/routing/dedup.dart';
import 'package:ble_mesh/mesh_core/routing/scheduler.dart';
import 'package:ble_mesh/mesh_core/transport/ble_transport.dart';
import 'package:test/test.dart';

double _percentileUs(List<int> sortedUs, double p) {
  if (sortedUs.isEmpty) return 0;
  final idx = ((p / 100.0) * sortedUs.length).ceil().clamp(1, sortedUs.length) - 1;
  return sortedUs[idx].toDouble();
}

void main() {
  group('P99 Latency & 5-Node Stress Benchmarks', () {
    test('Framing serialize + decode p99 latency < 1000 us across 2000 packets', () {
      final payload = Uint8List.fromList(List.generate(180, (i) => i & 0xFF));
      final packet = MeshPacket(
        packetType: PacketType.dm,
        encrypted: true,
        ttl: 5,
        hopCount: 1,
        messageId: 0xABCDEF01,
        chunkIndex: 0,
        chunkTotal: 3,
        recipientHint: Uint8List.fromList([0x12, 0x34, 0x56, 0x78]),
        codec: PacketCodec.xchacha20Poly1305Sealed,
        priority: 2,
        payload: payload,
      );

      // Warmup JIT
      for (var i = 0; i < 100; i++) {
        PacketSerializer.decode(PacketSerializer.encode(packet));
      }

      final latenciesUs = <int>[];
      final sw = Stopwatch();
      for (var i = 0; i < 2000; i++) {
        sw.reset();
        sw.start();
        final wire = PacketSerializer.encode(packet);
        final decoded = PacketSerializer.decode(wire);
        sw.stop();
        expect(decoded.messageId, equals(packet.messageId));
        latenciesUs.add(sw.elapsedMicroseconds);
      }

      latenciesUs.sort();
      final p50 = _percentileUs(latenciesUs, 50);
      final p95 = _percentileUs(latenciesUs, 95);
      final p99 = _percentileUs(latenciesUs, 99);
      // ignore: avoid_print
      print('Framing 2000x (us): p50=$p50, p95=$p95, p99=$p99');
      expect(p99, lessThan(1000.0));
    });

    test('Chunking + out-of-order reassembly p99 latency < 5000 us across 500x 500-char messages', () {
      final msg500 = 'M' * 500;
      final latenciesUs = <int>[];
      final sw = Stopwatch();

      for (var i = 0; i < 500; i++) {
        final buffer = ReassemblyBuffer();
        sw.reset();
        sw.start();
        final chunks = MessageChunker.chunkText(
          text: msg500,
          messageId: i + 1,
          recipientHint: RecipientHint.broadcast,
        );
        buffer.add(chunks[2]);
        buffer.add(chunks[0]);
        final out = buffer.add(chunks[1]);
        sw.stop();
        expect(out?.payload.length, equals(500));
        latenciesUs.add(sw.elapsedMicroseconds);
      }

      latenciesUs.sort();
      final p50 = _percentileUs(latenciesUs, 50);
      final p95 = _percentileUs(latenciesUs, 95);
      final p99 = _percentileUs(latenciesUs, 99);
      // ignore: avoid_print
      print('Chunk+Reassemble 500x (us): p50=$p50, p95=$p95, p99=$p99');
      expect(p99, lessThan(5000.0));
    });

    test('Dedup + RelayScheduler p99 latency < 2000 us under 2000-packet burst', () {
      final cache = SeenPacketCache(maxEntries: 512);
      final scheduler = RelayScheduler(maxQueueSize: 256, defaultMaxAttempts: 1);
      final base = MeshPacket(
        packetType: PacketType.broadcast,
        encrypted: false,
        messageId: 1,
        chunkIndex: 0,
        chunkTotal: 1,
        recipientHint: RecipientHint.broadcast,
        codec: PacketCodec.rawUtf8,
        payload: Uint8List.fromList([1, 2, 3, 4]),
      );

      final latenciesUs = <int>[];
      final sw = Stopwatch();
      for (var i = 0; i < 2000; i++) {
        final pkt = MeshPacket(
          packetType: base.packetType,
          encrypted: base.encrypted,
          messageId: i + 1,
          chunkIndex: 0,
          chunkTotal: 1,
          recipientHint: base.recipientHint,
          codec: base.codec,
          priority: i % 4,
          payload: base.payload,
        );
        sw.reset();
        sw.start();
        final dup = cache.markSeenOrCheckDuplicate(pkt.messageId, pkt.chunkIndex, nowMs: i);
        if (!dup) {
          scheduler.enqueue(pkt, nowMs: i);
        }
        if (i % 2 == 0) {
          final due = scheduler.nextDue(nowMs: i);
          if (due != null) {
            scheduler.markTransmitted(due.queueId, nowMs: i);
          }
        }
        sw.stop();
        latenciesUs.add(sw.elapsedMicroseconds);
        expect(scheduler.length, lessThanOrEqualTo(256));
        expect(cache.size, lessThanOrEqualTo(512));
      }

      latenciesUs.sort();
      final p99 = _percentileUs(latenciesUs, 99);
      // ignore: avoid_print
      print('Dedup+Scheduler 2000x (us): p50=${_percentileUs(latenciesUs, 50)}, p95=${_percentileUs(latenciesUs, 95)}, p99=$p99');
      expect(p99, lessThan(2000.0));
    });

    test('E2EE SealedBox + Ed25519 sign/open p99 latency < 80000 us (80 ms) across 100 messages', () async {
      final alice = await MeshIdentity.generate(callsign: 'ALICE');
      final bob = await MeshIdentity.generate(callsign: 'BOB');

      // Warmup JIT across Curve25519 / XChaCha20 code paths
      for (var w = 0; w < 8; w++) {
        final warm = await MeshCryptoBox.sealAuthenticatedMessage(
          plaintext: 'warmup-$w',
          sender: alice,
          recipientX25519PublicKey: bob.x25519PublicKey,
        );
        await MeshCryptoBox.openAuthenticatedMessage(sealedBytes: warm, recipient: bob);
      }

      final latenciesUs = <int>[];
      final sw = Stopwatch();
      for (var i = 0; i < 100; i++) {
        sw.reset();
        sw.start();
        final sealed = await MeshCryptoBox.sealAuthenticatedMessage(
          plaintext: 'Encrypted mesh telemetry packet #$i',
          sender: alice,
          recipientX25519PublicKey: bob.x25519PublicKey,
        );
        final clear = await MeshCryptoBox.openAuthenticatedMessage(
          sealedBytes: sealed,
          recipient: bob,
        );
        sw.stop();
        expect(clear.signatureVerified, isTrue);
        latenciesUs.add(sw.elapsedMicroseconds);
      }

      latenciesUs.sort();
      final p50 = _percentileUs(latenciesUs, 50);
      final p95 = _percentileUs(latenciesUs, 95);
      final p99 = _percentileUs(latenciesUs, 99);
      // ignore: avoid_print
      print('E2EE Seal+Open 100x (us): p50=$p50, p95=$p95, p99=$p99');
      expect(p99, lessThan(80000.0));
    });

    test('Phase 5 five-phone mesh stress test: multi-hop delivery, bounds, battery adaptation, p99 hop latency', () async {
      final net = VirtualMeshNetwork();
      final identities = <MeshIdentity>[];
      final nodes = <MeshNodeEngine>[];
      final receivedByNode = <int, List<DeliveredMeshMessage>>{};

      for (var i = 0; i < 5; i++) {
        final id = await MeshIdentity.generate(callsign: 'PHONE-$i');
        identities.add(id);
        final node = MeshNodeEngine(
          identity: id,
          transport: net.createNode('P$i'),
          profile: DutyCycleProfile.adaptForBattery(
            preferred: DutyCycleProfile.tactical,
            batteryPercent: i == 4 ? 12 : 80,
            isCharging: false,
          ),
        );
        nodes.add(node);
        receivedByNode[i] = <DeliveredMeshMessage>[];
        node.deliveredMessages.listen(receivedByNode[i]!.add);
      }

      // Linear+chord topology: P0-P1-P2-P3-P4 plus P1-P3 so multi-hop relays are exercised.
      net.connectBidirectional('P0', 'P1');
      net.connectBidirectional('P1', 'P2');
      net.connectBidirectional('P2', 'P3');
      net.connectBidirectional('P3', 'P4');
      net.connectBidirectional('P1', 'P3');

      for (final node in nodes) {
        await node.start();
      }

      // Verify battery adaptation forced node 4 (12% battery) into stealth mode.
      expect(nodes[4].profile, equals(DutyCycleProfile.stealth));

      // Send 25 E2EE DMs from P0 -> P4 across multiple hops + 15 broadcasts from P2.
      final latenciesUs = <int>[];
      final sw = Stopwatch();

      for (var i = 0; i < 25; i++) {
        final payload = 'STRESS-DM-$i: emergency beacon payload';
        final beforeCount = receivedByNode[4]!.length;
        sw.reset();
        sw.start();
        await nodes[0].sendDirectMessage(
          plaintext: payload,
          recipientX25519PublicKey: identities[4].x25519PublicKey,
        );
        for (var round = 0; round < 5; round++) {
          for (final n in nodes) {
            await n.flushRelayQueue(maxFrames: 16);
          }
          await Future<void>.delayed(Duration.zero);
        }
        sw.stop();
        expect(receivedByNode[4]!.length, equals(beforeCount + 1));
        expect(receivedByNode[4]!.last.body, equals(payload));
        latenciesUs.add(sw.elapsedMicroseconds);
      }

      for (var i = 0; i < 15; i++) {
        await nodes[2].sendBroadcast(text: 'MESH-BROADCAST-$i');
      }
      for (var round = 0; round < 4; round++) {
        for (final n in nodes) {
          await n.flushRelayQueue(maxFrames: 32);
        }
        await Future<void>.delayed(Duration.zero);
      }

      // Verify all 4 peer nodes received all 15 broadcasts, and queue bounds respected.
      for (var i = 0; i < 5; i++) {
        expect(nodes[i].relayScheduler.length, lessThanOrEqualTo(ProtocolConstants.maxRelayQueueSize));
        expect(nodes[i].seenCache.size, lessThanOrEqualTo(ProtocolConstants.maxSeenCacheSize));
        if (i != 2) {
          final broadcasts = receivedByNode[i]!.where((m) => !m.encrypted).length;
          expect(broadcasts, equals(15));
        }
      }

      // Intermediate relay node P2 must never have decrypted P0->P4 DMs.
      expect(receivedByNode[2]!.where((m) => m.encrypted), isEmpty);

      latenciesUs.sort();
      final p99 = _percentileUs(latenciesUs, 99);
      // ignore: avoid_print
      print('5-Node Multi-Hop E2EE DM (us): p50=${_percentileUs(latenciesUs, 50)}, p95=${_percentileUs(latenciesUs, 95)}, p99=$p99');
      expect(p99, lessThan(50000.0)); // < 50ms p99 full 5-node crypto+chunk+relay roundtrip!

      for (final node in nodes) {
        await node.dispose();
      }
      await net.dispose();
    });
  });
}
