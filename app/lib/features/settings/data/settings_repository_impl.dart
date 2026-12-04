import '../../../core/config/env.dart';
import '../../../infrastructure/api/api_client.dart';
import '../../../infrastructure/api/endpoints/directory_api.dart';
import '../../../infrastructure/api/endpoints/health_api.dart';
import '../../../infrastructure/db/app_database.dart';
import '../../../mesh_core/routing/scheduler.dart';
import '../domain/mesh_settings.dart';
import '../domain/settings_repository.dart';

class SettingsRepositoryImpl implements SettingsRepository {
  SettingsRepositoryImpl({
    required AppDatabase database,
    required ApiClient apiClient,
  })  : _db = database,
        _apiClient = apiClient; // ignore: prefer_initializing_formals

  final AppDatabase _db;
  final ApiClient _apiClient;

  static const _kDutyProfile = 'duty_profile';
  static const _kAdaptiveBattery = 'adaptive_battery';
  static const _kForegroundSvc = 'foreground_service';
  static const _kBackendUrl = 'backend_url';
  static const _kDaylightTheme = 'daylight_theme';

  @override
  Future<MeshSettings> loadSettings() async {
    final profileName = await _db.getPreference(_kDutyProfile);
    final adaptive = await _db.getPreference(_kAdaptiveBattery);
    final fg = await _db.getPreference(_kForegroundSvc);
    final url = await _db.getPreference(_kBackendUrl);
    final daylight = await _db.getPreference(_kDaylightTheme);

    final profile = DutyCycleProfile.values.firstWhere(
      (p) => p.name == profileName,
      orElse: () => DutyCycleProfile.balanced,
    );

    final resolvedUrl = (url != null && url.isNotEmpty)
        ? url
        : AppEnv.current.defaultBackendUrl;
    _apiClient.baseUrl = resolvedUrl;

    return MeshSettings(
      dutyProfile: profile,
      adaptiveBatteryEnabled: adaptive != 'false',
      foregroundServiceEnabled: fg == 'true',
      backendUrl: resolvedUrl,
      daylightHighContrast: daylight == 'true',
    );
  }

  @override
  Future<void> saveSettings(MeshSettings settings) async {
    _apiClient.baseUrl = settings.backendUrl;
    await _db.setPreference(_kDutyProfile, settings.dutyProfile.name);
    await _db.setPreference(_kAdaptiveBattery, settings.adaptiveBatteryEnabled.toString());
    await _db.setPreference(_kForegroundSvc, settings.foregroundServiceEnabled.toString());
    await _db.setPreference(_kBackendUrl, settings.backendUrl);
    await _db.setPreference(_kDaylightTheme, settings.daylightHighContrast.toString());
  }

  @override
  Future<GatewayHealthSnapshot> checkGatewayHealth(String baseUrl) async {
    try {
      _apiClient.baseUrl = baseUrl.trim();
      final health = await HealthApi(_apiClient).checkHealth();
      return GatewayHealthSnapshot(
        reachable: true,
        status: health.status,
        database: health.database,
        p99Ms: health.p99Ms,
      );
    } catch (e) {
      return GatewayHealthSnapshot(
        reachable: false,
        status: 'offline',
        database: 'unreachable',
        p99Ms: 0,
        errorMessage: e.toString(),
      );
    }
  }

  @override
  Future<bool> publishPublicKeyToDirectory({
    required String baseUrl,
    required String publicKeyHex,
    required String hintHex,
  }) async {
    try {
      _apiClient.baseUrl = baseUrl.trim();
      await DirectoryApi(_apiClient).registerPublicKey(
        publicKeyHex: publicKeyHex,
        hintHex: hintHex,
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}
