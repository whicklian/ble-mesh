import 'dart:typed_data';

import '../../../mesh_core/routing/dedup.dart';
import '../../../mesh_core/routing/scheduler.dart';
import '../../../mesh_core/transport/ble_transport.dart';

/// Persists and coordinates mesh relay queue, seen-packet deduplication, and BLE transport.
abstract interface class MeshRepository {
  BleTransport get transport;
  Future<BleCapabilities> getCapabilities();
  Future<bool> checkPermissions();
  Future<bool> requestPermissions();
  Future<bool> requestEnableBluetooth();
  Stream<bool> get bluetoothStateChanges;
  Future<void> setForegroundServiceEnabled(bool enabled, {String? statusBody});
  Future<void> setSimulationMode(bool enabled);
  bool get isSimulationMode;

  Future<(List<QueuedRelayPacket>, List<SeenPacketEntry>)> loadPersistedRoutingState();
  Future<void> persistRoutingState({
    required List<QueuedRelayPacket> relayQueue,
    required List<SeenPacketEntry> seenPackets,
  });

  /// Runs a deterministic multi-node store-and-forward / stress simulation using [VirtualMeshNetwork].
  Future<String> runInteractiveLabScenario(String scenarioId, {Uint8List? recipientPk});
}
