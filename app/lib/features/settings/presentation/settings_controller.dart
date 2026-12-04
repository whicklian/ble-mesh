import 'package:flutter/foundation.dart';

import '../../../core/config/env.dart';
import '../../../mesh_core/routing/scheduler.dart';
import '../domain/mesh_settings.dart';
import '../domain/settings_repository.dart';

class SettingsController extends ChangeNotifier {
  SettingsController(this._repository);
  final SettingsRepository _repository;

  MeshSettings _settings = MeshSettings(
    dutyProfile: DutyCycleProfile.balanced,
    adaptiveBatteryEnabled: true,
    foregroundServiceEnabled: false,
    backendUrl: AppEnv.current.defaultBackendUrl,
    daylightHighContrast: false,
  );
  GatewayHealthSnapshot? _gatewayHealth;
  bool _checkingHealth = false;
  String? _directorySyncStatus;

  MeshSettings get settings => _settings;
  GatewayHealthSnapshot? get gatewayHealth => _gatewayHealth;
  bool get isCheckingHealth => _checkingHealth;
  String? get directorySyncStatus => _directorySyncStatus;

  Future<void> load() async {
    _settings = await _repository.loadSettings();
    notifyListeners();
  }

  Future<void> updateDutyProfile(DutyCycleProfile profile) async {
    _settings = _settings.copyWith(dutyProfile: profile);
    await _repository.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setAdaptiveBattery(bool enabled) async {
    _settings = _settings.copyWith(adaptiveBatteryEnabled: enabled);
    await _repository.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setForegroundService(bool enabled) async {
    _settings = _settings.copyWith(foregroundServiceEnabled: enabled);
    await _repository.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setBackendUrl(String url) async {
    _settings = _settings.copyWith(backendUrl: url.trim());
    await _repository.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setDaylightHighContrast(bool enabled) async {
    _settings = _settings.copyWith(daylightHighContrast: enabled);
    await _repository.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> checkGatewayHealth() async {
    _checkingHealth = true;
    notifyListeners();
    _gatewayHealth = await _repository.checkGatewayHealth(_settings.backendUrl);
    _checkingHealth = false;
    notifyListeners();
  }

  Future<void> registerIdentityInDirectory({
    required String publicKeyHex,
    required String hintHex,
  }) async {
    _directorySyncStatus = 'Publishing 4B hint + 32B public key...';
    notifyListeners();
    final ok = await _repository.publishPublicKeyToDirectory(
      baseUrl: _settings.backendUrl,
      publicKeyHex: publicKeyHex,
      hintHex: hintHex,
    );
    _directorySyncStatus = ok
        ? 'Registered hint ${hintHex.toUpperCase()} in directory'
        : 'Directory unreachable (BLE mesh remains fully functional offline)';
    notifyListeners();
  }
}
