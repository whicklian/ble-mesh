import 'package:sqflite/sqflite.dart';

/// SQLite migration v1: messages, seen_packets deduplication, persisted relay_queue, preferences.
Future<void> applyMigrationV1(Database db) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS messages (
      id             TEXT PRIMARY KEY,
      message_id     INTEGER NOT NULL,
      peer_hint_hex  TEXT NOT NULL,
      direction      TEXT NOT NULL,
      body           TEXT NOT NULL,
      status         TEXT NOT NULL,
      hop_count      INTEGER NOT NULL DEFAULT 0,
      chunk_total    INTEGER NOT NULL DEFAULT 1,
      encrypted      INTEGER NOT NULL DEFAULT 0,
      verified       INTEGER NOT NULL DEFAULT 0,
      created_at_ms  INTEGER NOT NULL
    )
  ''');

  await db.execute('''
    CREATE INDEX IF NOT EXISTS idx_messages_peer_time
      ON messages (peer_hint_hex, created_at_ms DESC)
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS seen_packets (
      dedup_key      TEXT PRIMARY KEY,
      message_id     INTEGER NOT NULL,
      chunk_index    INTEGER NOT NULL,
      first_seen_ms  INTEGER NOT NULL,
      expires_at_ms  INTEGER NOT NULL
    )
  ''');

  await db.execute('''
    CREATE INDEX IF NOT EXISTS idx_seen_packets_expires
      ON seen_packets (expires_at_ms)
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS relay_queue (
      queue_id       TEXT PRIMARY KEY,
      message_id     INTEGER NOT NULL,
      chunk_index    INTEGER NOT NULL,
      packet_bytes   BLOB NOT NULL,
      priority       INTEGER NOT NULL,
      ttl            INTEGER NOT NULL,
      hop_count      INTEGER NOT NULL,
      attempts       INTEGER NOT NULL DEFAULT 0,
      max_attempts   INTEGER NOT NULL DEFAULT 3,
      enqueued_at_ms INTEGER NOT NULL,
      next_tx_at_ms  INTEGER NOT NULL
    )
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS preferences (
      pref_key       TEXT PRIMARY KEY,
      pref_value     TEXT NOT NULL
    )
  ''');
}
