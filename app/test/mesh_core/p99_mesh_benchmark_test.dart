import 'package:ble_mesh/mesh_core/transport/p99_benchmark.dart';
import 'package:test/test.dart';

void main() {
  group('P99 Latency & 5-Node Stress Benchmarks', () {
    test('Framing serialize + decode p99 latency < 1000 us across 2000 packets', () {
      final stats = MeshP99Benchmark.benchmarkFraming(iterations: 2000, slaUs: 1000.0);
      // ignore: avoid_print
      print('Framing 2000x (us): p50=${stats.p50Us}, p95=${stats.p95Us}, p99=${stats.p99Us}');
      expect(stats.p99Us, lessThan(1000.0));
    });

    test('Chunking + out-of-order reassembly p99 latency < 5000 us across 500x 500-char messages', () {
      final stats = MeshP99Benchmark.benchmarkChunkAndReassemble(iterations: 500, slaUs: 5000.0);
      // ignore: avoid_print
      print('Chunk+Reassemble 500x (us): p50=${stats.p50Us}, p95=${stats.p95Us}, p99=${stats.p99Us}');
      expect(stats.p99Us, lessThan(5000.0));
    });

    test('Dedup + RelayScheduler p99 latency < 2000 us under 2000-packet burst', () {
      final stats = MeshP99Benchmark.benchmarkDedupAndScheduler(iterations: 2000, slaUs: 2000.0);
      // ignore: avoid_print
      print('Dedup+Scheduler 2000x (us): p50=${stats.p50Us}, p95=${stats.p95Us}, p99=${stats.p99Us}');
      expect(stats.p99Us, lessThan(2000.0));
    });

    test('E2EE SealedBox + Ed25519 sign/open p99 latency < 80000 us (80 ms) across 100 messages', () async {
      final stats = await MeshP99Benchmark.benchmarkE2eeSealOpen(iterations: 100, warmup: 8, slaUs: 80000.0);
      // ignore: avoid_print
      print('E2EE Seal+Open 100x (us): p50=${stats.p50Us}, p95=${stats.p95Us}, p99=${stats.p99Us}');
      expect(stats.p99Us, lessThan(80000.0));
    });

    test('Phase 5 five-phone mesh stress test: multi-hop delivery, bounds, battery adaptation, p99 hop latency', () async {
      final report = await MeshP99Benchmark.benchmarkFiveNodeMesh(
        dmMessages: 25,
        broadcasts: 15,
        slaUs: 50000.0,
      );
      // ignore: avoid_print
      print(
        '5-Node Multi-Hop E2EE DM (us): p50=${report.dmLatency.p50Us}, p95=${report.dmLatency.p95Us}, p99=${report.dmLatency.p99Us}',
      );
      expect(report.stealthBatteryAdapted, isTrue);
      expect(report.broadcastsDeliveredPerPeer, isTrue);
      expect(report.zeroRelayLeakage, isTrue);
      expect(report.queueBoundsRespected, isTrue);
      expect(report.dmLatency.p99Us, lessThan(50000.0));
    });
  });
}
