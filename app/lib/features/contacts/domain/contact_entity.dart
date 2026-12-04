import 'dart:typed_data';

import '../../../mesh_core/framing/packet.dart';

class ContactEntity {
  const ContactEntity({
    required this.hintHex,
    required this.alias,
    required this.x25519PublicKeyHex,
    this.ed25519PublicKeyHex,
    required this.verified,
    this.lastSeenMs,
    required this.createdAtMs,
  });

  final String hintHex;
  final String alias;
  final String x25519PublicKeyHex;
  final String? ed25519PublicKeyHex;
  final bool verified;
  final int? lastSeenMs;
  final int createdAtMs;

  Uint8List get x25519PublicKeyBytes => hexToBytes(x25519PublicKeyHex);
  Uint8List get hintBytes => hexToBytes(hintHex);
}
