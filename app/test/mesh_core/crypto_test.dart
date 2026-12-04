import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ble_mesh/mesh_core/crypto/box.dart';
import 'package:ble_mesh/mesh_core/crypto/hint.dart';
import 'package:ble_mesh/mesh_core/crypto/identity.dart';
import 'package:ble_mesh/mesh_core/framing/packet.dart';
import 'package:test/test.dart';

void main() {
  group('Phase 4 Zero-Knowledge Crypto & Cross-Language Vectors', () {
    test('Matches every cross-language test vector in packages/crypto-test-vectors/vectors.json', () async {
      final file = File('../packages/crypto-test-vectors/vectors.json');
      expect(file.existsSync(), isTrue);
      final root = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final vectors = (root['vectors'] as List).cast<Map<String, dynamic>>();
      expect(vectors.length, greaterThanOrEqualTo(2));

      for (final v in vectors) {
        final senderJson = v['sender'] as Map<String, dynamic>;
        final recipientJson = v['recipient'] as Map<String, dynamic>;

        final sender = await MeshIdentity.fromMasterSeed(
          hexToBytes(senderJson['masterSeedHex'] as String),
          callsign: 'SENDER',
        );
        final recipient = await MeshIdentity.fromMasterSeed(
          hexToBytes(recipientJson['masterSeedHex'] as String),
          callsign: 'RECIPIENT',
        );

        expect(sender.ed25519PublicKeyHex, equals(senderJson['ed25519PublicKeyHex']), reason: '${v['name']} sender Ed25519 PK');
        expect(sender.x25519PublicKeyHex, equals(senderJson['x25519PublicKeyHex']), reason: '${v['name']} sender X25519 PK');
        expect(sender.hintHex, equals(senderJson['hintHex']), reason: '${v['name']} sender hint');

        expect(recipient.ed25519PublicKeyHex, equals(recipientJson['ed25519PublicKeyHex']));
        expect(recipient.x25519PublicKeyHex, equals(recipientJson['x25519PublicKeyHex']));
        expect(recipient.hintHex, equals(recipientJson['hintHex']));

        final ephSeed = hexToBytes(v['ephemeralSeedHex'] as String);
        final rawPlaintext = hexToBytes(v['plaintextHex'] as String);

        final rawSealed = await MeshCryptoBox.sealRaw(
          plaintext: rawPlaintext,
          recipientX25519PublicKey: recipient.x25519PublicKey,
          ephemeralSeed: ephSeed,
        );
        expect(bytesToHex(rawSealed), equals(v['rawSealedBoxHex']), reason: '${v['name']} rawSealedBoxHex');

        final rawOpened = await MeshCryptoBox.openRaw(
          sealedBytes: hexToBytes(v['rawSealedBoxHex'] as String),
          recipientKeyPair: recipient.x25519KeyPair,
        );
        expect(utf8.decode(rawOpened), equals(v['plaintextUtf8']));

        final authSealed = await MeshCryptoBox.sealAuthenticatedMessage(
          plaintext: v['plaintextUtf8'] as String,
          sender: sender,
          recipientX25519PublicKey: recipient.x25519PublicKey,
          timestampSec: v['timestampSec'] as int,
          ephemeralSeed: ephSeed,
        );
        expect(
          bytesToHex(authSealed),
          equals(v['authenticatedSealedBoxHex']),
          reason: '${v['name']} authenticatedSealedBoxHex',
        );

        final decrypted = await MeshCryptoBox.openAuthenticatedMessage(
          sealedBytes: hexToBytes(v['authenticatedSealedBoxHex'] as String),
          recipient: recipient,
        );
        expect(decrypted.plaintext, equals(v['plaintextUtf8']));
        expect(decrypted.signatureVerified, isTrue);
        expect(bytesToHex(decrypted.senderHint), equals(sender.hintHex));
      }
    });

    test('Rejects wrong recipient key and tampered ciphertext', () async {
      final alice = await MeshIdentity.generate(callsign: 'ALPHA');
      final bob = await MeshIdentity.generate(callsign: 'BRAVO');
      final eve = await MeshIdentity.generate(callsign: 'EVE');

      final sealed = await MeshCryptoBox.sealAuthenticatedMessage(
        plaintext: 'Zero-knowledge coordinates 12.34, 56.78',
        sender: alice,
        recipientX25519PublicKey: bob.x25519PublicKey,
      );

      // Relay / Eve cannot decrypt.
      await expectLater(
        MeshCryptoBox.openAuthenticatedMessage(sealedBytes: sealed, recipient: eve),
        throwsA(isA<MeshCryptoException>()),
      );

      // Tampering Poly1305 tag / ciphertext fails auth.
      final tampered = Uint8List.fromList(sealed)..[sealed.length - 1] ^= 0xFF;
      await expectLater(
        MeshCryptoBox.openAuthenticatedMessage(sealedBytes: tampered, recipient: bob),
        throwsA(isA<MeshCryptoException>()),
      );
    });

    test('Signed contact QR bundle round-trips and detects forgery', () async {
      final alice = await MeshIdentity.generate(callsign: 'RANGER-01');
      final uri = await alice.toContactUri();
      expect(uri.startsWith('blemesh://v1?'), isTrue);

      final bundle = await MeshIdentity.parseContactUri(uri);
      expect(bundle.alias, equals('RANGER-01'));
      expect(bundle.verified, isTrue);
      expect(bundle.hintHex, equals(alice.hintHex));
      expect(RecipientHint.matches(bundle.hint, alice.hint), isTrue);

      final forged = uri.replaceFirst('RANGER-01', 'SPOOF-99');
      await expectLater(
        MeshIdentity.parseContactUri(forged),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
