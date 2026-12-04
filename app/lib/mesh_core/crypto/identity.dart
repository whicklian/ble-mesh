import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto_hash;
import 'package:cryptography/cryptography.dart';

import '../framing/packet.dart';
import 'hint.dart';

/// Parsed signed contact bundle shared via QR code or URI.
class ContactBundle {
  const ContactBundle({
    required this.alias,
    required this.x25519PublicKey,
    required this.ed25519PublicKey,
    required this.hint,
    required this.verified,
  });

  final String alias;
  final Uint8List x25519PublicKey;
  final Uint8List ed25519PublicKey;
  final Uint8List hint;
  final bool verified;

  String get hintHex => bytesToHex(hint);
  String get x25519Hex => bytesToHex(x25519PublicKey);
  String get ed25519Hex => bytesToHex(ed25519PublicKey);
}

/// Cryptographic identity holding Ed25519 (signing) and X25519 (encryption) keypairs.
class MeshIdentity {
  MeshIdentity._({
    required this.masterSeed,
    required this.ed25519Seed,
    required this.ed25519PublicKey,
    required this.ed25519KeyPair,
    required this.x25519Seed,
    required this.x25519PublicKey,
    required this.x25519KeyPair,
    required this.hint,
    required this.callsign,
  });

  static final Ed25519 _ed25519 = Ed25519();
  static final X25519 _x25519 = X25519();
  static final Random _rng = Random.secure();

  final Uint8List masterSeed;
  final Uint8List ed25519Seed;
  final Uint8List ed25519PublicKey;
  final SimpleKeyPair ed25519KeyPair;
  final Uint8List x25519Seed;
  final Uint8List x25519PublicKey;
  final SimpleKeyPair x25519KeyPair;
  final Uint8List hint;
  final String callsign;

  String get hintHex => bytesToHex(hint);
  String get masterSeedHex => bytesToHex(masterSeed);
  String get x25519PublicKeyHex => bytesToHex(x25519PublicKey);
  String get ed25519PublicKeyHex => bytesToHex(ed25519PublicKey);

  /// Generates a fresh cryptographic identity from OS CSPRNG.
  static Future<MeshIdentity> generate({String? callsign}) async {
    final seed = Uint8List(32);
    for (var i = 0; i < 32; i++) {
      seed[i] = _rng.nextInt(256);
    }
    return fromMasterSeed(seed, callsign: callsign);
  }

  /// Deterministically derives both Ed25519 and X25519 keypairs from a 32-byte master seed.
  static Future<MeshIdentity> fromMasterSeed(
    Uint8List masterSeed, {
    String? callsign,
  }) async {
    if (masterSeed.length != 32) {
      throw ArgumentError('Master seed must be 32 bytes, got ${masterSeed.length}');
    }
    final edSeed = Uint8List.fromList(
      crypto_hash.sha256.convert([
        ...utf8.encode('ble-mesh-v1:ed25519'),
        ...masterSeed,
      ]).bytes,
    );
    final xSeed = Uint8List.fromList(
      crypto_hash.sha256.convert([
        ...utf8.encode('ble-mesh-v1:x25519'),
        ...masterSeed,
      ]).bytes,
    );

    final edKeyPair = await _ed25519.newKeyPairFromSeed(edSeed);
    final edPk = Uint8List.fromList((await edKeyPair.extractPublicKey()).bytes);

    final xKeyPair = await _x25519.newKeyPairFromSeed(xSeed);
    final xPk = Uint8List.fromList((await xKeyPair.extractPublicKey()).bytes);

    final hint = RecipientHint.derive(xPk);
    final resolvedCallsign =
        (callsign != null && callsign.trim().isNotEmpty) ? callsign.trim() : 'NODE-${bytesToHex(hint).toUpperCase()}';

    return MeshIdentity._(
      masterSeed: Uint8List.fromList(masterSeed),
      ed25519Seed: edSeed,
      ed25519PublicKey: edPk,
      ed25519KeyPair: edKeyPair,
      x25519Seed: xSeed,
      x25519PublicKey: xPk,
      x25519KeyPair: xKeyPair,
      hint: hint,
      callsign: resolvedCallsign,
    );
  }

  /// Signs arbitrary [message] bytes with this identity's Ed25519 key.
  Future<Uint8List> sign(Uint8List message) async {
    final sig = await _ed25519.sign(message, keyPair: ed25519KeyPair);
    return Uint8List.fromList(sig.bytes);
  }

  /// Verifies an Ed25519 [signature] over [message] using [ed25519PublicKey].
  static Future<bool> verifySignature({
    required Uint8List message,
    required Uint8List signature,
    required Uint8List ed25519PublicKey,
  }) async {
    if (signature.length != 64 || ed25519PublicKey.length != 32) {
      return false;
    }
    return _ed25519.verify(
      message,
      signature: Signature(
        signature,
        publicKey: SimplePublicKey(ed25519PublicKey, type: KeyPairType.ed25519),
      ),
    );
  }

  /// Human-verifiable 16-hex-char safety fingerprint (`XXXX-XXXX-XXXX-XXXX`).
  String safetyFingerprint() {
    final digest = crypto_hash.sha256.convert([...x25519PublicKey, ...ed25519PublicKey]);
    final hex = bytesToHex(Uint8List.fromList(digest.bytes.sublist(0, 8))).toUpperCase();
    return '${hex.substring(0, 4)}-${hex.substring(4, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}';
  }

  /// Exports a signed contact QR URI (`blemesh://v1?name=...&x=...&e=...&sig=...`).
  Future<String> toContactUri({String? alias}) async {
    final name = alias ?? callsign;
    final body = Uint8List.fromList([
      ...utf8.encode('ble-mesh-v1:contact'),
      ...x25519PublicKey,
      ...ed25519PublicKey,
      ...utf8.encode(name),
    ]);
    final sig = await sign(body);
    return Uri(
      scheme: 'blemesh',
      host: 'v1',
      queryParameters: {
        'name': name,
        'x': base64UrlEncode(x25519PublicKey),
        'e': base64UrlEncode(ed25519PublicKey),
        'sig': base64UrlEncode(sig),
      },
    ).toString();
  }

  /// Parses and verifies a signed `blemesh://v1?...` contact QR URI.
  static Future<ContactBundle> parseContactUri(String rawUri) async {
    final uri = Uri.tryParse(rawUri.trim());
    if (uri == null || uri.scheme != 'blemesh' || uri.host != 'v1') {
      throw const FormatException('Invalid blemesh://v1 contact URI');
    }
    final name = uri.queryParameters['name']?.trim() ?? '';
    final xParam = uri.queryParameters['x'];
    final eParam = uri.queryParameters['e'];
    final sigParam = uri.queryParameters['sig'];
    if (name.isEmpty || xParam == null || eParam == null || sigParam == null) {
      throw const FormatException('Missing contact bundle parameters');
    }
    final xPk = Uint8List.fromList(base64Url.decode(xParam));
    final edPk = Uint8List.fromList(base64Url.decode(eParam));
    final sig = Uint8List.fromList(base64Url.decode(sigParam));
    if (xPk.length != 32 || edPk.length != 32 || sig.length != 64) {
      throw const FormatException('Invalid contact key or signature length');
    }

    final body = Uint8List.fromList([
      ...utf8.encode('ble-mesh-v1:contact'),
      ...xPk,
      ...edPk,
      ...utf8.encode(name),
    ]);
    final verified = await verifySignature(
      message: body,
      signature: sig,
      ed25519PublicKey: edPk,
    );
    if (!verified) {
      throw const FormatException('Contact bundle signature verification failed');
    }

    return ContactBundle(
      alias: name,
      x25519PublicKey: xPk,
      ed25519PublicKey: edPk,
      hint: RecipientHint.derive(xPk),
      verified: true,
    );
  }
}
