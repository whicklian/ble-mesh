import '../../../mesh_core/routing/scheduler.dart';

class MeshSettings {
  const MeshSettings({
    required this.dutyProfile,
    required this.adaptiveBatteryEnabled,
    required this.foregroundServiceEnabled,
    required this.backendUrl,
    required this.daylightHighContrast,
  });

  final DutyCycleProfile dutyProfile;
  final bool adaptiveBatteryEnabled;
  final bool foregroundServiceEnabled;
  final String backendUrl;
  final bool daylightHighContrast;

  MeshSettings copyWith({
    DutyCycleProfile? dutyProfile,
    bool? adaptiveBatteryEnabled,
    bool? foregroundServiceEnabled,
    String? backendUrl,
    bool? daylightHighContrast,
  }) {
    return MeshSettings(
      dutyProfile: dutyProfile ?? this.dutyProfile,
      adaptiveBatteryEnabled: adaptiveBatteryEnabled ?? this.adaptiveBatteryEnabled,
      foregroundServiceEnabled: foregroundServiceEnabled ?? this.foregroundServiceEnabled,
      backendUrl: backendUrl ?? this.backendUrl,
      daylightHighContrast: daylightHighContrast ?? this.daylightHighContrast,
    );
  }
}
