import '../api_client.dart';

class DirectoryLookupResult {
  const DirectoryLookupResult({
    required this.hint,
    required this.publicKeyHex,
    required this.publicKeyBase64,
    required this.registeredAt,
    this.expiresAt,
  });

  final String hint;
  final String publicKeyHex;
  final String publicKeyBase64;
  final String registeredAt;
  final String? expiresAt;

  factory DirectoryLookupResult.fromJson(Map<String, dynamic> json) {
    return DirectoryLookupResult(
      hint: json['hint'] as String,
      publicKeyHex: json['publicKeyHex'] as String,
      publicKeyBase64: json['publicKeyBase64'] as String,
      registeredAt: json['registeredAt'] as String,
      expiresAt: json['expiresAt'] as String?,
    );
  }
}

/// Directory API endpoint client storing ONLY `(hint, public_key, registered_at, expires_at)`.
class DirectoryApi {
  DirectoryApi(this._client);
  final ApiClient _client;

  Future<DirectoryLookupResult> registerPublicKey({
    required String publicKeyHex,
    required String hintHex,
    int expiresInDays = 30,
  }) async {
    final json = await _client.postJson('/v1/directory', {
      'publicKey': publicKeyHex,
      'hint': hintHex,
      'expiresInDays': expiresInDays,
    });
    return DirectoryLookupResult.fromJson(json);
  }

  Future<DirectoryLookupResult> resolveHint(String hintHex) async {
    final json = await _client.getJson('/v1/directory/${hintHex.toLowerCase()}');
    return DirectoryLookupResult.fromJson(json);
  }
}
