import 'package:flutter/foundation.dart';

import '../../../core/utils/result.dart';
import '../domain/contact_entity.dart';
import '../domain/contact_repository.dart';

class ContactsController extends ChangeNotifier {
  ContactsController(this._repository);
  final ContactRepository _repository;

  List<ContactEntity> _contacts = const [];
  bool _busy = false;
  String? _statusMessage;
  String? _errorMessage;

  List<ContactEntity> get contacts => _contacts;
  bool get isBusy => _busy;
  String? get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;

  Future<void> loadContacts() async {
    _contacts = await _repository.listContacts();
    notifyListeners();
  }

  Future<bool> importQrUri(String uri) async {
    return _runMutation(() => _repository.addFromQrUri(uri), 'Verified QR contact imported');
  }

  Future<bool> lookupDirectoryHint(String hintHex, String alias) async {
    return _runMutation(
      () => _repository.addFromDirectoryHint(hintHex: hintHex, alias: alias),
      'Resolved key from zero-knowledge directory',
    );
  }

  Future<bool> addManualKey({
    required String alias,
    required String x25519Hex,
    String? ed25519Hex,
  }) async {
    return _runMutation(
      () => _repository.addManualKey(
        alias: alias,
        x25519PublicKeyHex: x25519Hex,
        ed25519PublicKeyHex: ed25519Hex,
      ),
      'Contact key added',
    );
  }

  Future<void> deleteContact(String hintHex) async {
    await _repository.removeContact(hintHex);
    await loadContacts();
  }

  Future<bool> _runMutation(
    Future<Result<ContactEntity>> Function() action,
    String okMsg,
  ) async {
    _busy = true;
    _errorMessage = null;
    _statusMessage = null;
    notifyListeners();

    final res = await action();
    _busy = false;
    switch (res) {
      case Success<ContactEntity>(value: final c):
        _statusMessage = '$okMsg (${c.alias} · ${c.hintHex.toUpperCase()})';
        await loadContacts();
        return true;
      case Err<ContactEntity>(failure: final f):
        _errorMessage = f.message;
        notifyListeners();
        return false;
    }
  }
}
