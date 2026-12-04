import 'package:sqflite/sqflite.dart';

import '../../../mesh_core/routing/dedup.dart';
import '../app_database.dart';

/// Persists seen packet tuples (`messageId:chunkIndex`) across app restarts.
class SeenPacketDao {
  SeenPacketDao(this._appDb);
  final AppDatabase _appDb;

  Future<void> upsertAll(List<SeenPacketEntry> entries) async {
    if (entries.isEmpty) return;
    final batch = _appDb.db.batch();
    for (final entry in entries) {
      batch.insert(
        'seen_packets',
        {
          'dedup_key': entry.dedupKey,
          'message_id': entry.messageId,
          'chunk_index': entry.chunkIndex,
          'first_seen_ms': entry.firstSeenMs,
          'expires_at_ms': entry.expiresAtMs,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<SeenPacketEntry>> loadActive({int? nowMs}) async {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    await _appDb.db.delete(
      'seen_packets',
      where: 'expires_at_ms <= ?',
      whereArgs: [now],
    );
    final rows = await _appDb.db.query('seen_packets', orderBy: 'first_seen_ms ASC');
    return rows
        .map(
          (r) => SeenPacketEntry(
            dedupKey: r['dedup_key'] as String,
            messageId: (r['message_id'] as num).toInt(),
            chunkIndex: (r['chunk_index'] as num).toInt(),
            firstSeenMs: (r['first_seen_ms'] as num).toInt(),
            expiresAtMs: (r['expires_at_ms'] as num).toInt(),
          ),
        )
        .toList(growable: false);
  }

  Future<void> clear() async {
    await _appDb.db.delete('seen_packets');
  }
}
