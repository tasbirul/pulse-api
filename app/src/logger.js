import pino from 'pino';

// JSON lines on stdout. "destination" is only passed by tests, to capture output.
export function createLogger({ logLevel, appEnv }, destination) {
  return pino(
    {
      level: logLevel,
      base: { service: 'pulse-api', env: appEnv },
      timestamp: pino.stdTimeFunctions.isoTime,
      // Write "level":"info" instead of pino's number, so log queries are readable.
      formatters: { level: (label) => ({ level: label }) },
    },
    destination,
  );
}
