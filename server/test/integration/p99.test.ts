import fs from 'node:fs';
import type { AddressInfo } from 'node:net';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { x25519 } from '@noble/curves/ed25519.js';
import { sha256 } from '@noble/hashes/sha2.js';
import { describe, expect, it } from 'vitest';
import { createApp } from '../../src/app.js';
import { loadEnv } from '../../src/config/env.js';
import { percentile } from '../../src/shared/types.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, '../../..');

describe('Server P99 Latency SLA Benchmarks', () => {
  it('maintains p99 < 10ms server-side (< 60ms client e2e) across directory register/lookup, packet validation, and health endpoints under concurrent load', async () => {
    const env = loadEnv({
      NODE_ENV: 'test',
      RATE_LIMIT_MAX_REQUESTS: '100000',
      LOG_LEVEL: 'error',
    });
    const { app } = createApp({ env });

    const server = await new Promise<ReturnType<typeof app.listen>>((resolve) => {
      const s = app.listen(0, '127.0.0.1', () => resolve(s));
    });

    try {
      const addr = server.address() as AddressInfo;
      const baseUrl = `http://127.0.0.1:${addr.port}`;

      const dmFixture = JSON.parse(
        fs.readFileSync(path.join(repoRoot, 'packages/protocol/fixtures/sample-dm.json'), 'utf8'),
      );

      // Prepare 40 keypairs for directory writes & reads
      const entries = Array.from({ length: 40 }, (_, i) => {
        const sk = new Uint8Array(32).fill((i + 1) & 0xff);
        sk[0] = i;
        const pk = Buffer.from(x25519.getPublicKey(sk));
        const hint = Buffer.from(sha256(pk).slice(0, 4)).toString('hex');
        return { pkHex: pk.toString('hex'), hint };
      });

      // Warmup HTTP keep-alive pool and route/Zod schemas across concurrent connections
      await Promise.all([
        ...Array.from({ length: 16 }, () => fetch(`${baseUrl}/health`)),
        fetch(`${baseUrl}/v1/directory/00000000`),
        fetch(`${baseUrl}/v1/packets/validate`, {
          method: 'POST',
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({ wireBase64: dmFixture.wireBase64 }),
        }),
      ]);

      const durationsMs: number[] = [];

      // Burst 1: 40 directory registrations (concurrency 8)
      for (let i = 0; i < entries.length; i += 8) {
        const batch = entries.slice(i, i + 8).map(async (entry) => {
          const start = performance.now();
          const res = await fetch(`${baseUrl}/v1/directory`, {
            method: 'POST',
            headers: { 'content-type': 'application/json' },
            body: JSON.stringify({ publicKey: entry.pkHex, hint: entry.hint }),
          });
          durationsMs.push(performance.now() - start);
          expect(res.status).toBe(201);
        });
        await Promise.all(batch);
      }

      // Burst 2: 200 concurrent directory lookups + packet validations (concurrency 16)
      const totalMixed = 200;
      for (let i = 0; i < totalMixed; i += 16) {
        const batch: Array<Promise<void>> = [];
        for (let j = 0; j < 16 && i + j < totalMixed; j++) {
          const idx = i + j;
          const entry = entries[idx % entries.length];
          batch.push(
            (async () => {
              const start = performance.now();
              const res =
                idx % 2 === 0
                  ? await fetch(`${baseUrl}/v1/directory/${entry.hint}`)
                  : await fetch(`${baseUrl}/v1/packets/validate`, {
                      method: 'POST',
                      headers: { 'content-type': 'application/json' },
                      body: JSON.stringify({ wireBase64: dmFixture.wireBase64 }),
                    });
              durationsMs.push(performance.now() - start);
              expect(res.status).toBe(200);
            })(),
          );
        }
        await Promise.all(batch);
      }

      // Burst 3: Check /health reported metrics
      const healthRes = await fetch(`${baseUrl}/health`);
      expect(healthRes.status).toBe(200);
      const healthBody = (await healthRes.json()) as {
        metrics: { p50Ms: number; p95Ms: number; p99Ms: number };
      };

      const sorted = [...durationsMs].sort((a, b) => a - b);
      const clientP50 = percentile(sorted, 50);
      const clientP95 = percentile(sorted, 95);
      const clientP99 = percentile(sorted, 99);

      console.info(
        `Server 240-req load test -> client(ms): p50=${clientP50}, p95=${clientP95}, p99=${clientP99} | server(ms): p50=${healthBody.metrics.p50Ms}, p95=${healthBody.metrics.p95Ms}, p99=${healthBody.metrics.p99Ms}`,
      );

      expect(clientP99).toBeLessThan(60);
      expect(healthBody.metrics.p99Ms).toBeLessThan(10);
    } finally {
      await new Promise<void>((resolve, reject) => {
        server.close((err) => (err ? reject(err) : resolve()));
      });
    }
  });
});
