import 'dart:collection';
import 'dart:typed_data';

import '../framing/generated_protocol.dart';
import '../framing/packet.dart';
import '../framing/serializer.dart';

/// Battery vs. latency BLE advertising and scanning duty-cycle profiles.
enum DutyCycleProfile {
  stealth(
    label: 'Stealth / Ultra-Low',
    scanWindowMs: 1200,
    scanIntervalMs: 15000,
    advDurationMs: 600,
    advIntervalMs: 1000,
    estimatedDrainMa: 2.1,
    txPowerLevel: 0,
  ),
  balanced(
    label: 'Balanced',
    scanWindowMs: 3000,
    scanIntervalMs: 6000,
    advDurationMs: 900,
    advIntervalMs: 250,
    estimatedDrainMa: 5.4,
    txPowerLevel: 1,
  ),
  tactical(
    label: 'Tactical High',
    scanWindowMs: 5000,
    scanIntervalMs: 5500,
    advDurationMs: 1200,
    advIntervalMs: 120,
    estimatedDrainMa: 11.2,
    txPowerLevel: 2,
  ),
  continuous(
    label: 'Continuous Relay',
    scanWindowMs: 10000,
    scanIntervalMs: 10000,
    advDurationMs: 1500,
    advIntervalMs: 100,
    estimatedDrainMa: 18.6,
    txPowerLevel: 3,
  );

  const DutyCycleProfile({
    required this.label,
    required this.scanWindowMs,
    required this.scanIntervalMs,
    required this.advDurationMs,
    required this.advIntervalMs,
    required this.estimatedDrainMa,
    required this.txPowerLevel,
  });

  final String label;
  final int scanWindowMs;
  final int scanIntervalMs;
  final int advDurationMs;
  final int advIntervalMs;
  final double estimatedDrainMa;
  final int txPowerLevel;

  double get dutyRatio => (scanWindowMs / scanIntervalMs).clamp(0.0, 1.0);

  /// Adaptive battery throttling helper.
  static DutyCycleProfile adaptForBattery({
    required DutyCycleProfile preferred,
    required int batteryPercent,
    required bool isCharging,
  }) {
    if (isCharging) return preferred;
    if (batteryPercent <= 15) return DutyCycleProfile.stealth;
    if (batteryPercent <= 30 && preferred.index > DutyCycleProfile.balanced.index) {
      return DutyCycleProfile.balanced;
    }
    return preferred;
  }
}

/// Persisted relay-queue item scheduled for round-robin BLE broadcast.
class QueuedRelayPacket {
  QueuedRelayPacket({
    required this.queueId,
    required this.messageId,
    required this.chunkIndex,
    required this.packet,
    required this.rawBytes,
    required this.priority,
    required this.enqueuedAtMs,
    this.attempts = 0,
    this.maxAttempts = 3,
    int? nextTxAtMs,
  }) : nextTxAtMs = nextTxAtMs ?? enqueuedAtMs;

  final String queueId;
  final int messageId;
  final int chunkIndex;
  final MeshPacket packet;
  final Uint8List rawBytes;
  final int priority;
  final int enqueuedAtMs;
  int attempts;
  final int maxAttempts;
  int nextTxAtMs;
}

/// Bounded, persistent-ready round-robin relay scheduler with priority eviction.
class RelayScheduler {
  RelayScheduler({
    this.maxQueueSize = ProtocolConstants.maxRelayQueueSize,
    this.baseBackoffMs = 250,
    this.defaultMaxAttempts = 3,
  });

  final int maxQueueSize;
  final int baseBackoffMs;
  final int defaultMaxAttempts;

  final Map<String, QueuedRelayPacket> _byKey = <String, QueuedRelayPacket>{};
  final Map<int, Queue<String>> _messageQueues = <int, Queue<String>>{};
  final Queue<int> _roundRobinMessages = Queue<int>();
  final List<LinkedHashSet<String>> _priorityBuckets =
      List<LinkedHashSet<String>>.generate(4, (_) => LinkedHashSet<String>());

  int totalEnqueued = 0;
  int totalDispatched = 0;
  int totalEvictedOverflow = 0;
  int totalCompleted = 0;

  int get length => _byKey.length;
  bool get isEmpty => _byKey.isEmpty;

  /// Restores persisted queue items after app restart.
  void restore(Iterable<QueuedRelayPacket> items) {
    for (final item in items) {
      if (_byKey.length >= maxQueueSize) break;
      _insertInternal(item);
    }
  }

  /// Exports active queue state for SQLite persistence.
  List<QueuedRelayPacket> snapshot() => _byKey.values.toList(growable: false);

  /// Enqueues [packet] for transmission or relay. Returns `false` if duplicate key is already queued.
  bool enqueue(
    MeshPacket packet, {
    int? nowMs,
    int? maxAttempts,
  }) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final key = packet.dedupKey;
    if (_byKey.containsKey(key)) {
      return false;
    }

    if (_byKey.length >= maxQueueSize) {
      final evicted = _evictLowestPriorityOldest(incomingPriority: packet.priority);
      if (!evicted) {
        totalEvictedOverflow++;
        return false;
      }
    }

    final raw = PacketSerializer.encode(packet);
    final item = QueuedRelayPacket(
      queueId: key,
      messageId: packet.messageId,
      chunkIndex: packet.chunkIndex,
      packet: packet,
      rawBytes: raw,
      priority: packet.priority,
      enqueuedAtMs: now,
      attempts: 0,
      maxAttempts: maxAttempts ?? defaultMaxAttempts,
      nextTxAtMs: now,
    );
    _insertInternal(item);
    totalEnqueued++;
    return true;
  }

  /// Selects the next ready packet using fair round-robin across `messageId` queues.
  QueuedRelayPacket? nextDue({int? nowMs}) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (_roundRobinMessages.isEmpty) return null;

    final rounds = _roundRobinMessages.length;
    for (var i = 0; i < rounds; i++) {
      final messageId = _roundRobinMessages.removeFirst();
      final q = _messageQueues[messageId];
      if (q == null || q.isEmpty) {
        _messageQueues.remove(messageId);
        continue;
      }

      // Inspect head of this message's chunk queue; rotate if not yet due.
      final qLen = q.length;
      QueuedRelayPacket? chosen;
      for (var j = 0; j < qLen; j++) {
        final key = q.removeFirst();
        final candidate = _byKey[key];
        if (candidate == null) continue;
        if (candidate.nextTxAtMs <= now) {
          chosen = candidate;
          // Keep in queue if it still has attempts after this one, or remove on markTransmitted.
          q.addLast(key);
          break;
        }
        q.addLast(key);
      }

      if (q.isNotEmpty) {
        _roundRobinMessages.addLast(messageId);
      } else {
        _messageQueues.remove(messageId);
      }

      if (chosen != null) {
        return chosen;
      }
    }
    return null;
  }

  /// Records a broadcast attempt; removes the packet once `attempts >= maxAttempts`.
  ///
  /// Returns `true` if the packet was retired after reaching `maxAttempts`.
  bool markTransmitted(String queueId, {int? nowMs}) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final item = _byKey[queueId];
    if (item == null) return true;

    item.attempts++;
    totalDispatched++;
    if (item.attempts >= item.maxAttempts) {
      remove(queueId);
      totalCompleted++;
      return true;
    }

    // Exponential backoff bounded cleanly.
    final backoff = baseBackoffMs * (1 << (item.attempts - 1));
    item.nextTxAtMs = now + backoff;
    return false;
  }

  /// Removes a queued item explicitly.
  bool remove(String queueId) {
    final removed = _byKey.remove(queueId);
    if (removed == null) return false;
    _priorityBuckets[removed.priority.clamp(0, 3)].remove(queueId);
    final q = _messageQueues[removed.messageId];
    if (q != null) {
      q.remove(queueId);
      if (q.isEmpty) {
        _messageQueues.remove(removed.messageId);
      }
    }
    return true;
  }

  void clear() {
    _byKey.clear();
    _messageQueues.clear();
    _roundRobinMessages.clear();
    for (final bucket in _priorityBuckets) {
      bucket.clear();
    }
  }

  void _insertInternal(QueuedRelayPacket item) {
    _byKey[item.queueId] = item;
    _priorityBuckets[item.priority.clamp(0, 3)].add(item.queueId);
    var q = _messageQueues[item.messageId];
    if (q == null) {
      q = Queue<String>();
      _messageQueues[item.messageId] = q;
      _roundRobinMessages.addLast(item.messageId);
    }
    q.addLast(item.queueId);
  }

  bool _evictLowestPriorityOldest({required int incomingPriority}) {
    final limit = incomingPriority.clamp(0, 3);
    for (var p = 0; p <= limit; p++) {
      final bucket = _priorityBuckets[p];
      if (bucket.isNotEmpty) {
        final victimKey = bucket.first;
        remove(victimKey);
        totalEvictedOverflow++;
        return true;
      }
    }
    return false;
  }
}
