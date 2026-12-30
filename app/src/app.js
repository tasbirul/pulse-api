import express from 'express';
import pkg from '../package.json' with { type: 'json' };

export function createApp({ config }) {
  const app = express();
  app.disable('x-powered-by');

  app.get('/', (req, res) => {
    res.json({
      message: 'Hello from DevOps Task!',
      status: 'running',
      version: pkg.version,
    });
  });

  app.get('/health', (req, res) => {
    res.json({ status: 'ok' });
  });

  // Off by default. It exists to produce real 5xx errors for the monitoring demo.
  if (config.enableDebugRoutes) {
    app.get('/debug/error', () => {
      throw new Error('Deliberate error from /debug/error');
    });
  }

  app.use((req, res) => {
    res.status(404).json({ error: 'Not found' });
  });

  // Express knows this is an error handler because it takes four arguments.
  app.use((err, req, res, next) => {
    if (res.headersSent) {
      next(err);
      return;
    }
    // Never send the error message or stack to the caller.
    res.status(err.status || 500).json({ error: 'Request failed' });
  });

  return app;
}
