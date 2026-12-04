import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto_hash;
import 'package:cryptography/cryptography.dart';

import 'hint.dart';
import 'identity.dart';

/// Exception thrown when sealed-box decryption or authentication fails.
class MeshCryptoException implements Exception {
  const MeshCryptoException(this.message);
  final String message;

  @override
  String toString() => 'MeshCryptoException: $message';
}

/// Authenticated decrypted DM payload recovered from a sealed box.
class DecryptedMeshMessage {
  const DecryptedMeshMessage({
    required this.plaintext,
    required this.senderX25519PublicKey,
    required this.senderEd25519PublicKey,
    required this.senderHint,
    required this.timestampSec,
    required this.signatureVerified,
  });

  final String plaintext;
  final Uint8List senderX25519PublicKey;
  final Uint8List senderEd25519PublicKey;
  final Uint8List senderHint;
  final int timestampSec;
  final bool signatureVerified;
}

/// Zero-knowledge ephemeral X25519 + XChaCha20-Poly1305 sealed-box encryption.
abstract final class MeshCryptoBox {
  static final X25519 _x25519 = X25519();
  static final Xchacha20 _xchacha = Xchacha20.poly1305Aead();
  static const int _innerEnvelopeVersion = 0x01;
  static const int rawBoxOverheadBytes = 48; // 32B ephemeral PK + 16B Poly1305 MAC

  /// Encrypts raw bytes with an ephemeral X25519 keypair + XChaCha20-Poly1305.
  ///
  /// Wire format: `ephemeralPk (32B) || ciphertext (N B) || poly1305Tag (16B)`.
  static Future<Uint8List> sealRaw({
    required Uint8List plaintext,
    required Uint8List recipientX25519PublicKey,
    Uint8List? ephemeralSeed,
  }) async {
    if (recipientX25519PublicKey.length != 32) {
      throw const MeshCryptoException('Recipient X25519 public key must be 32 bytes');
    }

    final SimpleKeyPair ephKeyPair;
    if (ephemeralSeed != null) {
      if (ephemeralSeed.length != 32) {
        throw const MeshCryptoException('Ephemeral seed must be 32 bytes');
      }
      ephKeyPair = await _x25519.newKeyPairFromSeed(ephemeralSeed);
    } else {
      ephKeyPair = await _x25519.newKeyPair();
    }

    final ephPk = Uint8List.fromList((await ephKeyPair.extractPublicKey()).bytes);
    final recipientPkObj = SimplePublicKey(recipientX25519PublicKey, type: KeyPairType.x25519);
    final shared = await _x25519.sharedSecretKey(
      keyPair: ephKeyPair,
      remotePublicKey: recipientPkObj,
    );
    final sharedBytes = Uint8List.fromList(await shared.extractBytes());

    final encKeyBytes = _deriveEncryptionKey(sharedBytes, ephPk, recipientX25519PublicKey);
    final nonce = _deriveNonce(ephPk, recipientX25519PublicKey);
    final aad = Uint8List.fromList([...ephPk, ...recipientX25519PublicKey]);

    final box = await _xchacha.encrypt(
      plaintext,
      secretKey: SecretKey(encKeyBytes),
      nonce: nonce,
      aad: aad,
    );

    final out = Uint8List(32 + box.cipherText.length + box.mac.bytes.length);
    out.setRange(0, 32, ephPk);
    out.setRange(32, 32 + box.cipherText.length, box.cipherText);
    out.setRange(32 + box.cipherText.length, out.length, box.mac.bytes);
    return out;
  }

  /// Decrypts raw sealed-box bytes using [recipientKeyPair].
  static Future<Uint8List> openRaw({
    required Uint8List sealedBytes,
    required SimpleKeyPair recipientKeyPair,
    Uint8List? recipientPublicKey,
  }) async {
    if (sealedBytes.length < rawBoxOverheadBytes) {
      throw const MeshCryptoException('Sealed box shorter than 48-byte minimum');
    }

    final ephPkBytes = sealedBytes.sublist(0, 32);
    final macBytes = sealedBytes.sublist(sealedBytes.length - 16);
    final cipherText = sealedBytes.sublist(32, sealedBytes.length - 16);

    final recipientPk = recipientPublicKey ??
        Uint8List.fromList((await recipientKeyPair.extractPublicKey()).bytes);
    final shared = await _x25519.sharedSecretKey(
      keyPair: recipientKeyPair,
      remotePublicKey: SimplePublicKey(ephPkBytes, type: KeyPairType.x25519),
    );
    final sharedBytes = Uint8List.fromList(await shared.extractBytes());

    final encKeyBytes = _deriveEncryptionKey(sharedBytes, ephPkBytes, recipientPk);
    final nonce = _deriveNonce(ephPkBytes, recipientPk);
    final aad = Uint8List.fromList([...ephPkBytes, ...recipientPk]);

    try {
      final clear = await _xchacha.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
        secretKey: SecretKey(encKeyBytes),
        aad: aad,
      );
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const MeshCryptoException('Sealed-box authentication failed (wrong key or tampered ciphertext)');
    }
  }

  /// Encrypts and signs a DM inside a sealed box so relay nodes observe zero sender identity.
  static Future<Uint8List> sealAuthenticatedMessage({
    required String plaintext,
    required MeshIdentity sender,
    required Uint8List recipientX25519PublicKey,
    int? timestampSec,
    Uint8List? ephemeralSeed,
  }) async {
    final plaintextBytes = Uint8List.fromList(utf8.encode(plaintext));
    if (plaintextBytes.length > 0xFFFF) {
      throw const MeshCryptoException('Message exceeds 65535 bytes');
    }
    final ts = timestampSec ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000);
    final recipientHint = RecipientHint.derive(recipientX25519PublicKey);

    final tsBytes = Uint8List(4);
    ByteData.sublistView(tsBytes).setUint32(0, ts, Endian.big);

    final lenBytes = Uint8List(2);
    ByteData.sublistView(lenBytes).setUint16(0, plaintextBytes.length, Endian.big);

    final sigPayload = Uint8List.fromList([
      ...utf8.encode('ble-mesh-v1-msg'),
      ...recipientHint,
      ...tsBytes,
      ...plaintextBytes,
    ]);
    final sig = await sender.sign(sigPayload);

    final innerEnvelope = Uint8List(1 + 32 + 32 + 4 + 2 + plaintextBytes.length + 64);
    var offset = 0;
    innerEnvelope[offset++] = _innerEnvelopeVersion;
    innerEnvelope.setRange(offset, offset + 32, sender.x25519PublicKey);
    offset += 32;
    innerEnvelope.setRange(offset, offset + 32, sender.ed25519PublicKey);
    offset += 32;
    innerEnvelope.setRange(offset, offset + 4, tsBytes);
    offset += 4;
    innerEnvelope.setRange(offset, offset + 2, lenBytes);
    offset += 2;
    innerEnvelope.setRange(offset, offset + plaintextBytes.length, plaintextBytes);
    offset += plaintextBytes.length;
    innerEnvelope.setRange(offset, offset + 64, sig);

    return sealRaw(
      plaintext: innerEnvelope,
      recipientX25519PublicKey: recipientX25519PublicKey,
      ephemeralSeed: ephemeralSeed,
    );
  }

  /// Decrypts a sealed DM and verifies the embedded Ed25519 signature.
  static Future<DecryptedMeshMessage> openAuthenticatedMessage({
    required Uint8List sealedBytes,
    required MeshIdentity recipient,
  }) async {
    final inner = await openRaw(
      sealedBytes: sealedBytes,
      recipientKeyPair: recipient.x25519KeyPair,
      recipientPublicKey: recipient.x25519PublicKey,
    );
    if (inner.length < 1 + 32 + 32 + 4 + 2 + 64) {
      throw const MeshCryptoException('Malformed inner message envelope');
    }
    if (inner[0] != _innerEnvelopeVersion) {
      throw MeshCryptoException('Unsupported inner envelope version: ${inner[0]}');
    }

    final senderX25519Pk = inner.sublist(1, 33);
    final senderEd25519Pk = inner.sublist(33, 65);
    final tsBytes = inner.sublist(65, 69);
    final ts = ByteData.sublistView(tsBytes).getUint32(0, Endian.big);
    final ptLen = ByteData.sublistView(inner, 69, 71).getUint16(0, Endian.big);

    if (inner.length != 71 + ptLen + 64) {
      throw const MeshCryptoException('Inner envelope length mismatch');
    }

    final plaintextBytes = inner.sublist(71, 71 + ptLen);
    final sig = inner.sublist(71 + ptLen);

    final sigPayload = Uint8List.fromList([
      ...utf8.encode('ble-mesh-v1-msg'),
      ...recipient.hint,
      ...tsBytes,
      ...plaintextBytes,
    ]);
    final valid = await MeshIdentity.verifySignature(
      message: sigPayload,
      signature: sig,
      ed25519PublicKey: senderEd25519Pk,
    );
    if (!valid) {
      throw const MeshCryptoException('Inner Ed25519 sender signature verification failed');
    }

    return DecryptedMeshMessage(
      plaintext: utf8.decode(plaintextBytes),
      senderX25519PublicKey: senderX25519Pk,
      senderEd25519PublicKey: senderEd25519Pk,
      senderHint: RecipientHint.derive(senderX25519Pk),
      timestampSec: ts,
      signatureVerified: true,
    );
  }

  static Uint8List _deriveEncryptionKey(
    Uint8List sharedSecret,
    Uint8List ephPk,
    Uint8List recipientPk,
  ) {
    final digest = crypto_hash.sha256.convert([
      ...utf8.encode('ble-mesh-v1-box-key'),
      ...sharedSecret,
      ...ephPk,
      ...recipientPk,
    ]);
    return Uint8List.fromList(digest.bytes);
  }

  static Uint8List _deriveNonce(Uint8List ephPk, Uint8List recipientPk) {
    final digest = crypto_hash.sha256.convert([
      ...utf8.encode('ble-mesh-v1-box-nonce'),
      ...ephPk,
      ...recipientPk,
    ]);
    return Uint8List.fromList(digest.bytes.sublist(0, 24));
  }
}
