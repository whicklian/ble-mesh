import express, { type Express } from 'express';
import { SERVER_CONSTANTS } from './config/constants.js';
import { loadEnv, type ServerEnv } from './config/env.js';
import type { DatabaseClient } from './infra/db/client.js';
import { StructuredLogger } from './infra/logger.js';
import { createErrorHandler } from './middleware/error-handler.js';
import { createRateLimiter, type RateLimiterOptions } from './middleware/rate-limit.js';
import { createRequestLogger } from './middleware/request-logger.js';
import { DirectoryController } from './modules/directory/directory.controller.js';
import {
  InMemoryDirectoryRepository,
  PostgresDirectoryRepository,
  type DirectoryRepository,
} from './modules/directory/directory.repository.js';
import { createDirectoryRouter } from './modules/directory/directory.routes.js';
import { DirectoryService } from './modules/directory/directory.service.js';
import { createHealthRouter } from './modules/health/health.routes.js';
import { PacketController } from './modules/packets/packet.controller.js';
import { createPacketRouter } from './modules/packets/packet.routes.js';
import { PacketService } from './modules/packets/packet.service.js';
import { LatencyTracker } from './shared/types.js';

export interface CreateAppOptions {
  env?: ServerEnv;
  dbClient?: DatabaseClient;
  directoryRepository?: DirectoryRepository;
  logger?: StructuredLogger;
  rateLimit?: Partial<RateLimiterOptions>;
}

export function createApp(options: CreateAppOptions = {}): {
  app: Express;
  latencyTracker: LatencyTracker;
  logger: StructuredLogger;
} {
  const env = options.env ?? loadEnv();
  const logger = options.logger ?? new StructuredLogger(env.LOG_LEVEL);
  const latencyTracker = new LatencyTracker(SERVER_CONSTANTS.LATENCY_SAMPLE_WINDOW);

  const app = express();
  app.disable('x-powered-by');
  app.use(express.json({ limit: SERVER_CONSTANTS.MAX_JSON_BODY_BYTES }));

  // Lightweight CORS headers so Flutter Web/desktop or local tools can query health/directory.
  app.use((req, res, next) => {
    res.setHeader('Access-Control-Allow-Origin', env.CORS_ORIGIN);
    res.setHeader('Access-Control-Allow-Methods', 'GET,POST,OPTIONS');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type,Authorization');
    if (req.method === 'OPTIONS') {
      res.status(204).end();
      return;
    }
    next();
  });

  app.use(createRequestLogger(logger, latencyTracker));

  const healthRouter = createHealthRouter({
    dbClient: options.dbClient,
    latencyTracker,
  });
  app.use('/health', healthRouter);
  app.use(`${SERVER_CONSTANTS.API_PREFIX}/health`, healthRouter);

  const apiLimiter = createRateLimiter({
    windowMs: options.rateLimit?.windowMs ?? env.RATE_LIMIT_WINDOW_MS,
    maxRequests: options.rateLimit?.maxRequests ?? env.RATE_LIMIT_MAX_REQUESTS,
    keyExtractor: options.rateLimit?.keyExtractor,
  });

  const directoryRepo =
    options.directoryRepository ??
    (options.dbClient
      ? new PostgresDirectoryRepository(options.dbClient.pool)
      : new InMemoryDirectoryRepository());
  const directoryService = new DirectoryService(directoryRepo, env.DIRECTORY_DEFAULT_TTL_DAYS);
  const directoryController = new DirectoryController(directoryService);
  app.use(
    `${SERVER_CONSTANTS.API_PREFIX}/directory`,
    apiLimiter,
    createDirectoryRouter(directoryController),
  );

  const packetService = new PacketService();
  const packetController = new PacketController(packetService);
  app.use(
    `${SERVER_CONSTANTS.API_PREFIX}/packets`,
    apiLimiter,
    createPacketRouter(packetController),
  );

  app.use((_req, res) => {
    res.status(404).json({
      error: { code: 'NOT_FOUND', message: 'Route not found' },
    });
  });

  app.use(createErrorHandler(logger));

  return { app, latencyTracker, logger };
}
