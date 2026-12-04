# Database & Storage Schema

## 1. Optional Backend Database (PostgreSQL)

The backend stores **only** anonymous routing hints and public X25519 keys. No plaintext, message content, sender identity, or IP-to-message associations are stored.

```sql
CREATE TABLE directory (
  hint           BYTEA PRIMARY KEY,
  public_key     BYTEA NOT NULL,
  registered_at  TIMESTAMPTZ DEFAULT now(),
  expires_at     TIMESTAMPTZ
);
```

- `hint`: 4-byte truncated `SHA-256(public_key)[0..4]`.
- `public_key`: 32-byte X25519 public key.
- `registered_at`: registration/refresh timestamp.
- `expires_at`: optional TTL timestamp (defaults to `now() + 30 days`).

An index `idx_directory_expires_at ON directory (expires_at)` allows fast pruning of expired entries.

## 2. Mobile Local Database (SQLite)

### Migration `v1_initial`

- `messages`: stores assembled local & received messages (`id`, `message_id`, `peer_hint`, `direction`, `body`, `status`, `hop_count`, `chunk_total`, `encrypted`, `created_at_ms`).
- `seen_packets`: stores deduplication tuple (`dedup_key PRIMARY KEY`, `message_id`, `chunk_index`, `first_seen_ms`, `expires_at_ms`).
- `relay_queue`: persists store-and-forward packets across app restarts (`queue_id PRIMARY KEY`, `message_id`, `chunk_index`, `packet_bytes`, `priority`, `ttl`, `hop_count`, `attempts`, `enqueued_at_ms`, `next_tx_at_ms`).
- `preferences`: key-value persistence for duty-cycle mode, foreground service toggle, and optional backend gateway URL.

### Migration `v2_contacts_and_keys`

- `local_identity`: stores the device's master seed / Ed25519 + X25519 keys, display callsign, and 4-byte hint.
- `contacts`: stores verified peer contacts (`hint_hex PRIMARY KEY`, `alias`, `x25519_public_key`, `ed25519_public_key`, `verified`, `last_seen_ms`, `created_at_ms`).
