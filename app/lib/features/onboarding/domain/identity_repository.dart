import '../../../core/utils/result.dart';
import '../../../mesh_core/crypto/identity.dart';

/// Domain repository contract for local cryptographic identity lifecycle.
abstract interface class IdentityRepository {
  Future<MeshIdentity?> loadIdentity();
  Future<Result<MeshIdentity>> createIdentity({
    required String callsign,
    String? masterSeedHex,
    bool publishToDirectory = false,
  });
  Future<void> clearIdentity();
}
