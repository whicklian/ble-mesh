import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import request from 'supertest';
import { describe, expect, it } from 'vitest';
import { createApp } from '../../src/app.js';
import { loadEnv } from '../../src/config/env.js';
import { StructuredLogger, type LogRecord } from '../../src/infra/logger.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, '../../..');

describe('Backend HTTP Integration, Zero-Knowledge Logging, and Rate Limiting', () => {
  it('registers & resolves hints, validates packets, enforces encrypted-only relay bridge, and never logs plaintext', async () => {
    const logRecords: LogRecord[] = [];
    const logger = new StructuredLogger('debug', (r) => logRecords.push(r));
    const env = loadEnv({ NODE_ENV: 'test', RATE_LIMIT_MAX_REQUESTS: '100' });
    const { app } = createApp({ env, logger });

    const vectors = JSON.parse(
      fs.readFileSync(path.join(repoRoot, 'packages/crypto-test-vectors/vectors.json'), 'utf8'),
    );
    const v0 = vectors.vectors[0];
    const dmFixture = JSON.parse(
      fs.readFileSync(path.join(repoRoot, 'packages/protocol/fixtures/sample-dm.json'), 'utf8'),
    );
    const bcFixture = JSON.parse(
      fs.readFileSync(path.join(repoRoot, 'packages/protocol/fixtures/sample-broadcast.json'), 'utf8'),
    );

    const healthRes = await request(app).get('/health');
    expect(healthRes.status).toBe(200);
    expect(healthRes.body.status).toBe('ok');

    const regRes = await request(app).post('/v1/directory').send({
      publicKey: v0.recipient.x25519PublicKeyHex,
      hint: v0.recipient.hintHex,
    });
    expect(regRes.status).toBe(201);
    expect(regRes.body.hint).toBe(v0.recipient.hintHex);

    const lookupRes = await request(app).get(`/v1/directory/${v0.recipient.hintHex}`);
    expect(lookupRes.status).toBe(200);
    expect(lookupRes.body.publicKeyHex).toBe(v0.recipient.x25519PublicKeyHex);

    const valRes = await request(app)
      .post('/v1/packets/validate')
      .send({ wireBase64: dmFixture.wireBase64 });
    expect(valRes.status).toBe(200);
    expect(valRes.body.valid).toBe(true);
    expect(valRes.body.header.recipientHintHex).toBe(v0.recipient.hintHex);

    // Relay bridge accepts encrypted DM.
    const relayAccept = await request(app)
      .post('/v1/packets/relay')
      .send({ wireBase64: dmFixture.wireBase64 });
    expect(relayAccept.status).toBe(202);
    expect(relayAccept.body.accepted).toBe(true);

    const pullRes = await request(app).get(`/v1/packets/relay?hint=${v0.recipient.hintHex}`);
    expect(pullRes.status).toBe(200);
    expect(pullRes.body.count).toBe(1);

    // Relay bridge rejects unencrypted broadcast packets.
    const relayReject = await request(app)
      .post('/v1/packets/relay')
      .send({ wireBase64: bcFixture.wireBase64 });
    expect(relayReject.status).toBe(400);

    // Validate plaintext broadcast structurally, then verify zero plaintext ever appeared in logs.
    const valBc = await request(app)
      .post('/v1/packets/validate')
      .send({ wireBase64: bcFixture.wireBase64 });
    expect(valBc.status).toBe(200);

    const serializedLogs = JSON.stringify(logRecords);
    expect(serializedLogs).not.toContain(bcFixture.plaintextUtf8);
    expect(serializedLogs).not.toContain(v0.plaintextUtf8);
  });

  it('enforces per-client rate limiting with X-RateLimit headers and 429 status', async () => {
    const env = loadEnv({ NODE_ENV: 'test', RATE_LIMIT_WINDOW_MS: '60000', RATE_LIMIT_MAX_REQUESTS: '3' });
    const { app } = createApp({ env });

    for (let i = 0; i < 3; i++) {
      const r = await request(app).get('/v1/directory/stats');
      expect(r.status).toBe(200);
      expect(r.headers['x-ratelimit-limit']).toBe('3');
    }

    const blocked = await request(app).get('/v1/directory/stats');
    expect(blocked.status).toBe(429);
    expect(blocked.body.error.code).toBe('RATE_LIMIT_EXCEEDED');
    expect(Number(blocked.headers['retry-after'])).toBeGreaterThanOrEqual(1);
  });
});
