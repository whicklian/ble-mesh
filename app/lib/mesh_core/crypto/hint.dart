import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto_hash;

import '../framing/generated_protocol.dart';
import '../framing/packet.dart';

/// 4-byte truncated SHA-256 recipient hint derived from a 32-byte X25519 public key.
abstract final class RecipientHint {
  /// Broadcast sentinel hint (`0xFFFFFFFF`).
  static final Uint8List broadcast = Uint8List.fromList([0xFF, 0xFF, 0xFF, 0xFF]);

  /// Derives the 4-byte truncated SHA-256 hint synchronously from a 32-byte X25519 public key.
  static Uint8List derive(Uint8List x25519PublicKey) {
    if (x25519PublicKey.length != ProtocolConstants.publicKeyBytes) {
      throw PacketValidationException(
        PacketErrorCode.invalidHint,
        'Expected ${ProtocolConstants.publicKeyBytes}-byte X25519 public key, got ${x25519PublicKey.length}',
      );
    }
    final digest = crypto_hash.sha256.convert(x25519PublicKey);
    return Uint8List.fromList(digest.bytes.sublist(0, ProtocolConstants.hintBytes));
  }

  /// Derives lowercase 8-character hex hint string.
  static String deriveHex(Uint8List x25519PublicKey) => bytesToHex(derive(x25519PublicKey));

  /// Constant-time 4-byte comparison of two hints.
  static bool matches(Uint8List a, Uint8List b) {
    if (a.length != ProtocolConstants.hintBytes || b.length != ProtocolConstants.hintBytes) {
      return false;
    }
    var diff = 0;
    for (var i = 0; i < ProtocolConstants.hintBytes; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  /// Returns true when [hint] equals `0xFFFFFFFF`.
  static bool isBroadcast(Uint8List hint) => matches(hint, broadcast);
}
