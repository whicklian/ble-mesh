import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../../../core/config/constants.dart';
import '../../../core/utils/logger.dart';
import '../../../mesh_core/crypto/identity.dart';
import '../../../mesh_core/framing/packet.dart';
import '../../../mesh_core/routing/scheduler.dart';
import '../../../mesh_core/transport/ble_transport.dart';
import '../domain/mesh_repository.dart';
import '../domain/mesh_telemetry.dart';

class MeshController extends ChangeNotifier {
  MeshController({
    required MeshRepository repository,
    required AppLogger logger,
  })  : _repository = repository, // ignore: prefer_initializing_formals
        _logger = logger; // ignore: prefer_initializing_formals

  final MeshRepository _repository;
  final AppLogger _logger;

  MeshNodeEngine? _engine;
  Timer? _relayTimer;
  StreamSubscription<DiscoveredBeacon>? _beaconSub;
  StreamSubscription<PacketHeaderView>? _headerSub;
  StreamSubscription<DeliveredMeshMessage>? _msgSub;
  StreamSubscription<bool>? _btSub;

  final StreamController<DeliveredMeshMessage> _deliveredController =
      StreamController<DeliveredMeshMessage>.broadcast();

  final ListQueue<PacketHeaderView> _recentHeaders = ListQueue<PacketHeaderView>();
  final Map<String, DiscoveredBeacon> _beaconsByTag = <String, DiscoveredBeacon>{};

  BleCapabilities _capabilities = const BleCapabilities(
    bleSupported: false,
    extendedAdvertisingSupported: false,
    maxAdvertisingDataLength: 27,
    bluetoothEnabled: false,
    isSimulated: true,
  );
  bool _hasPermissions = false;
  bool _scanning = false;
  bool _advertising = false;
  bool _foregroundActive = false;
  int _pulseTick = 0;
  String? _lastLabOutput;
  DutyCycleProfile _profile = DutyCycleProfile.balanced;

  Stream<DeliveredMeshMessage> get deliveredMessages => _deliveredController.stream;
  MeshNodeEngine? get engine => _engine;
  String? get lastLabOutput => _lastLabOutput;
  int get pulseTick => _pulseTick;
  bool get isSimulated => _repository.isSimulationMode;
  List<QueuedRelayPacket> get queuedRelayPackets =>
      _engine?.relayScheduler.snapshot() ?? const [];

  MeshTelemetrySnapshot get telemetry => MeshTelemetrySnapshot(
        capabilities: _capabilities,
        hasPermissions: _hasPermissions,
        scanning: _scanning,
        advertising: _advertising,
        foregroundActive: _foregroundActive,
        dutyProfile: _profile,
        relayQueueDepth: _engine?.relayScheduler.length ?? 0,
        seenCacheSize: _engine?.seenCache.size ?? 0,
        totalReceived: _engine?.totalPacketsReceived ?? 0,
        totalRelayed: _engine?.totalPacketsRelayed ?? 0,
        totalDuplicatesDropped: _engine?.seenCache.totalDuplicatesDropped ?? 0,
        totalOverflowEvicted: _engine?.relayScheduler.totalEvictedOverflow ?? 0,
        recentHeaders: _recentHeaders.toList(growable: false),
        recentBeacons: _beaconsByTag.values.toList(growable: false),
      );

  bool _attaching = false;
  bool _ticking = false;
  bool _disposed = false;
  Future<void>? _activeTick;
  String? _attachedHintHex;

  Future<void> attachIdentity(MeshIdentity identity) async {
    if (_attachedHintHex == identity.hintHex && (_engine != null || _attaching)) {
      return;
    }
    _attaching = true;
    _attachedHintHex = identity.hintHex;
    try {
      await detach();

      final engine = MeshNodeEngine(
        identity: identity,
        transport: _repository.transport,
        profile: _profile,
      );
      _engine = engine;

    // Restore persisted store-and-forward queue & seen-packet cache across restarts.
    final (persistedQueue, persistedSeen) = await _repository.loadPersistedRoutingState();
    engine.relayScheduler.restore(persistedQueue);
    engine.seenCache.restore(persistedSeen);

    _capabilities = await _repository.getCapabilities();
    _hasPermissions = await _repository.checkPermissions();

    _beaconSub = engine.discoveredBeacons.listen((beacon) {
      _beaconsByTag[beacon.senderTagHex] = beacon;
      _pulseTick++;
      _logger.info(
        'BLE',
        'Beacon ${beacon.senderTagHex} "${beacon.payloadText}" seq=${beacon.sequence} rssi=${beacon.rssi}',
      );
      notifyListeners();
    });

    _headerSub = engine.observedHeaders.listen((header) {
      if (_recentHeaders.length >= 24) {
        _recentHeaders.removeLast();
      }
      _recentHeaders.addFirst(header);
      _pulseTick++;
      notifyListeners();
    });

      _msgSub = engine.deliveredMessages.listen((msg) {
        if (!_deliveredController.isClosed) {
          _deliveredController.add(msg);
        }
        _logger.info(
          'MESH',
          'Assembled ${msg.packetType.name} msgId=0x${msg.messageId.toRadixString(16)} hops=${msg.hopCount} encrypted=${msg.encrypted}',
        );
        notifyListeners();
      });

      _btSub = _repository.bluetoothStateChanges.listen((enabled) async {
        _capabilities = await _repository.getCapabilities();
        _logger.info('BLE', 'Bluetooth state changed: ${enabled ? "ON" : "OFF"}');
        if (enabled && !_scanning) {
          await startRadio();
        } else if (!enabled && _scanning) {
          _scanning = false;
          _advertising = false;
        }
        notifyListeners();
      });

      await startRadio();
      notifyListeners();
    } finally {
      _attaching = false;
    }
  }

  Future<void> startRadio() async {
    final engine = _engine;
    if (engine == null) return;
    _capabilities = await _repository.getCapabilities();
    _hasPermissions = await _repository.checkPermissions();
    try {
      await engine.start();
      _scanning = true;
    } catch (e) {
      _scanning = false;
      _logger.warn('BLE', 'Radio scan start deferred: $e');
    }

    _relayTimer ??= Timer.periodic(AppConstants.relayTickInterval, (_) => _tickRelay());
    notifyListeners();
  }

  Future<void> stopRadio() async {
    _relayTimer?.cancel();
    _relayTimer = null;
    await _engine?.stop();
    _scanning = false;
    _advertising = false;
    notifyListeners();
  }

  Future<void> toggleRadio() async {
    if (_scanning) {
      await stopRadio();
    } else {
      await startRadio();
    }
  }

  Future<void> setDutyProfile(DutyCycleProfile profile) async {
    _profile = profile;
    _engine?.profile = profile;
    if (_scanning) {
      await _engine?.start();
    }
    notifyListeners();
  }

  Future<void> requestPermissionsAndStart() async {
    _hasPermissions = await _repository.requestPermissions();
    _capabilities = await _repository.getCapabilities();
    if (_hasPermissions) {
      await startRadio();
    }
    notifyListeners();
  }

  Future<void> requestEnableBluetooth() async {
    if (!_hasPermissions) {
      await requestPermissionsAndStart();
    }
    final ok = await _repository.requestEnableBluetooth();
    _capabilities = await _repository.getCapabilities();
    if (ok) {
      await startRadio();
    }
    notifyListeners();
  }

  Future<void> setForegroundService(bool enabled) async {
    if (enabled && !_hasPermissions) {
      _hasPermissions = await _repository.requestPermissions();
    }
    try {
      await _repository.setForegroundServiceEnabled(
        enabled,
        statusBody:
            'Mode: ${_profile.label} · Relay queue: ${_engine?.relayScheduler.length ?? 0}',
      );
      _foregroundActive = enabled;
    } catch (e) {
      _foregroundActive = false;
      _logger.warn('FGS', 'Foreground service error: $e');
    }
    notifyListeners();
  }

  Future<void> setSimulationMode(bool enabled) async {
    await _repository.setSimulationMode(enabled);
    _capabilities = await _repository.getCapabilities();
    if (_scanning) {
      await _engine?.start();
    }
    notifyListeners();
  }

  Future<void> sendPhase1HelloBeacon() async {
    final engine = _engine;
    if (engine == null) return;
    _advertising = true;
    notifyListeners();
    try {
      final bytes = await engine.sendRawHelloBeacon(text: 'HELLO');
      _pulseTick++;
      _logger.info('BLE', 'Tx 16B Raw Beacon [0xA1] "${String.fromCharCodes(bytes.sublist(10, 15))}"');
    } catch (e) {
      _logger.warn('BLE', 'Raw beacon tx failed: $e');
    } finally {
      _advertising = false;
      notifyListeners();
    }
  }

  Future<int> sendEncryptedDirectMessage({
    required String plaintext,
    required Uint8List recipientX25519PublicKey,
  }) async {
    final engine = _engine;
    if (engine == null) {
      throw StateError('Mesh identity not initialized');
    }
    final msgId = await engine.sendDirectMessage(
      plaintext: plaintext,
      recipientX25519PublicKey: recipientX25519PublicKey,
    );
    await _tickRelay();
    notifyListeners();
    return msgId;
  }

  Future<int> sendMeshBroadcast({required String text}) async {
    final engine = _engine;
    if (engine == null) {
      throw StateError('Mesh identity not initialized');
    }
    final msgId = await engine.sendBroadcast(text: text);
    await _tickRelay();
    notifyListeners();
    return msgId;
  }

  Future<void> runLabScenario(String scenarioId) async {
    _lastLabOutput = 'Running $scenarioId...';
    notifyListeners();
    _lastLabOutput = await _repository.runInteractiveLabScenario(scenarioId);
    _pulseTick++;
    _logger.info('LAB', _lastLabOutput!);
    notifyListeners();
  }

  Future<void> _tickRelay() async {
    final engine = _engine;
    if (_disposed || _ticking || engine == null || engine.relayScheduler.isEmpty) return;
    _ticking = true;
    _advertising = true;
    final op = () async {
      try {
        final dispatched = await engine.flushRelayQueue(maxFrames: 4);
        if (dispatched > 0 && !_disposed) {
          _pulseTick++;
          await _persistState();
          if (!_disposed) {
            notifyListeners();
          }
        }
      } catch (e) {
        _logger.warn('RELAY', 'Relay flush warning: $e');
      } finally {
        _advertising = false;
        _ticking = false;
      }
    }();
    _activeTick = op;
    await op;
    if (identical(_activeTick, op)) {
      _activeTick = null;
    }
  }

  Future<void> _persistState() async {
    final engine = _engine;
    if (_disposed || engine == null) return;
    await _repository.persistRoutingState(
      relayQueue: engine.relayScheduler.snapshot(),
      seenPackets: engine.seenCache.snapshot(),
    );
  }

  Future<void> detach() async {
    _relayTimer?.cancel();
    _relayTimer = null;
    await _activeTick;
    await _beaconSub?.cancel();
    await _headerSub?.cancel();
    await _msgSub?.cancel();
    await _btSub?.cancel();
    _beaconSub = null;
    _headerSub = null;
    _msgSub = null;
    _btSub = null;
    await _engine?.dispose();
    _engine = null;
    if (!_attaching) {
      _attachedHintHex = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    detach();
    _deliveredController.close();
    super.dispose();
  }
}
