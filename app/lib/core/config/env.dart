/// Runtime environment configuration for optional backend bridging.
/// Phone-to-phone BLE mesh remains 100% functional without any server URL.
class AppEnv {
  const AppEnv({
    required this.defaultBackendUrl,
    required this.enableDirectoryByDefault,
    required this.appVersion,
  });

  final String defaultBackendUrl;
  final bool enableDirectoryByDefault;
  final String appVersion;

  static const AppEnv current = AppEnv(
    defaultBackendUrl: String.fromEnvironment(
      'BLE_MESH_API_URL',
      defaultValue: 'http://127.0.0.1:3000',
    ),
    enableDirectoryByDefault: bool.fromEnvironment(
      'BLE_MESH_DIRECTORY_ENABLED',
      defaultValue: false,
    ),
    appVersion: '1.0.0+1',
  );
}
