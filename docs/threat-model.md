# Threat Model & Zero-Knowledge Guarantees

## 1. Security Goals

1. **Zero-Knowledge Relays**: Intermediate phones forwarding packets over BLE observe only header metadata (`magic`, `ttl`, `hopCount`, `messageId`, `chunkIndex`, `chunkTotal`, 4-byte `recipientHint`) and authenticated ciphertext (`XChaCha20-Poly1305`). Relays cannot read plaintext or identify the sender.
2. **Zero-Knowledge Optional Backend**: The Node.js gateway/directory stores only `(hint, public_key, registered_at, expires_at)`. Packet validation endpoints inspect structural framing and CRC bounds only and never persist or log payload content.
3. **Offline Autonomy**: Identity generation, QR contact verification, encryption, chunking, relaying, and storage require zero network connectivity.

## 2. Cryptographic Construction

- **Identity**: `Ed25519` (signing/verification) + `X25519` (key agreement), deterministically derivable from a 32-byte master seed with domain separation.
- **Recipient Hint**: `SHA-256(recipientX25519PublicKey)[0..4]` (4 bytes). Multiple keys can theoretically collide on 32 bits (`2^-32`), so recipients attempt decryption only when `hint` matches and rely on Poly1305 tag verification to reject non-matching frames in constant time without leaking plaintext.
- **Sealed Box (`X25519 + XChaCha20-Poly1305`)**:
  - Sender generates a fresh ephemeral X25519 keypair `(ephSk, ephPk)`.
  - `sharedSecret = X25519(ephSk, recipientX25519Pk)`
  - `encKey = SHA-256("ble-mesh-v1-box-key" || sharedSecret || ephPk || recipientX25519Pk)`
  - `nonce = SHA-256("ble-mesh-v1-box-nonce" || ephPk || recipientX25519Pk)[0..24]`
  - `aad = ephPk || recipientX25519Pk`
  - Ciphertext = `ephPk (32B) || XChaCha20-Poly1305(encKey, nonce, innerEnvelope, aad)`
- **Authenticated Inner Envelope (Encrypted Inside Box)**:
  - Carries `senderX25519Pk (32B)`, `senderEd25519Pk (32B)`, `timestampSec (4B)`, `plaintext`, and an `Ed25519` signature over `"ble-mesh-v1-msg" || recipientHint || timestampSec || plaintext`.
  - Prevents sender spoofing while hiding sender identity from every relay hop.

## 3. Mitigations Against Mesh Abuse

- **Replay / Amplification Attacks**: Bounded `seen_packets` cache (`4096` entries, `300s` replay window) + strict `ttl <= 15` cap + `hopCount` tracking.
- **Queue Exhaustion (DoS)**: Bounded `relay_queue` (`256` frames) with priority + age eviction, plus round-robin message fairness.
- **Backend Abuse**: Per-IP sliding-window rate limiter on directory writes/lookups and packet gateway endpoints, strict Zod payload validation, and structured request logging that strips payloads.
- **BLE Link-Layer Tracking**: No persistent BLE MAC addresses are embedded in protocol headers or stored in SQLite/Postgres; Android randomizes BLE advertising addresses automatically per advertising set.
