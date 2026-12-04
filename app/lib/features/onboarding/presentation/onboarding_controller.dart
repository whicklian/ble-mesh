import 'package:flutter/foundation.dart';

import '../../../core/utils/result.dart';
import '../../../mesh_core/crypto/identity.dart';
import '../domain/identity_repository.dart';

class OnboardingController extends ChangeNotifier {
  OnboardingController({
    required IdentityRepository repository,
    required Future<bool> Function() requestBlePermissions,
  })  : _repository = repository, // ignore: prefer_initializing_formals
        _requestBlePermissions = requestBlePermissions; // ignore: prefer_initializing_formals

  final IdentityRepository _repository;
  final Future<bool> Function() _requestBlePermissions;

  MeshIdentity? _identity;
  bool _loading = true;
  bool _permissionsGranted = false;
  String? _errorMessage;

  MeshIdentity? get identity => _identity;
  bool get isLoading => _loading;
  bool get hasIdentity => _identity != null;
  bool get permissionsGranted => _permissionsGranted;
  String? get errorMessage => _errorMessage;

  Future<void> initialize() async {
    _loading = true;
    notifyListeners();
    _identity = await _repository.loadIdentity();
    _loading = false;
    notifyListeners();
  }

  Future<void> grantPermissions() async {
    _permissionsGranted = await _requestBlePermissions();
    notifyListeners();
  }

  Future<bool> createIdentity({
    required String callsign,
    String? masterSeedHex,
    bool publishToDirectory = false,
  }) async {
    _loading = true;
    _errorMessage = null;
    notifyListeners();

    final res = await _repository.createIdentity(
      callsign: callsign,
      masterSeedHex: masterSeedHex,
      publishToDirectory: publishToDirectory,
    );

    _loading = false;
    switch (res) {
      case Success<MeshIdentity>(value: final id):
        _identity = id;
        notifyListeners();
        return true;
      case Err<MeshIdentity>(failure: final f):
        _errorMessage = f.message;
        notifyListeners();
        return false;
    }
  }

  Future<void> wipeIdentity() async {
    await _repository.clearIdentity();
    _identity = null;
    notifyListeners();
  }
}
