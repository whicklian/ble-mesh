import '../../../core/utils/result.dart';
import 'contact_entity.dart';

abstract interface class ContactRepository {
  Future<List<ContactEntity>> listContacts();
  Future<Result<ContactEntity>> addFromQrUri(String qrUri);
  Future<Result<ContactEntity>> addFromDirectoryHint({
    required String hintHex,
    required String alias,
  });
  Future<Result<ContactEntity>> addManualKey({
    required String alias,
    required String x25519PublicKeyHex,
    String? ed25519PublicKeyHex,
  });
  Future<void> removeContact(String hintHex);
}
