import type { NextFunction, Request, Response } from 'express';
import { RateLimitError } from '../shared/errors.js';

interface Bucket {
  count: number;
  resetAtMs: number;
}

export interface RateLimiterOptions {
  windowMs: number;
  maxRequests: number;
  keyExtractor?: (req: Request) => string;
}

export function createRateLimiter(options: RateLimiterOptions) {
  const buckets = new Map<string, Bucket>();
  const keyExtractor =
    options.keyExtractor ??
    ((req: Request) => req.ip || req.socket.remoteAddress || 'unknown');

  return function rateLimitMiddleware(req: Request, res: Response, next: NextFunction): void {
    const now = Date.now();
    const key = keyExtractor(req);

    // Opportunistic prune to keep map bounded under high-cardinality traffic.
    if (buckets.size > 4096) {
      for (const [k, b] of buckets.entries()) {
        if (b.resetAtMs <= now) buckets.delete(k);
      }
    }

    let bucket = buckets.get(key);
    if (!bucket || bucket.resetAtMs <= now) {
      bucket = { count: 0, resetAtMs: now + options.windowMs };
      buckets.set(key, bucket);
    }

    bucket.count += 1;
    const remaining = Math.max(0, options.maxRequests - bucket.count);
    const resetSec = Math.ceil((bucket.resetAtMs - now) / 1000);

    res.setHeader('X-RateLimit-Limit', String(options.maxRequests));
    res.setHeader('X-RateLimit-Remaining', String(remaining));
    res.setHeader('X-RateLimit-Reset', String(Math.max(1, resetSec)));

    if (bucket.count > options.maxRequests) {
      res.setHeader('Retry-After', String(Math.max(1, resetSec)));
      next(new RateLimitError(Math.max(1, resetSec)));
      return;
    }

    next();
  };
}
