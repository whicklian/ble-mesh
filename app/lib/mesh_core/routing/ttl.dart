import '../framing/generated_protocol.dart';
import '../framing/packet.dart';

/// Hop-limit and relay eligibility rules for store-and-forward forwarding.
abstract final class TtlPolicy {
  /// Returns `true` when [packet] still has remaining TTL and has not hit `maxTtl` hops.
  static bool canRelay(MeshPacket packet) {
    if (packet.ttl <= 0) return false;
    if (packet.hopCount >= ProtocolConstants.maxTtl) return false;
    if (packet.packetType == PacketType.ack && packet.ttl <= 0) return false;
    return true;
  }

  /// Produces a copy of [packet] prepared for the next relay hop (`ttl - 1`, `hopCount + 1`).
  ///
  /// Throws [PacketValidationException] if [packet] cannot be relayed.
  static MeshPacket prepareForRelay(MeshPacket packet) {
    if (!canRelay(packet)) {
      throw PacketValidationException(
        PacketErrorCode.invalidBounds,
        'Packet ${packet.dedupKey} ineligible for relay (ttl=${packet.ttl}, hopCount=${packet.hopCount})',
      );
    }
    return packet.copyWith(
      ttl: packet.ttl - 1,
      hopCount: packet.hopCount + 1,
    );
  }
}
