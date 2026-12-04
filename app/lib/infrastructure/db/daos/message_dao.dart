import 'package:sqflite/sqflite.dart';

import '../app_database.dart';

class StoredMessageRow {
  const StoredMessageRow({
    required this.id,
    required this.messageId,
    required this.peerHintHex,
    required this.direction,
    required this.body,
    required this.status,
    required this.hopCount,
    required this.chunkTotal,
    required this.encrypted,
    required this.verified,
    required this.createdAtMs,
  });

  final String id;
  final int messageId;
  final String peerHintHex;
  final String direction; // 'outbound' | 'inbound'
  final String body;
  final String status; // 'queued' | 'broadcast' | 'delivered'
  final int hopCount;
  final int chunkTotal;
  final bool encrypted;
  final bool verified;
  final int createdAtMs;
}

/// Persists assembled local chat messages and delivery metadata.
class MessageDao {
  MessageDao(this._appDb);
  final AppDatabase _appDb;

  Future<void> insert(StoredMessageRow row) async {
    await _appDb.db.insert(
      'messages',
      {
        'id': row.id,
        'message_id': row.messageId,
        'peer_hint_hex': row.peerHintHex.toLowerCase(),
        'direction': row.direction,
        'body': row.body,
        'status': row.status,
        'hop_count': row.hopCount,
        'chunk_total': row.chunkTotal,
        'encrypted': row.encrypted ? 1 : 0,
        'verified': row.verified ? 1 : 0,
        'created_at_ms': row.createdAtMs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateStatus(int messageId, String status) async {
    await _appDb.db.update(
      'messages',
      {'status': status},
      where: 'message_id = ?',
      whereArgs: [messageId],
    );
  }

  Future<List<StoredMessageRow>> listByPeer(String peerHintHex, {int limit = 200}) async {
    final rows = await _appDb.db.query(
      'messages',
      where: 'peer_hint_hex = ?',
      whereArgs: [peerHintHex.toLowerCase()],
      orderBy: 'created_at_ms ASC',
      limit: limit,
    );
    return rows.map(_mapRow).toList(growable: false);
  }

  Future<List<StoredMessageRow>> listAll({int limit = 300}) async {
    final rows = await _appDb.db.query(
      'messages',
      orderBy: 'created_at_ms ASC',
      limit: limit,
    );
    return rows.map(_mapRow).toList(growable: false);
  }

  StoredMessageRow _mapRow(Map<String, Object?> r) => StoredMessageRow(
        id: r['id'] as String,
        messageId: (r['message_id'] as num).toInt(),
        peerHintHex: r['peer_hint_hex'] as String,
        direction: r['direction'] as String,
        body: r['body'] as String,
        status: r['status'] as String,
        hopCount: (r['hop_count'] as num).toInt(),
        chunkTotal: (r['chunk_total'] as num).toInt(),
        encrypted: (r['encrypted'] as num).toInt() == 1,
        verified: (r['verified'] as num).toInt() == 1,
        createdAtMs: (r['created_at_ms'] as num).toInt(),
      );

  Future<void> clear() async {
    await _appDb.db.delete('messages');
  }
}
