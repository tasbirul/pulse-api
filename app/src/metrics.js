import { collectDefaultMetrics, Counter, Histogram, Registry } from '@prometheus-io/client';

export function createMetrics() {
  // A registry per app instance, so tests do not share counters.
  const registry = new Registry();
  // Process memory, CPU and event loop lag.
  collectDefaultMetrics({ register: registry });

  const requests = new Counter({
    name: 'http_requests_total',
    help: 'Number of HTTP requests answered',
    labelNames: ['method', 'route', 'status_code'],
    registers: [registry],
  });
  const errors = new Counter({
    name: 'http_errors_total',
    help: 'Number of HTTP requests answered with a 5xx status',
    labelNames: ['method', 'route', 'status_code'],
    registers: [registry],
  });
  const duration = new Histogram({
    name: 'http_request_duration_seconds',
    help: 'Time taken to answer HTTP requests',
    labelNames: ['method', 'route', 'status_code'],
    buckets: [0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5],
    registers: [registry],
  });

  function middleware(req, res, next) {
    const stopTimer = duration.startTimer();
    res.on('finish', () => {
      const labels = {
        method: req.method,
        // The route pattern, never the raw URL: every new label value is a new time series.
        route: req.route?.path ?? 'unmatched',
        status_code: res.statusCode,
      };
      requests.inc(labels);
      if (res.statusCode >= 500) errors.inc(labels);
      stopTimer(labels);
    });
    next();
  }

  return { registry, middleware };
}
