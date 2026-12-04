import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { ed25519, x25519 } from '@noble/curves/ed25519.js';
import { xchacha20poly1305 } from '@noble/ciphers/chacha.js';
import { sha256 } from '@noble/hashes/sha2.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const outPath = path.resolve(__dirname, 'vectors.json');

const encoder = new TextEncoder();

function concatBytes(...arrays: Uint8Array[]): Uint8Array {
  const total = arrays.reduce((acc, a) => acc + a.length, 0);
  const out = new Uint8Array(total);
  let offset = 0;
  for (const a of arrays) {
    out.set(a, offset);
    offset += a.length;
  }
  return out;
}

function toHex(bytes: Uint8Array): string {
  return Buffer.from(bytes).toString('hex');
}

function deriveIdentityFromMasterSeed(masterSeed: Uint8Array) {
  const edSeed = sha256(concatBytes(encoder.encode('ble-mesh-v1:ed25519'), masterSeed));
  const xSeed = sha256(concatBytes(encoder.encode('ble-mesh-v1:x25519'), masterSeed));
  const edPublicKey = ed25519.getPublicKey(edSeed);
  const xPublicKey = x25519.getPublicKey(xSeed);
  const hint = sha256(xPublicKey).slice(0, 4);
  return { edSeed, xSeed, edPublicKey, xPublicKey, hint };
}

function sealRaw(
  plaintext: Uint8Array,
  recipientX25519Pk: Uint8Array,
  ephemeralSeed: Uint8Array,
) {
  const ephemeralPk = x25519.getPublicKey(ephemeralSeed);
  const sharedSecret = x25519.getSharedSecret(ephemeralSeed, recipientX25519Pk);
  const encKey = sha256(
    concatBytes(
      encoder.encode('ble-mesh-v1-box-key'),
      sharedSecret,
      ephemeralPk,
      recipientX25519Pk,
    ),
  );
  const nonce = sha256(
    concatBytes(
      encoder.encode('ble-mesh-v1-box-nonce'),
      ephemeralPk,
      recipientX25519Pk,
    ),
  ).slice(0, 24);
  const aad = concatBytes(ephemeralPk, recipientX25519Pk);
  const cipherAndTag = xchacha20poly1305(encKey, nonce, aad).encrypt(plaintext);
  const sealed = concatBytes(ephemeralPk, cipherAndTag);
  return { ephemeralPk, sharedSecret, encKey, nonce, aad, sealed };
}

function makeVector(
  name: string,
  senderMasterSeedByte: number,
  recipientMasterSeedByte: number,
  ephemeralSeedByte: number,
  timestampSec: number,
  plaintextUtf8: string,
) {
  const senderMasterSeed = new Uint8Array(32).fill(senderMasterSeedByte);
  const recipientMasterSeed = new Uint8Array(32).fill(recipientMasterSeedByte);
  const ephemeralSeed = new Uint8Array(32).fill(ephemeralSeedByte);

  const sender = deriveIdentityFromMasterSeed(senderMasterSeed);
  const recipient = deriveIdentityFromMasterSeed(recipientMasterSeed);
  const plaintext = encoder.encode(plaintextUtf8);

  // Raw sealed-box vector
  const rawBox = sealRaw(plaintext, recipient.xPublicKey, ephemeralSeed);

  // Authenticated inner-envelope vector
  const tsBytes = new Uint8Array(4);
  new DataView(tsBytes.buffer).setUint32(0, timestampSec, false);
  const lenBytes = new Uint8Array(2);
  new DataView(lenBytes.buffer).setUint16(0, plaintext.length, false);
  const sigMsg = concatBytes(
    encoder.encode('ble-mesh-v1-msg'),
    recipient.hint,
    tsBytes,
    plaintext,
  );
  const signature = ed25519.sign(sigMsg, sender.edSeed);
  const innerEnvelope = concatBytes(
    new Uint8Array([0x01]),
    sender.xPublicKey,
    sender.edPublicKey,
    tsBytes,
    lenBytes,
    plaintext,
    signature,
  );
  const authBox = sealRaw(innerEnvelope, recipient.xPublicKey, ephemeralSeed);

  return {
    name,
    sender: {
      masterSeedHex: toHex(senderMasterSeed),
      ed25519SeedHex: toHex(sender.edSeed),
      ed25519PublicKeyHex: toHex(sender.edPublicKey),
      x25519SeedHex: toHex(sender.xSeed),
      x25519PublicKeyHex: toHex(sender.xPublicKey),
      hintHex: toHex(sender.hint),
    },
    recipient: {
      masterSeedHex: toHex(recipientMasterSeed),
      ed25519SeedHex: toHex(recipient.edSeed),
      ed25519PublicKeyHex: toHex(recipient.edPublicKey),
      x25519SeedHex: toHex(recipient.xSeed),
      x25519PublicKeyHex: toHex(recipient.xPublicKey),
      hintHex: toHex(recipient.hint),
    },
    ephemeralSeedHex: toHex(ephemeralSeed),
    ephemeralPublicKeyHex: toHex(rawBox.ephemeralPk),
    sharedSecretHex: toHex(rawBox.sharedSecret),
    encryptionKeyHex: toHex(rawBox.encKey),
    nonceHex: toHex(rawBox.nonce),
    timestampSec,
    plaintextUtf8,
    plaintextHex: toHex(plaintext),
    rawSealedBoxHex: toHex(rawBox.sealed),
    ed25519SignatureHex: toHex(signature),
    authenticatedEnvelopeHex: toHex(innerEnvelope),
    authenticatedSealedBoxHex: toHex(authBox.sealed),
  };
}

const vectors = {
  version: 1,
  algorithm: 'X25519 + SHA256-KDF + XChaCha20-Poly1305 + Ed25519',
  vectors: [
    makeVector(
      'short-dm-alpha-to-bravo',
      0x11,
      0x22,
      0x33,
      1796371200,
      'Meet at relay ridge 04:00 UTC.',
    ),
    makeVector(
      'unicode-dm-charlie-to-delta',
      0x44,
      0x55,
      0x66,
      1796371800,
      'Mesh beacon active ⚡ 48.8566°N, 2.3522°E — stay zero-knowledge!',
    ),
  ],
};

fs.writeFileSync(outPath, JSON.stringify(vectors, null, 2) + '\n', 'utf8');
console.log(`Wrote ${vectors.vectors.length} crypto test vectors -> ${outPath}`);
