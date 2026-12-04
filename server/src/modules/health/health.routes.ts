import { Router } from 'express';
import { SERVER_CONSTANTS } from '../../config/constants.js';
import type { DatabaseClient } from '../../infra/db/client.js';
import type { LatencyTracker } from '../../shared/types.js';

export function createHealthRouter(options: {
  dbClient?: DatabaseClient;
  latencyTracker: LatencyTracker;
  startedAtMs?: number;
}): Router {
  const router = Router();
  const startedAtMs = options.startedAtMs ?? Date.now();

  router.get('/', async (_req, res) => {
    let databaseStatus: 'connected' | 'memory-fallback' | 'degraded' = 'memory-fallback';
    if (options.dbClient) {
      try {
        const ok = await options.dbClient.ping();
        databaseStatus = ok ? 'connected' : 'degraded';
      } catch {
        databaseStatus = 'degraded';
      }
    }

    const statusCode = databaseStatus === 'degraded' ? 503 : 200;
    res.status(statusCode).json({
      status: databaseStatus === 'degraded' ? 'degraded' : 'ok',
      service: SERVER_CONSTANTS.SERVICE_NAME,
      uptimeSec: Number(((Date.now() - startedAtMs) / 1000).toFixed(2)),
      database: databaseStatus,
      metrics: options.latencyTracker.snapshot(),
    });
  });

  return router;
}
