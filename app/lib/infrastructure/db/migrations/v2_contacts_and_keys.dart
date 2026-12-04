import 'package:sqflite/sqflite.dart';

/// SQLite migration v2: local cryptographic identity and verified peer contacts.
Future<void> applyMigrationV2(Database db) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS local_identity (
      slot_id         INTEGER PRIMARY KEY CHECK (slot_id = 1),
      callsign        TEXT NOT NULL,
      master_seed_hex TEXT NOT NULL,
      x25519_pk_hex   TEXT NOT NULL,
      ed25519_pk_hex  TEXT NOT NULL,
      hint_hex        TEXT NOT NULL,
      created_at_ms   INTEGER NOT NULL
    )
  ''');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS contacts (
      hint_hex        TEXT PRIMARY KEY,
      alias           TEXT NOT NULL,
      x25519_pk_hex   TEXT NOT NULL,
      ed25519_pk_hex  TEXT,
      verified        INTEGER NOT NULL DEFAULT 0,
      last_seen_ms    INTEGER,
      created_at_ms   INTEGER NOT NULL
    )
  ''');
}
