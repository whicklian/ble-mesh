import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import '../framing/generated_protocol.dart';
import '../routing/scheduler.dart';

/// Hardware or simulated BLE adapter capabilities.
class BleCapabilities {
  const BleCapabilities({
    required this.bleSupported,
    required this.extendedAdvertisingSupported,
    required this.maxAdvertisingDataLength,
    required this.bluetoothEnabled,
    required this.isSimulated,
  });

  final bool bleSupported;
  final bool extendedAdvertisingSupported;
  final int maxAdvertisingDataLength;
  final bool bluetoothEnabled;
  final bool isSimulated;

  int get effectiveMaxChunkPayload {
    if (extendedAdvertisingSupported &&
        maxAdvertisingDataLength >= ProtocolConstants.maxPacketBytes) {
      return ProtocolConstants.defaultChunkSizeBytes;
    }
    if (maxAdvertisingDataLength >= ProtocolConstants.overheadBytes + 64) {
      return maxAdvertisingDataLength - ProtocolConstants.overheadBytes;
    }
    return ProtocolConstants.legacyMaxChunkPayloadBytes;
  }
}

/// Incoming BLE manufacturer advertising frame from scanner or simulator.
class BleScannedPacket {
  const BleScannedPacket({
    required this.bytes,
    required this.rssi,
    required this.timestampMs,
    required this.isExtended,
    this.sourceLabel = 'ble-air',
  });

  final Uint8List bytes;
  final int rssi;
  final int timestampMs;
  final bool isExtended;
  final String sourceLabel;
}

/// Pure-Dart abstract BLE transport implemented by native Android/iOS or simulator.
abstract interface class BleTransport {
  Stream<BleScannedPacket> get scannedPackets;
  Future<BleCapabilities> getCapabilities();
  Future<void> startAdvertising(Uint8List manufacturerPayload, DutyCycleProfile profile);
  Future<void> stopAdvertising();
  Future<void> startScanning(DutyCycleProfile profile);
  Future<void> stopScanning();
  Future<void> dispose();
}

/// Pure-Dart multi-node BLE RF topology simulator for testing and interactive lab mode.
class VirtualMeshNetwork {
  VirtualMeshNetwork({
    this.packetLossRate = 0.0,
    int? seed,
  }) : _rng = Random(seed ?? 42);

  final double packetLossRate;
  final Random _rng;
  final Map<String, _VirtualNodeState> _nodes = {};
  final Map<String, Set<String>> _adjacency = {};

  int totalAirFrames = 0;

  VirtualMeshTransport createNode(String nodeId) {
    final transport = VirtualMeshTransport._(this, nodeId);
    _nodes[nodeId] = _VirtualNodeState(transport: transport);
    _adjacency.putIfAbsent(nodeId, () => <String>{});
    return transport;
  }

  /// Connects [a] and [b] symmetrically in RF range.
  void connectBidirectional(String a, String b, {int rssi = -58}) {
    _adjacency.putIfAbsent(a, () => <String>{}).add(b);
    _adjacency.putIfAbsent(b, () => <String>{}).add(a);
    _nodes[a]?.rssiByPeer[b] = rssi;
    _nodes[b]?.rssiByPeer[a] = rssi;
  }

  /// Connects all nodes in a full mesh.
  void connectAll({int rssi = -54}) {
    final ids = _nodes.keys.toList(growable: false);
    for (var i = 0; i < ids.length; i++) {
      for (var j = i + 1; j < ids.length; j++) {
        connectBidirectional(ids[i], ids[j], rssi: rssi);
      }
    }
  }

  void disconnectBidirectional(String a, String b) {
    _adjacency[a]?.remove(b);
    _adjacency[b]?.remove(a);
  }

  void setNodeOnline(String nodeId, bool online) {
    final state = _nodes[nodeId];
    if (state != null) {
      state.online = online;
    }
  }

  bool isNodeOnline(String nodeId) => _nodes[nodeId]?.online ?? false;

  void _broadcastFrom(String senderId, Uint8List payload) {
    final sender = _nodes[senderId];
    if (sender == null || !sender.online) return;
    totalAirFrames++;
    final peers = _adjacency[senderId] ?? const <String>{};
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final peerId in peers) {
      final peer = _nodes[peerId];
      if (peer == null || !peer.online || !peer.scanning) continue;
      if (packetLossRate > 0 && _rng.nextDouble() < packetLossRate) continue;
      final rssi = sender.rssiByPeer[peerId] ?? -64;
      peer.transport._deliver(
        BleScannedPacket(
          bytes: Uint8List.fromList(payload),
          rssi: rssi,
          timestampMs: now,
          isExtended: payload.length > ProtocolConstants.legacyMaxManufacturerPayloadBytes,
          sourceLabel: senderId,
        ),
      );
    }
  }

  Future<void> dispose() async {
    for (final node in _nodes.values) {
      await node.transport.dispose();
    }
    _nodes.clear();
    _adjacency.clear();
  }
}

class _VirtualNodeState {
  _VirtualNodeState({required this.transport});
  final VirtualMeshTransport transport;
  final Map<String, int> rssiByPeer = {};
  bool online = true;
  bool scanning = false;
}

/// Virtual [BleTransport] node attached to a [VirtualMeshNetwork].
class VirtualMeshTransport implements BleTransport {
  VirtualMeshTransport._(this._network, this.nodeId);

  final VirtualMeshNetwork _network;
  final String nodeId;
  final StreamController<BleScannedPacket> _controller =
      StreamController<BleScannedPacket>.broadcast();

  bool _disposed = false;
  Uint8List? _currentAd;

  @override
  Stream<BleScannedPacket> get scannedPackets => _controller.stream;

  @override
  Future<BleCapabilities> getCapabilities() async => const BleCapabilities(
        bleSupported: true,
        extendedAdvertisingSupported: true,
        maxAdvertisingDataLength: ProtocolConstants.maxPacketBytes,
        bluetoothEnabled: true,
        isSimulated: true,
      );

  @override
  Future<void> startAdvertising(
    Uint8List manufacturerPayload,
    DutyCycleProfile profile,
  ) async {
    if (_disposed) return;
    _currentAd = Uint8List.fromList(manufacturerPayload);
    _network._broadcastFrom(nodeId, _currentAd!);
  }

  @override
  Future<void> stopAdvertising() async {
    _currentAd = null;
  }

  @override
  Future<void> startScanning(DutyCycleProfile profile) async {
    final state = _network._nodes[nodeId];
    if (state != null) {
      state.scanning = true;
    }
  }

  @override
  Future<void> stopScanning() async {
    final state = _network._nodes[nodeId];
    if (state != null) {
      state.scanning = false;
    }
  }

  void _deliver(BleScannedPacket packet) {
    if (!_disposed && !_controller.isClosed) {
      _controller.add(packet);
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _controller.close();
  }
}
