import 'dart:async';

import 'package:flutter/services.dart';

import '../../core/config/constants.dart';
import '../../mesh_core/transport/ble_transport.dart';

class BleAdvertisingStateEvent {
  const BleAdvertisingStateEvent({
    required this.active,
    required this.isExtended,
    this.error,
  });

  final bool active;
  final bool isExtended;
  final String? error;
}

/// Typed EventChannel adapter receiving BLE scan callbacks and adapter state from Kotlin.
class BleEventStream {
  BleEventStream({EventChannel? eventChannel})
      : _channel = eventChannel ?? const EventChannel(AppConstants.eventChannelName);

  final EventChannel _channel;
  final StreamController<BleScannedPacket> _scanController =
      StreamController<BleScannedPacket>.broadcast();
  final StreamController<BleAdvertisingStateEvent> _advController =
      StreamController<BleAdvertisingStateEvent>.broadcast();
  final StreamController<bool> _btStateController =
      StreamController<bool>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();

  StreamSubscription<dynamic>? _subscription;

  Stream<BleScannedPacket> get scannedPackets => _scanController.stream;
  Stream<BleAdvertisingStateEvent> get advertisingStates => _advController.stream;
  Stream<bool> get bluetoothStates => _btStateController.stream;
  Stream<String> get errors => _errorController.stream;

  void startListening() {
    if (_subscription != null) return;
    try {
      _subscription = _channel.receiveBroadcastStream().listen(
        _handleEvent,
        onError: (Object err) {
          if (!_errorController.isClosed) {
            _errorController.add(err.toString());
          }
        },
      );
    } on MissingPluginException {
      // Expected on non-mobile targets (Linux desktop, web, pure VM tests).
    } catch (_) {
      // Also handles unit tests without ServicesBinding initialized.
    }
  }

  void _handleEvent(dynamic raw) {
    if (raw is! Map) return;
    final type = raw['type'] as String?;
    switch (type) {
      case 'packetScanned':
        final rawBytes = raw['bytes'];
        if (rawBytes is! Uint8List) return;
        final rssi = (raw['rssi'] as num?)?.toInt() ?? -70;
        final ts = (raw['timestampMs'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch;
        final isExt = raw['isExtended'] as bool? ?? false;
        if (!_scanController.isClosed) {
          _scanController.add(
            BleScannedPacket(
              bytes: rawBytes,
              rssi: rssi,
              timestampMs: ts,
              isExtended: isExt,
              sourceLabel: 'android-ble',
            ),
          );
        }
      case 'advertisingState':
        if (!_advController.isClosed) {
          _advController.add(
            BleAdvertisingStateEvent(
              active: raw['active'] as bool? ?? false,
              isExtended: raw['isExtended'] as bool? ?? false,
              error: raw['error'] as String?,
            ),
          );
        }
      case 'bluetoothState':
        final enabled = raw['enabled'] as bool? ?? false;
        if (!_btStateController.isClosed) {
          _btStateController.add(enabled);
        }
      case 'error':
        final msg = raw['message'] as String? ?? 'Unknown BLE error';
        if (!_errorController.isClosed) {
          _errorController.add(msg);
        }
    }
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
    await _scanController.close();
    await _advController.close();
    await _btStateController.close();
    await _errorController.close();
  }
}
