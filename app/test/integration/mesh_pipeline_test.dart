import 'dart:io';

import 'package:ble_mesh/features/chat/data/chat_repository_impl.dart';
import 'package:ble_mesh/features/chat/domain/chat_message.dart';
import 'package:ble_mesh/infrastructure/api/api_client.dart';
import 'package:ble_mesh/infrastructure/api/endpoints/directory_api.dart';
import 'package:ble_mesh/infrastructure/ble/ble_platform.dart';
import 'package:ble_mesh/infrastructure/db/app_database.dart';
import 'package:ble_mesh/infrastructure/db/daos/message_dao.dart';
import 'package:ble_mesh/infrastructure/db/daos/relay_queue_dao.dart';
import 'package:ble_mesh/infrastructure/db/daos/seen_packet_dao.dart';
import 'package:ble_mesh/features/contacts/data/contact_repository_impl.dart';
import 'package:ble_mesh/mesh_core/crypto/identity.dart';
import 'package:ble_mesh/mesh_core/framing/generated_protocol.dart';
import 'package:ble_mesh/mesh_core/routing/dedup.dart';
import 'package:ble_mesh/mesh_core/routing/scheduler.dart';
import 'package:ble_mesh/mesh_core/transport/ble_transport.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SQLite Persistence, Restart Survival, & Architecture Rules', () {
    test('Relay queue and seen-packet dedup survive simulated app restart via SQLite DAOs', () async {
      final tmpDir = Directory.systemTemp.createTempSync('ble_mesh_db_');
      final dbPath = '${tmpDir.path}/mesh_restart.db';

      // Session 1: Create identity, enqueue encrypted message, persist DAOs.
      final db1 = await AppDatabase.open(customPath: dbPath);
      final relayDao1 = RelayQueueDao(db1);
      final seenDao1 = SeenPacketDao(db1);
      final msgDao1 = MessageDao(db1);

      final alice = await MeshIdentity.generate(callsign: 'ALPHA');
      final bob = await MeshIdentity.generate(callsign: 'BRAVO');
      final net = VirtualMeshNetwork();
      final engine1 = MeshNodeEngine(identity: alice, transport: net.createNode('A'));

      final msgId = await engine1.sendDirectMessage(
        plaintext: 'Persisted across restart payload',
        recipientX25519PublicKey: bob.x25519PublicKey,
      );
      expect(engine1.relayScheduler.length, greaterThanOrEqualTo(1));

      await relayDao1.syncQueue(engine1.relayScheduler.snapshot());
      await seenDao1.upsertAll(engine1.seenCache.snapshot());

      final chatRepo1 = ChatRepositoryImpl(msgDao1);
      await chatRepo1.saveMessage(
        ChatMessage(
          id: 'out-$msgId',
          messageId: msgId,
          peerHintHex: bob.hintHex,
          isOutbound: true,
          body: 'Persisted across restart payload',
          status: 'queued',
          hopCount: 0,
          chunkTotal: 1,
          encrypted: true,
          signatureVerified: true,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      await engine1.dispose();
      await db1.close();

      // Session 2: Re-open same SQLite database and restore state.
      final db2 = await AppDatabase.open(customPath: dbPath);
      final relayDao2 = RelayQueueDao(db2);
      final seenDao2 = SeenPacketDao(db2);
      final msgDao2 = MessageDao(db2);

      final restoredQueue = await relayDao2.loadAll();
      final restoredSeen = await seenDao2.loadActive();
      expect(restoredQueue.length, greaterThanOrEqualTo(1));
      expect(restoredSeen.length, greaterThanOrEqualTo(1));

      final scheduler2 = RelayScheduler()..restore(restoredQueue);
      final seen2 = SeenPacketCache()..restore(restoredSeen);
      expect(scheduler2.length, equals(restoredQueue.length));
      expect(seen2.containsActive(msgId, 0), isTrue);

      final chatHistory = await ChatRepositoryImpl(msgDao2).loadMessages();
      expect(chatHistory.length, equals(1));
      expect(chatHistory.first.body, equals('Persisted across restart payload'));

      await db2.close();
      await net.dispose();
      tmpDir.deleteSync(recursive: true);
    });

    test('QR contact import + ContactRepositoryImpl persists verified Ed25519 contacts', () async {
      final db = await AppDatabase.open(inMemory: true);
      final apiClient = ApiClient(baseUrl: 'http://127.0.0.1:9999');
      final repo = ContactRepositoryImpl(
        database: db,
        directoryApi: DirectoryApi(apiClient),
      );

      final peer = await MeshIdentity.generate(callsign: 'CHARLIE-09');
      final uri = await peer.toContactUri();
      final res = await repo.addFromQrUri(uri);
      expect(res.isSuccess, isTrue);

      final list = await repo.listContacts();
      expect(list.length, equals(1));
      expect(list.first.alias, equals('CHARLIE-09'));
      expect(list.first.verified, isTrue);
      expect(list.first.hintHex, equals(peer.hintHex));

      apiClient.dispose();
      await db.close();
    });

    test('BlePlatform simulation fallback supports Phase 1 HELLO and v1 mesh roundtrip', () async {
      final net = VirtualMeshNetwork();
      final platformA = BlePlatform(
        fallbackTransport: net.createNode('A'),
        forceSimulation: true,
      );
      final platformB = BlePlatform(
        fallbackTransport: net.createNode('B'),
        forceSimulation: true,
      );
      net.connectBidirectional('A', 'B');

      final idA = await MeshIdentity.generate(callsign: 'SIM-A');
      final idB = await MeshIdentity.generate(callsign: 'SIM-B');
      final engineA = MeshNodeEngine(identity: idA, transport: platformA);
      final engineB = MeshNodeEngine(identity: idB, transport: platformB);

      final beacons = <DiscoveredBeacon>[];
      engineB.discoveredBeacons.listen(beacons.add);

      await engineA.start();
      await engineB.start();
      await engineA.sendRawHelloBeacon();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(beacons.length, equals(1));
      expect(beacons.first.payloadText, equals('HELLO'));
      expect(ProtocolConstants.companyId, equals(0xFFFF));

      await engineA.dispose();
      await engineB.dispose();
      await platformA.dispose();
      await platformB.dispose();
      await net.dispose();
    });

    test('Architecture dependency matrix guard across all layers', () {
      final libDir = Directory('lib');
      final dartFiles = libDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));

      for (final file in dartFiles) {
        final normPath = file.path.replaceAll('\\', '/');
        final content = file.readAsStringSync();
        final importLines = content
            .split('\n')
            .where((l) => l.trimLeft().startsWith('import '))
            .join('\n');

        if (normPath.contains('lib/mesh_core/')) {
          expect(importLines.contains('package:flutter'), isFalse, reason: '$normPath imports flutter');
          expect(importLines.contains('infrastructure/'), isFalse, reason: '$normPath imports infrastructure');
          expect(importLines.contains('features/'), isFalse, reason: '$normPath imports features');
        } else if (normPath.contains('lib/infrastructure/')) {
          expect(importLines.contains('features/'), isFalse, reason: '$normPath imports features');
        } else if (RegExp(r'lib/features/([^/]+)/domain/').hasMatch(normPath)) {
          expect(importLines.contains('infrastructure/'), isFalse, reason: '$normPath domain imports infrastructure');
          final featureName = RegExp(r'lib/features/([^/]+)/').firstMatch(normPath)!.group(1)!;
          final otherFeatures = ['onboarding', 'contacts', 'chat', 'mesh', 'settings']
              .where((f) => f != featureName);
          for (final other in otherFeatures) {
            expect(importLines.contains('features/$other/'), isFalse,
                reason: '$normPath imports other feature $other');
          }
        } else if (RegExp(r'lib/features/([^/]+)/data/').hasMatch(normPath)) {
          final featureName = RegExp(r'lib/features/([^/]+)/').firstMatch(normPath)!.group(1)!;
          final otherFeatures = ['onboarding', 'contacts', 'chat', 'mesh', 'settings']
              .where((f) => f != featureName);
          for (final other in otherFeatures) {
            expect(importLines.contains('features/$other/presentation/'), isFalse,
                reason: '$normPath imports $other presentation');
          }
        }
      }
    });
  });
}
