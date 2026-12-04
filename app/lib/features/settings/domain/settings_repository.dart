import '../domain/mesh_settings.dart';

class GatewayHealthSnapshot {
  const GatewayHealthSnapshot({
    required this.reachable,
    required this.status,
    required this.database,
    required this.p99Ms,
    this.errorMessage,
  });

  final bool reachable;
  final String status;
  final String database;
  final double p99Ms;
  final String? errorMessage;
}

abstract interface class SettingsRepository {
  Future<MeshSettings> loadSettings();
  Future<void> saveSettings(MeshSettings settings);
  Future<GatewayHealthSnapshot> checkGatewayHealth(String baseUrl);
  Future<bool> publishPublicKeyToDirectory({
    required String baseUrl,
    required String publicKeyHex,
    required String hintHex,
  });
}
