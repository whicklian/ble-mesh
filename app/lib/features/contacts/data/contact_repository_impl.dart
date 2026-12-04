import '../../../core/errors/failures.dart';
import '../../../core/utils/result.dart';
import '../../../infrastructure/api/endpoints/directory_api.dart';
import '../../../infrastructure/db/app_database.dart';
import '../../../mesh_core/crypto/hint.dart';
import '../../../mesh_core/crypto/identity.dart';
import '../../../mesh_core/framing/packet.dart';
import '../domain/contact_entity.dart';
import '../domain/contact_repository.dart';

class ContactRepositoryImpl implements ContactRepository {
  ContactRepositoryImpl({
    required AppDatabase database,
    required DirectoryApi directoryApi,
  })  : _db = database,
        _directoryApi = directoryApi; // ignore: prefer_initializing_formals

  final AppDatabase _db;
  final DirectoryApi _directoryApi;

  @override
  Future<List<ContactEntity>> listContacts() async {
    final rows = await _db.listContacts();
    return rows
        .map(
          (r) => ContactEntity(
            hintHex: r['hint_hex'] as String,
            alias: r['alias'] as String,
            x25519PublicKeyHex: r['x25519_pk_hex'] as String,
            ed25519PublicKeyHex: r['ed25519_pk_hex'] as String?,
            verified: (r['verified'] as num).toInt() == 1,
            lastSeenMs: (r['last_seen_ms'] as num?)?.toInt(),
            createdAtMs: (r['created_at_ms'] as num).toInt(),
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<Result<ContactEntity>> addFromQrUri(String qrUri) async {
    try {
      final bundle = await MeshIdentity.parseContactUri(qrUri);
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.upsertContact(
        hintHex: bundle.hintHex,
        alias: bundle.alias,
        x25519PkHex: bundle.x25519Hex,
        ed25519PkHex: bundle.ed25519Hex,
        verified: bundle.verified,
        createdAtMs: now,
      );
      return Success(
        ContactEntity(
          hintHex: bundle.hintHex,
          alias: bundle.alias,
          x25519PublicKeyHex: bundle.x25519Hex,
          ed25519PublicKeyHex: bundle.ed25519Hex,
          verified: bundle.verified,
          createdAtMs: now,
        ),
      );
    } on FormatException catch (e) {
      return Err(ValidationFailure(e.message, e));
    } catch (e) {
      return Err(StorageFailure('Failed to save QR contact', e));
    }
  }

  @override
  Future<Result<ContactEntity>> addFromDirectoryHint({
    required String hintHex,
    required String alias,
  }) async {
    try {
      final normalized = hintHex.trim().toLowerCase();
      if (!RegExp(r'^[0-9a-f]{8}$').hasMatch(normalized)) {
        return const Err(ValidationFailure('Hint must be 8 hexadecimal characters (4 bytes)'));
      }
      final res = await _directoryApi.resolveHint(normalized);
      final pkBytes = hexToBytes(res.publicKeyHex);
      final verifiedHint = RecipientHint.deriveHex(pkBytes);
      if (verifiedHint != normalized) {
        return const Err(ValidationFailure('Directory key hash does not match requested hint'));
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.upsertContact(
        hintHex: verifiedHint,
        alias: alias.trim().isEmpty ? 'PEER-${verifiedHint.toUpperCase()}' : alias.trim(),
        x25519PkHex: res.publicKeyHex,
        verified: false,
        createdAtMs: now,
      );
      return Success(
        ContactEntity(
          hintHex: verifiedHint,
          alias: alias.trim().isEmpty ? 'PEER-${verifiedHint.toUpperCase()}' : alias.trim(),
          x25519PublicKeyHex: res.publicKeyHex,
          verified: false,
          createdAtMs: now,
        ),
      );
    } catch (e) {
      return Err(NetworkFailure('Directory hint lookup failed: $e', e));
    }
  }

  @override
  Future<Result<ContactEntity>> addManualKey({
    required String alias,
    required String x25519PublicKeyHex,
    String? ed25519PublicKeyHex,
  }) async {
    try {
      final pkBytes = hexToBytes(x25519PublicKeyHex);
      final hintHex = RecipientHint.deriveHex(pkBytes);
      final resolvedAlias = alias.trim().isEmpty ? 'PEER-${hintHex.toUpperCase()}' : alias.trim();
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.upsertContact(
        hintHex: hintHex,
        alias: resolvedAlias,
        x25519PkHex: bytesToHex(pkBytes),
        ed25519PkHex: ed25519PublicKeyHex?.trim().isNotEmpty == true
            ? ed25519PublicKeyHex!.trim().toLowerCase()
            : null,
        verified: false,
        createdAtMs: now,
      );
      return Success(
        ContactEntity(
          hintHex: hintHex,
          alias: resolvedAlias,
          x25519PublicKeyHex: bytesToHex(pkBytes),
          ed25519PublicKeyHex: ed25519PublicKeyHex,
          verified: false,
          createdAtMs: now,
        ),
      );
    } on PacketValidationException catch (e) {
      return Err(ValidationFailure(e.message, e));
    } catch (e) {
      return Err(StorageFailure('Failed to save contact', e));
    }
  }

  @override
  Future<void> removeContact(String hintHex) => _db.deleteContact(hintHex);
}
