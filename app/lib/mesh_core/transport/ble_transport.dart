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

import '../crypto/box.dart';
import '../crypto/hint.dart';
import '../crypto/identity.dart';
import '../framing/chunker.dart';
import '../framing/packet.dart';
import '../framing/serializer.dart';
import '../routing/dedup.dart';
import '../routing/ttl.dart';

/// Discovered Phase 1 raw BLE beacon or v1 presence ping.
class DiscoveredBeacon {
  const DiscoveredBeacon({
    required this.senderTagHex,
    required this.sequence,
    required this.payloadText,
    required this.rssi,
    required this.timestampMs,
    required this.sourceLabel,
  });

  final String senderTagHex;
  final int sequence;
  final String payloadText;
  final int rssi;
  final int timestampMs;
  final String sourceLabel;
}

/// Complete application-level message delivered to the local node.
class DeliveredMeshMessage {
  const DeliveredMeshMessage({
    required this.messageId,
    required this.packetType,
    required this.encrypted,
    required this.body,
    required this.senderHintHex,
    required this.senderX25519Hex,
    required this.senderEd25519Hex,
    required this.signatureVerified,
    required this.hopCount,
    required this.chunkTotal,
    required this.receivedAtMs,
  });

  final int messageId;
  final PacketType packetType;
  final bool encrypted;
  final String body;
  final String senderHintHex;
  final String? senderX25519Hex;
  final String? senderEd25519Hex;
  final bool signatureVerified;
  final int hopCount;
  final int chunkTotal;
  final int receivedAtMs;
}

/// Pure-Dart mesh node state machine connecting crypto, framing, dedup, TTL, and BLE transport.
class MeshNodeEngine {
  MeshNodeEngine({
    required this.identity,
    required this.transport,
    SeenPacketCache? seenCache,
    RelayScheduler? relayScheduler,
    ReassemblyBuffer? reassemblyBuffer,
    this.profile = DutyCycleProfile.balanced,
  })  : seenCache = seenCache ?? SeenPacketCache(),
        relayScheduler = relayScheduler ?? RelayScheduler(),
        reassemblyBuffer = reassemblyBuffer ?? ReassemblyBuffer();

  final MeshIdentity identity;
  final BleTransport transport;
  final SeenPacketCache seenCache;
  final RelayScheduler relayScheduler;
  final ReassemblyBuffer reassemblyBuffer;
  DutyCycleProfile profile;

  final StreamController<DiscoveredBeacon> _beaconController =
      StreamController<DiscoveredBeacon>.broadcast();
  final StreamController<DeliveredMeshMessage> _messageController =
      StreamController<DeliveredMeshMessage>.broadcast();
  final StreamController<PacketHeaderView> _packetLogController =
      StreamController<PacketHeaderView>.broadcast();

  StreamSubscription<BleScannedPacket>? _scanSub;
  int _beaconSeq = 0;
  int totalPacketsReceived = 0;
  int totalPacketsRelayed = 0;
  int totalDecryptFailures = 0;

  Stream<DiscoveredBeacon> get discoveredBeacons => _beaconController.stream;
  Stream<DeliveredMeshMessage> get deliveredMessages => _messageController.stream;
  Stream<PacketHeaderView> get observedHeaders => _packetLogController.stream;

  Future<void> start() async {
    _scanSub ??= transport.scannedPackets.listen(handleIncomingFrame);
    await transport.startScanning(profile);
  }

  Future<void> stop() async {
    await transport.stopScanning();
    await transport.stopAdvertising();
  }

  /// Phase 1: Broadcasts a hardcoded 16-byte `HELLO` manufacturer payload.
  Future<Uint8List> sendRawHelloBeacon({String text = 'HELLO'}) async {
    _beaconSeq = (_beaconSeq + 1) & 0xFFFF;
    final tag = Uint8List.fromList([
      ...identity.hint,
      identity.x25519PublicKey[0],
      identity.x25519PublicKey[1],
    ]);
    final frame = RawBeaconFrame.hello(
      sequence: _beaconSeq,
      senderTag: tag,
      text: text,
    );
    final bytes = PacketSerializer.encodeRawBeacon(frame);
    await transport.startAdvertising(bytes, profile);
    return bytes;
  }

  /// Enqueues an E2EE direct message encrypted with XChaCha20-Poly1305 sealed box.
  Future<int> sendDirectMessage({
    required String plaintext,
    required Uint8List recipientX25519PublicKey,
    int ttl = ProtocolConstants.defaultTtl,
    int priority = 2,
    int? maxChunkPayload,
    int? nowMs,
  }) async {
    final sealed = await MeshCryptoBox.sealAuthenticatedMessage(
      plaintext: plaintext,
      sender: identity,
      recipientX25519PublicKey: recipientX25519PublicKey,
    );
    final caps = await transport.getCapabilities();
    final chunkSize = maxChunkPayload ?? caps.effectiveMaxChunkPayload;
    final msgId = MessageChunker.generateMessageId();
    final recipientHint = RecipientHint.derive(recipientX25519PublicKey);
    final packets = MessageChunker.chunkBytes(
      payload: sealed,
      messageId: msgId,
      recipientHint: recipientHint,
      packetType: PacketType.dm,
      encrypted: true,
      codec: PacketCodec.xchacha20Poly1305Sealed,
      ttl: ttl,
      priority: priority,
      maxChunkPayload: chunkSize,
    );

    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    for (final p in packets) {
      seenCache.markSeenOrCheckDuplicate(p.messageId, p.chunkIndex, nowMs: now);
      relayScheduler.enqueue(p, nowMs: now);
    }
    return msgId;
  }

  /// Enqueues a plaintext UTF-8 broadcast message across the mesh.
  Future<int> sendBroadcast({
    required String text,
    int ttl = ProtocolConstants.defaultTtl,
    int priority = 1,
    int? maxChunkPayload,
    int? nowMs,
  }) async {
    final caps = await transport.getCapabilities();
    final chunkSize = maxChunkPayload ?? caps.effectiveMaxChunkPayload;
    final msgId = MessageChunker.generateMessageId();
    final packets = MessageChunker.chunkText(
      text: text,
      messageId: msgId,
      recipientHint: RecipientHint.broadcast,
      packetType: PacketType.broadcast,
      encrypted: false,
      codec: PacketCodec.rawUtf8,
      ttl: ttl,
      priority: priority,
      maxChunkPayload: chunkSize,
    );

    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    for (final p in packets) {
      seenCache.markSeenOrCheckDuplicate(p.messageId, p.chunkIndex, nowMs: now);
      relayScheduler.enqueue(p, nowMs: now);
    }
    return msgId;
  }

  /// Processes one incoming BLE advertising frame according to protocol, dedup, and TTL rules.
  Future<void> handleIncomingFrame(BleScannedPacket rawFrame) async {
    totalPacketsReceived++;
    if (PacketSerializer.isRawBeacon(rawFrame.bytes)) {
      try {
        final beacon = PacketSerializer.decodeRawBeacon(rawFrame.bytes);
        if (!_beaconController.isClosed) {
          _beaconController.add(
            DiscoveredBeacon(
              senderTagHex: beacon.senderTagHex,
              sequence: beacon.sequence,
              payloadText: beacon.payloadAscii,
              rssi: rawFrame.rssi,
              timestampMs: rawFrame.timestampMs,
              sourceLabel: rawFrame.sourceLabel,
            ),
          );
        }
      } on PacketValidationException {
        // Ignore corrupted raw beacons silently.
      }
      return;
    }

    final MeshPacket packet;
    try {
      packet = PacketSerializer.decode(rawFrame.bytes);
    } on PacketValidationException {
      return;
    }

    final now = rawFrame.timestampMs;
    if (seenCache.markSeenOrCheckDuplicate(packet.messageId, packet.chunkIndex, nowMs: now)) {
      return;
    }

    if (!_packetLogController.isClosed) {
      _packetLogController.add(packet.toHeaderView());
    }

    final isBroadcast = RecipientHint.isBroadcast(packet.recipientHint);
    final matchesUs = RecipientHint.matches(packet.recipientHint, identity.hint);

    var deliveredToUs = false;
    if (isBroadcast || matchesUs) {
      final assembled = reassemblyBuffer.add(packet, nowMs: now);
      if (assembled != null) {
        if (assembled.encrypted) {
          try {
            final decrypted = await MeshCryptoBox.openAuthenticatedMessage(
              sealedBytes: assembled.payload,
              recipient: identity,
            );
            deliveredToUs = true;
            if (!_messageController.isClosed) {
              _messageController.add(
                DeliveredMeshMessage(
                  messageId: assembled.messageId,
                  packetType: assembled.packetType,
                  encrypted: true,
                  body: decrypted.plaintext,
                  senderHintHex: bytesToHex(decrypted.senderHint),
                  senderX25519Hex: bytesToHex(decrypted.senderX25519PublicKey),
                  senderEd25519Hex: bytesToHex(decrypted.senderEd25519PublicKey),
                  signatureVerified: decrypted.signatureVerified,
                  hopCount: assembled.maxHopCount,
                  chunkTotal: assembled.chunkTotal,
                  receivedAtMs: now,
                ),
              );
            }
          } on MeshCryptoException {
            // Could be a 4-byte hint collision intended for a peer — keep eligible for relay!
            totalDecryptFailures++;
          }
        } else {
          deliveredToUs = true;
          if (!_messageController.isClosed) {
            _messageController.add(
              DeliveredMeshMessage(
                messageId: assembled.messageId,
                packetType: assembled.packetType,
                encrypted: false,
                body: assembled.decodeUtf8(),
                senderHintHex: 'broadcast',
                senderX25519Hex: null,
                senderEd25519Hex: null,
                signatureVerified: false,
                hopCount: assembled.maxHopCount,
                chunkTotal: assembled.chunkTotal,
                receivedAtMs: now,
              ),
            );
          }
        }
      }
    }

    // Store-and-forward relay: broadcasts always propagate if TTL > 0; DMs propagate if not exclusively consumed.
    final shouldRelay = (isBroadcast || !deliveredToUs) && TtlPolicy.canRelay(packet);
    if (shouldRelay) {
      final relayPacket = TtlPolicy.prepareForRelay(packet);
      if (relayScheduler.enqueue(relayPacket, nowMs: now)) {
        totalPacketsRelayed++;
      }
    }
  }

  /// Dispatches up to [maxFrames] due packets from the round-robin relay queue.
  Future<int> flushRelayQueue({int maxFrames = 8, int? nowMs}) async {
    var sent = 0;
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < maxFrames; i++) {
      final item = relayScheduler.nextDue(nowMs: now);
      if (item == null) break;
      await transport.startAdvertising(item.rawBytes, profile);
      relayScheduler.markTransmitted(item.queueId, nowMs: now);
      sent++;
    }
    return sent;
  }

  Future<void> dispose() async {
    await _scanSub?.cancel();
    await _beaconController.close();
    await _messageController.close();
    await _packetLogController.close();
  }
}
