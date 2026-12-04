import '../../../core/errors/failures.dart';
import '../../../core/utils/result.dart';
import '../../../infrastructure/api/endpoints/directory_api.dart';
import '../../../infrastructure/db/app_database.dart';
import '../../../mesh_core/crypto/identity.dart';
import '../../../mesh_core/framing/packet.dart';
import '../domain/identity_repository.dart';

class IdentityRepositoryImpl implements IdentityRepository {
  IdentityRepositoryImpl({
    required AppDatabase database,
    DirectoryApi? directoryApi,
  })  : _db = database,
        _directoryApi = directoryApi; // ignore: prefer_initializing_formals

  final AppDatabase _db;
  final DirectoryApi? _directoryApi;

  @override
  Future<MeshIdentity?> loadIdentity() async {
    final row = await _db.loadLocalIdentity();
    if (row == null) return null;
    final seedHex = row['master_seed_hex'] as String;
    final callsign = row['callsign'] as String;
    return MeshIdentity.fromMasterSeed(hexToBytes(seedHex), callsign: callsign);
  }

  @override
  Future<Result<MeshIdentity>> createIdentity({
    required String callsign,
    String? masterSeedHex,
    bool publishToDirectory = false,
  }) async {
    try {
      final MeshIdentity identity;
      if (masterSeedHex != null && masterSeedHex.trim().isNotEmpty) {
        final bytes = hexToBytes(masterSeedHex.trim());
        if (bytes.length != 32) {
          return const Err(ValidationFailure('Master seed must be exactly 64 hex characters (32 bytes)'));
        }
        identity = await MeshIdentity.fromMasterSeed(bytes, callsign: callsign);
      } else {
        identity = await MeshIdentity.generate(callsign: callsign);
      }

      await _db.saveLocalIdentity(
        callsign: identity.callsign,
        masterSeedHex: identity.masterSeedHex,
        x25519PkHex: identity.x25519PublicKeyHex,
        ed25519PkHex: identity.ed25519PublicKeyHex,
        hintHex: identity.hintHex,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      );

      if (publishToDirectory && _directoryApi != null) {
        try {
          await _directoryApi.registerPublicKey(
            publicKeyHex: identity.x25519PublicKeyHex,
            hintHex: identity.hintHex,
          );
        } catch (_) {
          // Directory publish is strictly optional; offline identity remains valid.
        }
      }
      return Success(identity);
    } on PacketValidationException catch (e) {
      return Err(ValidationFailure(e.message, e));
    } catch (e) {
      return Err(CryptoFailure('Failed to create cryptographic identity', e));
    }
  }

  @override
  Future<void> clearIdentity() => _db.clearLocalIdentity();
}
