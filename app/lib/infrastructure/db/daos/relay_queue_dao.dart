import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../../mesh_core/framing/serializer.dart';
import '../../../mesh_core/routing/scheduler.dart';
import '../app_database.dart';

/// Persists store-and-forward relay queue entries so packets survive app restart.
class RelayQueueDao {
  RelayQueueDao(this._appDb);
  final AppDatabase _appDb;

  Future<void> syncQueue(List<QueuedRelayPacket> items) async {
    await _appDb.db.transaction((txn) async {
      await txn.delete('relay_queue');
      if (items.isEmpty) return;
      final batch = txn.batch();
      for (final item in items) {
        batch.insert(
          'relay_queue',
          {
            'queue_id': item.queueId,
            'message_id': item.messageId,
            'chunk_index': item.chunkIndex,
            'packet_bytes': item.rawBytes,
            'priority': item.priority,
            'ttl': item.packet.ttl,
            'hop_count': item.packet.hopCount,
            'attempts': item.attempts,
            'max_attempts': item.maxAttempts,
            'enqueued_at_ms': item.enqueuedAtMs,
            'next_tx_at_ms': item.nextTxAtMs,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<List<QueuedRelayPacket>> loadAll() async {
    final rows = await _appDb.db.query(
      'relay_queue',
      orderBy: 'priority DESC, enqueued_at_ms ASC',
    );
    final items = <QueuedRelayPacket>[];
    for (final r in rows) {
      final rawBytes = Uint8List.fromList((r['packet_bytes'] as List<int>));
      try {
        final packet = PacketSerializer.decode(rawBytes);
        items.add(
          QueuedRelayPacket(
            queueId: r['queue_id'] as String,
            messageId: (r['message_id'] as num).toInt(),
            chunkIndex: (r['chunk_index'] as num).toInt(),
            packet: packet,
            rawBytes: rawBytes,
            priority: (r['priority'] as num).toInt(),
            enqueuedAtMs: (r['enqueued_at_ms'] as num).toInt(),
            attempts: (r['attempts'] as num).toInt(),
            maxAttempts: (r['max_attempts'] as num).toInt(),
            nextTxAtMs: (r['next_tx_at_ms'] as num).toInt(),
          ),
        );
      } catch (_) {
        // Ignore corrupted persisted rows gracefully.
      }
    }
    return items;
  }

  Future<void> clear() async {
    await _appDb.db.delete('relay_queue');
  }
}
