-- BLE Advertising Mesh optional directory table.
-- Stores ONLY 4-byte truncated SHA-256 hints and 32-byte X25519 public keys.
-- Never stores message content, sender identifiers, or plaintext.

CREATE TABLE IF NOT EXISTS directory (
  hint           BYTEA PRIMARY KEY,
  public_key     BYTEA NOT NULL,
  registered_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at     TIMESTAMPTZ,
  CONSTRAINT chk_hint_len CHECK (octet_length(hint) = 4),
  CONSTRAINT chk_pubkey_len CHECK (octet_length(public_key) = 32)
);

CREATE INDEX IF NOT EXISTS idx_directory_expires_at
  ON directory (expires_at);
