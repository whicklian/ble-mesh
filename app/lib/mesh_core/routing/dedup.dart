import 'dart:collection';

import '../framing/generated_protocol.dart';

/// Persisted deduplication record for a `(messageId, chunkIndex)` tuple.
class SeenPacketEntry {
  const SeenPacketEntry({
    required this.dedupKey,
    required this.messageId,
    required this.chunkIndex,
    required this.firstSeenMs,
    required this.expiresAtMs,
  });

  final String dedupKey;
  final int messageId;
  final int chunkIndex;
  final int firstSeenMs;
  final int expiresAtMs;
}

/// Bounded LRU + replay-window deduplication cache for BLE mesh packets.
class SeenPacketCache {
  SeenPacketCache({
    this.maxEntries = ProtocolConstants.maxSeenCacheSize,
    this.replayWindowMs = ProtocolConstants.replayWindowMs,
  });

  final int maxEntries;
  final int replayWindowMs;
  final LinkedHashMap<String, SeenPacketEntry> _entries = LinkedHashMap<String, SeenPacketEntry>();

  int totalChecked = 0;
  int totalDuplicatesDropped = 0;
  int totalEvicted = 0;

  int get size => _entries.length;

  /// Restores persisted entries that have not yet expired.
  void restore(Iterable<SeenPacketEntry> entries, {int? nowMs}) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    for (final entry in entries) {
      if (entry.expiresAtMs > now && _entries.length < maxEntries) {
        _entries[entry.dedupKey] = entry;
      }
    }
  }

  /// Exports active entries for SQLite persistence.
  List<SeenPacketEntry> snapshot({int? nowMs}) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    pruneExpired(now);
    return _entries.values.toList(growable: false);
  }

  /// Checks if `(messageId, chunkIndex)` was already seen inside the active replay window.
  ///
  /// Returns `true` if the packet is a duplicate and should be dropped.
  /// Returns `false` if fresh, and records the packet in the cache.
  bool markSeenOrCheckDuplicate(
    int messageId,
    int chunkIndex, {
    int? nowMs,
  }) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    totalChecked++;
    final key = '$messageId:$chunkIndex';

    final existing = _entries[key];
    if (existing != null) {
      if (existing.expiresAtMs > now) {
        // Refresh LRU order.
        _entries.remove(key);
        _entries[key] = existing;
        totalDuplicatesDropped++;
        return true;
      }
      _entries.remove(key);
    }

    if (_entries.length >= maxEntries) {
      while (_entries.isNotEmpty && _entries.values.first.expiresAtMs <= now) {
        _entries.remove(_entries.keys.first);
      }
      while (_entries.length >= maxEntries) {
        _entries.remove(_entries.keys.first);
        totalEvicted++;
      }
    }

    _entries[key] = SeenPacketEntry(
      dedupKey: key,
      messageId: messageId,
      chunkIndex: chunkIndex,
      firstSeenMs: now,
      expiresAtMs: now + replayWindowMs,
    );
    return false;
  }

  /// Checks membership without mutating the cache.
  bool containsActive(int messageId, int chunkIndex, {int? nowMs}) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final entry = _entries['$messageId:$chunkIndex'];
    return entry != null && entry.expiresAtMs > now;
  }

  /// Removes all entries whose replay window has expired.
  int pruneExpired([int? nowMs]) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final before = _entries.length;
    _entries.removeWhere((_, value) => value.expiresAtMs <= now);
    return before - _entries.length;
  }

  void clear() {
    _entries.clear();
    totalChecked = 0;
    totalDuplicatesDropped = 0;
    totalEvicted = 0;
  }
}
