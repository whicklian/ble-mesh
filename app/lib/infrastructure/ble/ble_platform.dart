import 'dart:async';

import 'package:flutter/services.dart';

import '../../core/config/constants.dart';
import '../../core/errors/exceptions.dart';
import '../../mesh_core/routing/scheduler.dart';
import '../../mesh_core/transport/ble_transport.dart';
import 'ble_event_stream.dart';

/// Platform BLE adapter bridging [MethodChannel] and [BleEventStream] on Android,
/// with automatic pure-Dart [VirtualMeshTransport] fallback on unsupported hosts or sandbox mode.
class BlePlatform implements BleTransport {
  BlePlatform({
    MethodChannel? methodChannel,
    BleEventStream? eventStream,
    VirtualMeshTransport? fallbackTransport,
    bool forceSimulation = false,
  })  : _methodChannel =
            methodChannel ?? const MethodChannel(AppConstants.methodChannelName),
        _eventStream = eventStream ?? BleEventStream(),
        _fallbackNetwork = VirtualMeshNetwork(),
        _forceSimulation = forceSimulation { // ignore: prefer_initializing_formals
    _fallbackTransport = fallbackTransport ?? _fallbackNetwork.createNode('LOCAL');
    if (!forceSimulation) {
      _eventStream.startListening();
    }
    _nativeSub = _eventStream.scannedPackets.listen((packet) {
      if (!_useSimulation && !_packetController.isClosed) {
        _packetController.add(packet);
      }
    });
    _simSub = _fallbackTransport.scannedPackets.listen((packet) {
      if (_useSimulation && !_packetController.isClosed) {
        _packetController.add(packet);
      }
    });
  }

  final MethodChannel _methodChannel;
  final BleEventStream _eventStream;
  final VirtualMeshNetwork _fallbackNetwork;
  late final VirtualMeshTransport _fallbackTransport;
  bool _forceSimulation;
  bool _nativeAvailable = false;
  bool _initialized = false;

  final StreamController<BleScannedPacket> _packetController =
      StreamController<BleScannedPacket>.broadcast();
  StreamSubscription<BleScannedPacket>? _nativeSub;
  StreamSubscription<BleScannedPacket>? _simSub;

  VirtualMeshNetwork get sandboxNetwork => _fallbackNetwork;
  VirtualMeshTransport get sandboxLocalTransport => _fallbackTransport;
  BleEventStream get events => _eventStream;
  bool get isSimulated => !_nativeAvailable || _forceSimulation;
  bool get _useSimulation => !_nativeAvailable || _forceSimulation;

  void setForceSimulation(bool value) {
    _forceSimulation = value;
  }

  @override
  Stream<BleScannedPacket> get scannedPackets => _packetController.stream;

  @override
  Future<BleCapabilities> getCapabilities() async {
    if (_forceSimulation) {
      return const BleCapabilities(
        bleSupported: true,
        extendedAdvertisingSupported: true,
        maxAdvertisingDataLength: 251,
        bluetoothEnabled: true,
        isSimulated: true,
      );
    }
    try {
      final raw = await _methodChannel.invokeMapMethod<String, dynamic>('getCapabilities');
      if (raw != null) {
        _nativeAvailable = raw['bleSupported'] as bool? ?? false;
        _initialized = true;
        if (_nativeAvailable) {
          return BleCapabilities(
            bleSupported: true,
            extendedAdvertisingSupported:
                raw['extendedAdvertisingSupported'] as bool? ?? false,
            maxAdvertisingDataLength:
                (raw['maxAdvertisingDataLength'] as num?)?.toInt() ?? 27,
            bluetoothEnabled: raw['bluetoothEnabled'] as bool? ?? false,
            isSimulated: false,
          );
        }
      }
    } on MissingPluginException {
      _nativeAvailable = false;
      _initialized = true;
    } on PlatformException {
      _nativeAvailable = false;
      _initialized = true;
    }
    return _fallbackTransport.getCapabilities();
  }

  Future<bool> checkPermissions() async {
    if (_forceSimulation) return true;
    try {
      final res = await _methodChannel.invokeMethod<bool>('checkPermissions');
      return res ?? false;
    } on MissingPluginException {
      return true;
    }
  }

  Future<bool> requestPermissions() async {
    if (_forceSimulation) return true;
    try {
      final res = await _methodChannel.invokeMethod<bool>('requestPermissions');
      return res ?? false;
    } on MissingPluginException {
      return true;
    }
  }

  Future<bool> requestEnableBluetooth() async {
    if (_forceSimulation) return true;
    try {
      final res = await _methodChannel.invokeMethod<bool>('requestEnableBluetooth');
      return res ?? false;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return false;
    }
  }

  Future<void> startForegroundService({
    required String title,
    required String body,
  }) async {
    if (_useSimulation) return;
    try {
      await _methodChannel.invokeMethod<bool>('startForegroundService', {
        'title': title,
        'body': body,
      });
    } on MissingPluginException {
      // No-op on desktop/web
    } on PlatformException catch (e) {
      throw BlePlatformException(e.code, e.message ?? 'Foreground service start failed');
    }
  }

  Future<void> updateForegroundNotification({
    required String title,
    required String body,
  }) async {
    if (_useSimulation) return;
    try {
      await _methodChannel.invokeMethod<bool>('updateForegroundNotification', {
        'title': title,
        'body': body,
      });
    } on MissingPluginException {
      // No-op on desktop/web
    }
  }

  Future<void> stopForegroundService() async {
    if (_useSimulation) return;
    try {
      await _methodChannel.invokeMethod<bool>('stopForegroundService');
    } on MissingPluginException {
      // No-op on desktop/web
    }
  }

  @override
  Future<void> startAdvertising(
    Uint8List manufacturerPayload,
    DutyCycleProfile profile,
  ) async {
    if (!_initialized) {
      await getCapabilities();
    }
    if (_useSimulation) {
      await _fallbackTransport.startAdvertising(manufacturerPayload, profile);
      return;
    }
    try {
      await _methodChannel.invokeMethod('startAdvertising', {
        'payload': manufacturerPayload,
        'dutyMode': profile.index,
      });
    } on PlatformException catch (e) {
      throw BlePlatformException(e.code, e.message ?? 'Advertising failed');
    }
  }

  @override
  Future<void> stopAdvertising() async {
    if (_useSimulation) {
      await _fallbackTransport.stopAdvertising();
      return;
    }
    try {
      await _methodChannel.invokeMethod('stopAdvertising');
    } on MissingPluginException {
      // Ignore
    }
  }

  @override
  Future<void> startScanning(DutyCycleProfile profile) async {
    if (!_initialized) {
      await getCapabilities();
    }
    if (_useSimulation) {
      await _fallbackTransport.startScanning(profile);
      return;
    }
    try {
      await _methodChannel.invokeMethod('startScanning', {
        'dutyMode': profile.index,
      });
    } on PlatformException catch (e) {
      throw BlePlatformException(e.code, e.message ?? 'Scanning failed');
    }
  }

  @override
  Future<void> stopScanning() async {
    if (_useSimulation) {
      await _fallbackTransport.stopScanning();
      return;
    }
    try {
      await _methodChannel.invokeMethod('stopScanning');
    } on MissingPluginException {
      // Ignore
    }
  }

  @override
  Future<void> dispose() async {
    await _nativeSub?.cancel();
    await _simSub?.cancel();
    await _eventStream.dispose();
    await _fallbackNetwork.dispose();
    await _packetController.close();
  }
}
