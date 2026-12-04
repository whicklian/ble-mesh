import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/config/constants.dart';
import 'migrations/v1_initial.dart';
import 'migrations/v2_contacts_and_keys.dart';

/// Manages SQLite initialization, migrations (v1 & v2), preferences, contacts, and identity rows.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  static Future<AppDatabase> open({
    String? customPath,
    bool inMemory = false,
  }) async {
    if (!kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS)) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final String dbPath;
    if (inMemory) {
      dbPath = inMemoryDatabasePath;
    } else if (customPath != null) {
      dbPath = customPath;
    } else {
      final base = await getDatabasesPath();
      dbPath = p.join(base, AppConstants.sqliteDatabaseName);
    }

    final db = await openDatabase(
      dbPath,
      version: AppConstants.sqliteSchemaVersion,
      onCreate: (database, version) async {
        await applyMigrationV1(database);
        if (version >= 2) {
          await applyMigrationV2(database);
        }
      },
      onUpgrade: (database, oldVersion, newVersion) async {
        if (oldVersion < 1) {
          await applyMigrationV1(database);
        }
        if (oldVersion < 2 && newVersion >= 2) {
          await applyMigrationV2(database);
        }
      },
    );
    return AppDatabase._(db);
  }

  Future<String?> getPreference(String key) async {
    final rows = await db.query(
      'preferences',
      where: 'pref_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['pref_value'] as String?;
  }

  Future<void> setPreference(String key, String value) async {
    await db.insert(
      'preferences',
      {'pref_key': key, 'pref_value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> saveLocalIdentity({
    required String callsign,
    required String masterSeedHex,
    required String x25519PkHex,
    required String ed25519PkHex,
    required String hintHex,
    required int createdAtMs,
  }) async {
    await db.insert(
      'local_identity',
      {
        'slot_id': 1,
        'callsign': callsign,
        'master_seed_hex': masterSeedHex,
        'x25519_pk_hex': x25519PkHex,
        'ed25519_pk_hex': ed25519PkHex,
        'hint_hex': hintHex,
        'created_at_ms': createdAtMs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, Object?>?> loadLocalIdentity() async {
    final rows = await db.query('local_identity', where: 'slot_id = 1', limit: 1);
    if (rows.isEmpty) return null;
    return rows.first;
  }

  Future<void> clearLocalIdentity() async {
    await db.delete('local_identity');
  }

  Future<void> upsertContact({
    required String hintHex,
    required String alias,
    required String x25519PkHex,
    String? ed25519PkHex,
    required bool verified,
    int? lastSeenMs,
    int? createdAtMs,
  }) async {
    await db.insert(
      'contacts',
      {
        'hint_hex': hintHex.toLowerCase(),
        'alias': alias,
        'x25519_pk_hex': x25519PkHex.toLowerCase(),
        'ed25519_pk_hex': ed25519PkHex?.toLowerCase(),
        'verified': verified ? 1 : 0,
        'last_seen_ms': lastSeenMs,
        'created_at_ms': createdAtMs ?? DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, Object?>>> listContacts() async {
    return db.query('contacts', orderBy: 'alias ASC');
  }

  Future<void> deleteContact(String hintHex) async {
    await db.delete('contacts', where: 'hint_hex = ?', whereArgs: [hintHex.toLowerCase()]);
  }

  Future<void> close() async {
    await db.close();
  }
}
