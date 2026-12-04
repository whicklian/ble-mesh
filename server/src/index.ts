import { createApp } from './app.js';
import { loadEnv } from './config/env.js';
import { DatabaseClient } from './infra/db/client.js';
import { StructuredLogger } from './infra/logger.js';

async function main() {
  const env = loadEnv();
  const logger = new StructuredLogger(env.LOG_LEVEL);

  let dbClient: DatabaseClient | undefined;
  if (env.DATABASE_URL) {
    dbClient = new DatabaseClient(env.DATABASE_URL);
    await dbClient.runMigrations();
    logger.info('postgres_connected_and_migrated');
  } else {
    logger.warn('starting_without_postgres_using_memory_directory');
  }

  const { app } = createApp({ env, dbClient, logger });

  const server = app.listen(env.PORT, env.HOST, () => {
    logger.info('server_listening', { host: env.HOST, port: env.PORT });
  });

  const shutdown = async () => {
    logger.info('shutting_down');
    server.close(async () => {
      if (dbClient) await dbClient.close();
      process.exit(0);
    });
  };

  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
}

main().catch((err) => {
  console.error('Fatal server startup error:', err);
  process.exit(1);
});
