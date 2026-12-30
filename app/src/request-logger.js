// Health checks and metric scrapes arrive every few seconds. Log them only at debug level.
const QUIET_PATHS = ['/health', '/metrics'];

export function requestLogger(logger) {
  return (req, res, next) => {
    const start = process.hrtime.bigint();
    // Only the path: a query string can carry tokens or personal data.
    const { method, path } = req;

    // "close" also fires when the caller gives up before the response is sent.
    res.on('close', () => {
      let level = 'info';
      if (res.statusCode >= 500) level = 'error';
      else if (QUIET_PATHS.includes(path)) level = 'debug';

      logger[level](
        {
          method,
          path,
          status: res.statusCode,
          durationMs: Number(process.hrtime.bigint() - start) / 1e6,
          aborted: !res.writableFinished,
        },
        'request completed',
      );
    });
    next();
  };
}
