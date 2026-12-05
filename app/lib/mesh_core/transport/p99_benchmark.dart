import 'dart:typed_data';

import '../crypto/box.dart';
import '../crypto/hint.dart';
import '../crypto/identity.dart';
import '../framing/chunker.dart';
import '../framing/generated_protocol.dart';
import '../framing/packet.dart';
import '../framing/serializer.dart';
import '../routing/dedup.dart';
import '../routing/scheduler.dart';
import 'ble_transport.dart';

/// Latency summary in microseconds for a single mesh subsystem benchmark.
class LatencyStats {
  const LatencyStats({
    required this.name,
    required this.iterations,
    required this.p50Us,
    required this.p95Us,
    required this.p99Us,
    required this.slaUs,
  });

  final String name;
  final int iterations;
  final double p50Us;
  final double p95Us;
  final double p99Us;
  final double slaUs;

  bool get passed => p99Us < slaUs;

  String formatSummary() {
    final unit = slaUs >= 10000
        ? 'p50=${(p50Us / 1000).toStringAsFixed(1)}ms, p99=${(p99Us / 1000).toStringAsFixed(1)}ms (<${(slaUs / 1000).toStringAsFixed(0)}ms)'
        : 'p50=${p50Us.toStringAsFixed(0)}us, p99=${p99Us.toStringAsFixed(0)}us (<${slaUs.toStringAsFixed(0)}us)';
    return '$name [$iterations]: $unit ${passed ? "OK" : "FAIL"}';
  }
}

/// Output of the 5-node topology stress & zero-knowledge relay benchmark.
class FiveNodeStressReport {
  const FiveNodeStressReport({
    required this.dmLatency,
    required this.broadcastsDeliveredPerPeer,
    required this.zeroRelayLeakage,
    required this.stealthBatteryAdapted,
    required this.queueBoundsRespected,
  });

  final LatencyStats dmLatency;
  final bool broadcastsDeliveredPerPeer;
  final bool zeroRelayLeakage;
  final bool stealthBatteryAdapted;
  final bool queueBoundsRespected;

  bool get passed =>
      dmLatency.passed &&
      broadcastsDeliveredPerPeer &&
      zeroRelayLeakage &&
      stealthBatteryAdapted &&
      queueBoundsRespected;
}

/// Combined result of running all pure-Dart mesh p99 benchmarks.
class MeshP99SuiteResult {
  const MeshP99SuiteResult({
    required this.framing,
    required this.chunking,
    required this.routing,
    required this.e2ee,
    required this.fiveNode,
  });

  final LatencyStats framing;
  final LatencyStats chunking;
  final LatencyStats routing;
  final LatencyStats e2ee;
  final FiveNodeStressReport fiveNode;

  bool get allPassed =>
      framing.passed &&
      chunking.passed &&
      routing.passed &&
      e2ee.passed &&
      fiveNode.passed;

  String toMultilineReport() {
    final lines = [
      'Phase 5 P99 Benchmark ${allPassed ? "PASS" : "WARN"}:',
      '• ${framing.formatSummary()}',
      '• ${chunking.formatSummary()}',
      '• ${routing.formatSummary()}',
      '• ${e2ee.formatSummary()}',
      '• ${fiveNode.dmLatency.formatSummary()} | leak=0:${fiveNode.zeroRelayLeakage}',
    ];
    return lines.join('\n');
  }
}

/// Computes the nearest-rank percentile in microseconds from a pre-sorted sample list.
double percentileUs(List<int> sortedUs, double percentile) {
  if (sortedUs.isEmpty) return 0;
  final idx = ((percentile / 100.0) * sortedUs.length)
          .ceil()
          .clamp(1, sortedUs.length) -
      1;
  return sortedUs[idx].toDouble();
}

/// Pure-Dart p99 latency & 5-node stress benchmarks shared between test suites and Mesh Lab.
abstract final class MeshP99Benchmark {
  static LatencyStats benchmarkFraming({
    int iterations = 2000,
    double slaUs = 1000.0,
  }) {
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

    for (var i = 0; i < 64; i++) {
      PacketSerializer.decode(PacketSerializer.encode(packet));
    }

    final latenciesUs = <int>[];
    final sw = Stopwatch();
    for (var i = 0; i < iterations; i++) {
      sw.reset();
      sw.start();
      final wire = PacketSerializer.encode(packet);
      final decoded = PacketSerializer.decode(wire);
      sw.stop();
      if (decoded.messageId != packet.messageId) {
        throw StateError('Framing verification mismatch on iteration $i');
      }
      latenciesUs.add(sw.elapsedMicroseconds);
    }

    latenciesUs.sort();
    return LatencyStats(
      name: 'Framing',
      iterations: iterations,
      p50Us: percentileUs(latenciesUs, 50),
      p95Us: percentileUs(latenciesUs, 95),
      p99Us: percentileUs(latenciesUs, 99),
      slaUs: slaUs,
    );
  }

  static LatencyStats benchmarkChunkAndReassemble({
    int iterations = 500,
    double slaUs = 5000.0,
  }) {
    final msg500 = 'M' * 500;
    for (var w = 0; w < 32; w++) {
      final warmBuf = ReassemblyBuffer();
      final warmChunks = MessageChunker.chunkText(
        text: msg500,
        messageId: w + 900000,
        recipientHint: RecipientHint.broadcast,
      );
      warmBuf.add(warmChunks[2]);
      warmBuf.add(warmChunks[0]);
      warmBuf.add(warmChunks[1]);
    }
    final latenciesUs = <int>[];
    final sw = Stopwatch();

    for (var i = 0; i < iterations; i++) {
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
      if (out?.payload.length != 500) {
        throw StateError('Reassembly verification mismatch on iteration $i');
      }
      latenciesUs.add(sw.elapsedMicroseconds);
    }

    latenciesUs.sort();
    return LatencyStats(
      name: 'Chunk+Reassemble',
      iterations: iterations,
      p50Us: percentileUs(latenciesUs, 50),
      p95Us: percentileUs(latenciesUs, 95),
      p99Us: percentileUs(latenciesUs, 99),
      slaUs: slaUs,
    );
  }

  static LatencyStats benchmarkDedupAndScheduler({
    int iterations = 2000,
    double slaUs = 2000.0,
  }) {
    final cache = SeenPacketCache(maxEntries: 512);
    final scheduler = RelayScheduler(maxQueueSize: 256, defaultMaxAttempts: 1);
    final payload = Uint8List.fromList([1, 2, 3, 4]);

    final warmCache = SeenPacketCache(maxEntries: 64);
    final warmSched = RelayScheduler(maxQueueSize: 32, defaultMaxAttempts: 1);
    for (var w = 0; w < 48; w++) {
      final wp = MeshPacket(
        packetType: PacketType.broadcast,
        encrypted: false,
        messageId: w + 1,
        chunkIndex: 0,
        chunkTotal: 1,
        recipientHint: RecipientHint.broadcast,
        codec: PacketCodec.rawUtf8,
        priority: w % 4,
        payload: payload,
      );
      if (!warmCache.markSeenOrCheckDuplicate(wp.messageId, 0, nowMs: w)) {
        warmSched.enqueue(wp, nowMs: w);
      }
      final due = warmSched.nextDue(nowMs: w);
      if (due != null) warmSched.markTransmitted(due.queueId, nowMs: w);
    }

    final latenciesUs = <int>[];
    final sw = Stopwatch();
    for (var i = 0; i < iterations; i++) {
      final pkt = MeshPacket(
        packetType: PacketType.broadcast,
        encrypted: false,
        messageId: i + 1,
        chunkIndex: 0,
        chunkTotal: 1,
        recipientHint: RecipientHint.broadcast,
        codec: PacketCodec.rawUtf8,
        priority: i % 4,
        payload: payload,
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
      if (scheduler.length > 256 || cache.size > 512) {
        throw StateError('Bounded cache/queue overflow on iteration $i');
      }
      latenciesUs.add(sw.elapsedMicroseconds);
    }

    latenciesUs.sort();
    return LatencyStats(
      name: 'Dedup+Scheduler',
      iterations: iterations,
      p50Us: percentileUs(latenciesUs, 50),
      p95Us: percentileUs(latenciesUs, 95),
      p99Us: percentileUs(latenciesUs, 99),
      slaUs: slaUs,
    );
  }

  static Future<LatencyStats> benchmarkE2eeSealOpen({
    int iterations = 100,
    int warmup = 8,
    double slaUs = 80000.0,
  }) async {
    final alice = await MeshIdentity.generate(callsign: 'ALICE');
    final bob = await MeshIdentity.generate(callsign: 'BOB');

    for (var w = 0; w < warmup; w++) {
      final warm = await MeshCryptoBox.sealAuthenticatedMessage(
        plaintext: 'warmup-$w',
        sender: alice,
        recipientX25519PublicKey: bob.x25519PublicKey,
      );
      await MeshCryptoBox.openAuthenticatedMessage(sealedBytes: warm, recipient: bob);
    }

    final latenciesUs = <int>[];
    final sw = Stopwatch();
    for (var i = 0; i < iterations; i++) {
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
      if (!clear.signatureVerified) {
        throw StateError('Ed25519 signature verification failed on iteration $i');
      }
      latenciesUs.add(sw.elapsedMicroseconds);
    }

    latenciesUs.sort();
    return LatencyStats(
      name: 'E2EE Seal+Open',
      iterations: iterations,
      p50Us: percentileUs(latenciesUs, 50),
      p95Us: percentileUs(latenciesUs, 95),
      p99Us: percentileUs(latenciesUs, 99),
      slaUs: slaUs,
    );
  }

  static Future<FiveNodeStressReport> benchmarkFiveNodeMesh({
    int dmMessages = 25,
    int broadcasts = 15,
    double slaUs = 50000.0,
  }) async {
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

    net.connectBidirectional('P0', 'P1');
    net.connectBidirectional('P1', 'P2');
    net.connectBidirectional('P2', 'P3');
    net.connectBidirectional('P3', 'P4');
    net.connectBidirectional('P1', 'P3');

    try {
      for (final node in nodes) {
        await node.start();
      }

      final stealthAdapted = nodes[4].profile == DutyCycleProfile.stealth;
      Future<void> deliverMultiHopDm(String payload) async {
        final beforeCount = receivedByNode[4]!.length;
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
        if (receivedByNode[4]!.length != beforeCount + 1 ||
            receivedByNode[4]!.last.body != payload) {
          throw StateError('5-node multi-hop DM delivery failed: $payload');
        }
      }

      // Warmup relay stream & scheduler JIT paths before timing
      await deliverMultiHopDm('WARMUP-DM-0');

      final latenciesUs = <int>[];
      final sw = Stopwatch();

      for (var i = 0; i < dmMessages; i++) {
        final payload = 'STRESS-DM-$i: emergency beacon payload';
        sw.reset();
        sw.start();
        await deliverMultiHopDm(payload);
        sw.stop();
        latenciesUs.add(sw.elapsedMicroseconds);
      }

      for (var i = 0; i < broadcasts; i++) {
        await nodes[2].sendBroadcast(text: 'MESH-BROADCAST-$i');
      }
      for (var round = 0; round < 4; round++) {
        for (final n in nodes) {
          await n.flushRelayQueue(maxFrames: 32);
        }
        await Future<void>.delayed(Duration.zero);
      }

      var boundsOk = true;
      var broadcastsOk = true;
      for (var i = 0; i < 5; i++) {
        if (nodes[i].relayScheduler.length > ProtocolConstants.maxRelayQueueSize ||
            nodes[i].seenCache.size > ProtocolConstants.maxSeenCacheSize) {
          boundsOk = false;
        }
        if (i != 2) {
          final count = receivedByNode[i]!.where((m) => !m.encrypted).length;
          if (count != broadcasts) broadcastsOk = false;
        }
      }
      final zeroLeakage = receivedByNode[2]!.where((m) => m.encrypted).isEmpty;

      latenciesUs.sort();
      return FiveNodeStressReport(
        dmLatency: LatencyStats(
          name: '5-Node Multi-Hop',
          iterations: dmMessages,
          p50Us: percentileUs(latenciesUs, 50),
          p95Us: percentileUs(latenciesUs, 95),
          p99Us: percentileUs(latenciesUs, 99),
          slaUs: slaUs,
        ),
        broadcastsDeliveredPerPeer: broadcastsOk,
        zeroRelayLeakage: zeroLeakage,
        stealthBatteryAdapted: stealthAdapted,
        queueBoundsRespected: boundsOk,
      );
    } finally {
      for (final node in nodes) {
        await node.dispose();
      }
      await net.dispose();
    }
  }

  static Future<MeshP99SuiteResult> runSuite({bool compactMobile = false}) async {
    final framing = benchmarkFraming(iterations: compactMobile ? 400 : 2000);
    final chunking = benchmarkChunkAndReassemble(iterations: compactMobile ? 120 : 500);
    final routing = benchmarkDedupAndScheduler(iterations: compactMobile ? 400 : 2000);
    final e2ee = await benchmarkE2eeSealOpen(
      iterations: compactMobile ? 8 : 100,
      warmup: compactMobile ? 2 : 8,
    );
    final fiveNode = await benchmarkFiveNodeMesh(
      dmMessages: compactMobile ? 4 : 25,
      broadcasts: compactMobile ? 4 : 15,
    );
    return MeshP99SuiteResult(
      framing: framing,
      chunking: chunking,
      routing: routing,
      e2ee: e2ee,
      fiveNode: fiveNode,
    );
  }
}
