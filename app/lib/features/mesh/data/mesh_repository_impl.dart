import 'dart:isolate';
import 'dart:typed_data';

import '../../../infrastructure/ble/ble_platform.dart';
import '../../../infrastructure/db/daos/relay_queue_dao.dart';
import '../../../infrastructure/db/daos/seen_packet_dao.dart';
import '../../../mesh_core/crypto/identity.dart';
import '../../../mesh_core/framing/chunker.dart';
import '../../../mesh_core/framing/packet.dart';
import '../../../mesh_core/framing/serializer.dart';
import '../../../mesh_core/routing/dedup.dart';
import '../../../mesh_core/routing/scheduler.dart';
import '../../../mesh_core/transport/ble_transport.dart';
import '../../../mesh_core/transport/p99_benchmark.dart';
import '../domain/mesh_repository.dart';

class MeshRepositoryImpl implements MeshRepository {
  MeshRepositoryImpl({
    required BlePlatform blePlatform,
    required RelayQueueDao relayQueueDao,
    required SeenPacketDao seenPacketDao,
  })  : _blePlatform = blePlatform, // ignore: prefer_initializing_formals
        _relayQueueDao = relayQueueDao, // ignore: prefer_initializing_formals
        _seenPacketDao = seenPacketDao; // ignore: prefer_initializing_formals

  final BlePlatform _blePlatform;
  final RelayQueueDao _relayQueueDao;
  final SeenPacketDao _seenPacketDao;

  @override
  BleTransport get transport => _blePlatform;

  @override
  bool get isSimulationMode => _blePlatform.isSimulated;

  @override
  Future<BleCapabilities> getCapabilities() => _blePlatform.getCapabilities();

  @override
  Future<bool> checkPermissions() => _blePlatform.checkPermissions();

  @override
  Future<bool> requestPermissions() => _blePlatform.requestPermissions();

  @override
  Future<bool> requestEnableBluetooth() => _blePlatform.requestEnableBluetooth();

  @override
  Stream<bool> get bluetoothStateChanges => _blePlatform.events.bluetoothStates;

  @override
  Future<void> setForegroundServiceEnabled(bool enabled, {String? statusBody}) async {
    if (enabled) {
      await _blePlatform.startForegroundService(
        title: 'AetherMesh Relay Active',
        body: statusBody ?? 'Listening for 0xFFFF / 0xA1 mesh frames',
      );
    } else {
      await _blePlatform.stopForegroundService();
    }
  }

  @override
  Future<void> setSimulationMode(bool enabled) async {
    _blePlatform.setForceSimulation(enabled);
  }

  @override
  Future<(List<QueuedRelayPacket>, List<SeenPacketEntry>)> loadPersistedRoutingState() async {
    final queue = await _relayQueueDao.loadAll();
    final seen = await _seenPacketDao.loadActive();
    return (queue, seen);
  }

  @override
  Future<void> persistRoutingState({
    required List<QueuedRelayPacket> relayQueue,
    required List<SeenPacketEntry> seenPackets,
  }) async {
    await _relayQueueDao.syncQueue(relayQueue);
    await _seenPacketDao.upsertAll(seenPackets);
  }

  @override
  Future<String> runInteractiveLabScenario(
    String scenarioId, {
    Uint8List? recipientPk,
  }) async {
    switch (scenarioId) {
      case 'phase1_hello':
        final frame = RawBeaconFrame.hello(sequence: 1);
        final wire = PacketSerializer.encodeRawBeacon(frame);
        final decoded = PacketSerializer.decodeRawBeacon(wire);
        return 'Phase 1 Beacon OK: ${wire.length}B [0xA1] "${decoded.payloadAscii}" (CRC-8 verified)';

      case 'phase2_chunk_500':
        final msg500 = List.generate(500, (i) => String.fromCharCode(65 + (i % 26))).join();
        final chunks = MessageChunker.chunkText(
          text: msg500,
          messageId: MessageChunker.generateMessageId(),
          recipientHint: Uint8List.fromList([0xFF, 0xFF, 0xFF, 0xFF]),
        );
        final buffer = ReassemblyBuffer();
        ReassembledMessage? out;
        for (final c in chunks.reversed) {
          out = buffer.add(PacketSerializer.decode(PacketSerializer.encode(c)));
        }
        return 'Phase 2 Chunking OK: 500 chars -> ${chunks.length} BLE frames -> reassembled ${out?.payload.length ?? 0} chars intact';

      case 'phase3_relay_3node':
        final net = VirtualMeshNetwork();
        final idA = await MeshIdentity.generate(callsign: 'ALPHA');
        final idB = await MeshIdentity.generate(callsign: 'BRAVO');
        final idC = await MeshIdentity.generate(callsign: 'CHARLIE');
        final nA = MeshNodeEngine(identity: idA, transport: net.createNode('A'));
        final nB = MeshNodeEngine(identity: idB, transport: net.createNode('B'));
        final nC = MeshNodeEngine(identity: idC, transport: net.createNode('C'));
        net.connectBidirectional('A', 'B');
        net.connectBidirectional('B', 'C');
        net.setNodeOnline('C', false);
        var bPlaintextCount = 0;
        var cDelivered = false;
        nB.deliveredMessages.listen((_) => bPlaintextCount++);
        nC.deliveredMessages.listen((_) => cDelivered = true);
        await nA.start();
        await nB.start();
        await nC.start();
        await nA.sendDirectMessage(
          plaintext: 'Offline relay verify A->B->C',
          recipientX25519PublicKey: idC.x25519PublicKey,
        );
        await nA.flushRelayQueue();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        net.setNodeOnline('A', false);
        net.setNodeOnline('C', true);
        await nB.flushRelayQueue();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        final relayQueued = nB.totalPacketsRelayed;
        await nA.dispose();
        await nB.dispose();
        await nC.dispose();
        await net.dispose();
        return 'Phase 3+4 Relay OK: A offline, B relayed $relayQueued encrypted frame(s) (B saw $bPlaintextCount plaintext), C decrypted=$cDelivered';

      case 'phase5_p99_bench':
        final suite = await Isolate.run(() => MeshP99Benchmark.runSuite(compactMobile: true));
        return suite.toMultilineReport();

      default:
        return 'Unknown scenario: $scenarioId';
    }
  }
}
