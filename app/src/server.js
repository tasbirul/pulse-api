import { createApp } from './app.js';
import { loadConfig } from './config.js';
import { createLogger } from './logger.js';
import { shutdown } from './shutdown.js';

const config = loadConfig();
const logger = createLogger(config);
const app = createApp({ config, logger });

const server = app.listen(config.port, (error) => {
  if (error) {
    logger.fatal({ err: error }, 'server failed to start');
    process.exit(1);
  }
  logger.info({ port: config.port }, 'server started');
});

// Docker and Kubernetes send SIGTERM to stop a container. Ctrl+C sends SIGINT.
for (const signal of ['SIGTERM', 'SIGINT']) {
  process.once(signal, async () => {
    logger.info({ signal }, 'shutting down');
    const finished = await shutdown(server);
    logger.info({ finished }, 'server stopped');
    process.exit(finished ? 0 : 1);
  });
}
