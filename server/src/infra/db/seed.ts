import { x25519 } from '@noble/curves/ed25519.js';
import { sha256 } from '@noble/hashes/sha2.js';
import { loadEnv } from '../../config/env.js';
import { DatabaseClient } from './client.js';

async function seed() {
  const env = loadEnv();
  if (!env.DATABASE_URL) {
    console.error('DATABASE_URL is required to run db:seed');
    process.exit(1);
  }

  const db = new DatabaseClient(env.DATABASE_URL);
  try {
    await db.runMigrations();
    const seeds = [0x11, 0x22, 0x44, 0x55];
    for (const byte of seeds) {
      const master = new Uint8Array(32).fill(byte);
      const xSeed = sha256(
        new Uint8Array([...new TextEncoder().encode('ble-mesh-v1:x25519'), ...master]),
      );
      const pk = Buffer.from(x25519.getPublicKey(xSeed));
      const hint = Buffer.from(sha256(pk).slice(0, 4));
      await db.pool.query(
        `INSERT INTO directory (hint, public_key, registered_at, expires_at)
         VALUES ($1, $2, now(), now() + interval '30 days')
         ON CONFLICT (hint) DO UPDATE
           SET public_key = EXCLUDED.public_key,
               registered_at = now(),
               expires_at = EXCLUDED.expires_at`,
        [hint, pk],
      );
    }
    console.log('Seeded 4 deterministic directory entries.');
  } finally {
    await db.close();
  }
}

if (import.meta.url === `file://${process.argv[1]}`) {
  seed().catch((err) => {
    console.error(err);
    process.exit(1);
  });
}
