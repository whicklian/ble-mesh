import '../../../mesh_core/framing/packet.dart';
import '../../../mesh_core/routing/scheduler.dart';
import '../../../mesh_core/transport/ble_transport.dart';

class MeshTelemetrySnapshot {
  const MeshTelemetrySnapshot({
    required this.capabilities,
    required this.hasPermissions,
    required this.scanning,
    required this.advertising,
    required this.foregroundActive,
    required this.dutyProfile,
    required this.relayQueueDepth,
    required this.seenCacheSize,
    required this.totalReceived,
    required this.totalRelayed,
    required this.totalDuplicatesDropped,
    required this.totalOverflowEvicted,
    required this.recentHeaders,
    required this.recentBeacons,
  });

  final BleCapabilities capabilities;
  final bool hasPermissions;
  final bool scanning;
  final bool advertising;
  final bool foregroundActive;
  final DutyCycleProfile dutyProfile;
  final int relayQueueDepth;
  final int seenCacheSize;
  final int totalReceived;
  final int totalRelayed;
  final int totalDuplicatesDropped;
  final int totalOverflowEvicted;
  final List<PacketHeaderView> recentHeaders;
  final List<DiscoveredBeacon> recentBeacons;
}
