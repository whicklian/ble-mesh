/// Application-wide constants shared across UI and infrastructure.
abstract final class AppConstants {
  static const String appName = 'AetherMesh';
  static const String methodChannelName = 'com.blemash/ble_mesh/methods';
  static const String eventChannelName = 'com.blemash/ble_mesh/events';
  static const String sqliteDatabaseName = 'aethermesh.db';
  static const int sqliteSchemaVersion = 2;
  static const Duration apiTimeout = Duration(seconds: 4);
  static const Duration relayTickInterval = Duration(milliseconds: 220);
}
