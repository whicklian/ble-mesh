import type { NextFunction, Request, Response } from 'express';
import { StructuredLogger } from '../infra/logger.js';
import { LatencyTracker } from '../shared/types.js';

export function createRequestLogger(
  logger: StructuredLogger,
  latencyTracker: LatencyTracker,
) {
  return function requestLoggerMiddleware(req: Request, res: Response, next: NextFunction): void {
    const startNs = process.hrtime.bigint();
    res.on('finish', () => {
      const elapsedMs = Number(process.hrtime.bigint() - startNs) / 1_000_000;
      latencyTracker.record(elapsedMs);
      logger.info('http_request', {
        method: req.method,
        path: req.path,
        status: res.statusCode,
        durationMs: Number(elapsedMs.toFixed(3)),
      });
    });
    next();
  };
}
