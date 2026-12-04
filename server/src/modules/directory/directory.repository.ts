import pg from 'pg';

export interface DirectoryRecord {
  hint: Buffer;
  publicKey: Buffer;
  registeredAt: Date;
  expiresAt: Date | null;
}

export interface DirectoryRepository {
  upsert(record: { hint: Buffer; publicKey: Buffer; expiresAt: Date | null }): Promise<DirectoryRecord>;
  findByHint(hint: Buffer): Promise<DirectoryRecord | null>;
  pruneExpired(now?: Date): Promise<number>;
  countActive(now?: Date): Promise<number>;
}

export class PostgresDirectoryRepository implements DirectoryRepository {
  private readonly pool: pg.Pool;

  constructor(pool: pg.Pool) {
    this.pool = pool;
  }

  async upsert(record: {
    hint: Buffer;
    publicKey: Buffer;
    expiresAt: Date | null;
  }): Promise<DirectoryRecord> {
    const res = await this.pool.query<{
      hint: Buffer;
      public_key: Buffer;
      registered_at: Date;
      expires_at: Date | null;
    }>(
      `INSERT INTO directory (hint, public_key, registered_at, expires_at)
       VALUES ($1, $2, now(), $3)
       ON CONFLICT (hint) DO UPDATE
         SET public_key = EXCLUDED.public_key,
             registered_at = now(),
             expires_at = EXCLUDED.expires_at
       RETURNING hint, public_key, registered_at, expires_at`,
      [record.hint, record.publicKey, record.expiresAt],
    );
    const row = res.rows[0];
    return {
      hint: row.hint,
      publicKey: row.public_key,
      registeredAt: row.registered_at,
      expiresAt: row.expires_at,
    };
  }

  async findByHint(hint: Buffer): Promise<DirectoryRecord | null> {
    const res = await this.pool.query<{
      hint: Buffer;
      public_key: Buffer;
      registered_at: Date;
      expires_at: Date | null;
    }>(
      `SELECT hint, public_key, registered_at, expires_at
       FROM directory
       WHERE hint = $1
         AND (expires_at IS NULL OR expires_at > now())
       LIMIT 1`,
      [hint],
    );
    if (res.rowCount === 0) return null;
    const row = res.rows[0];
    return {
      hint: row.hint,
      publicKey: row.public_key,
      registeredAt: row.registered_at,
      expiresAt: row.expires_at,
    };
  }

  async pruneExpired(): Promise<number> {
    const res = await this.pool.query(
      'DELETE FROM directory WHERE expires_at IS NOT NULL AND expires_at <= now()',
    );
    return res.rowCount ?? 0;
  }

  async countActive(): Promise<number> {
    const res = await this.pool.query<{ count: string }>(
      'SELECT COUNT(*)::text AS count FROM directory WHERE expires_at IS NULL OR expires_at > now()',
    );
    return Number(res.rows[0]?.count ?? '0');
  }
}

export class InMemoryDirectoryRepository implements DirectoryRepository {
  private readonly records = new Map<string, DirectoryRecord>();

  async upsert(record: {
    hint: Buffer;
    publicKey: Buffer;
    expiresAt: Date | null;
  }): Promise<DirectoryRecord> {
    const entry: DirectoryRecord = {
      hint: Buffer.from(record.hint),
      publicKey: Buffer.from(record.publicKey),
      registeredAt: new Date(),
      expiresAt: record.expiresAt,
    };
    this.records.set(entry.hint.toString('hex'), entry);
    return entry;
  }

  async findByHint(hint: Buffer): Promise<DirectoryRecord | null> {
    const entry = this.records.get(hint.toString('hex'));
    if (!entry) return null;
    if (entry.expiresAt && entry.expiresAt.getTime() <= Date.now()) {
      this.records.delete(hint.toString('hex'));
      return null;
    }
    return entry;
  }

  async pruneExpired(now = new Date()): Promise<number> {
    let removed = 0;
    const nowMs = now.getTime();
    for (const [k, v] of this.records.entries()) {
      if (v.expiresAt && v.expiresAt.getTime() <= nowMs) {
        this.records.delete(k);
        removed++;
      }
    }
    return removed;
  }

  async countActive(now = new Date()): Promise<number> {
    await this.pruneExpired(now);
    return this.records.size;
  }
}
