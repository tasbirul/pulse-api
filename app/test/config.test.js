import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadConfig } from '../src/config.js';

test('uses safe defaults when nothing is set', () => {
  assert.deepEqual(loadConfig({}), {
    port: 8080,
    logLevel: 'info',
    appEnv: 'development',
    enableDebugRoutes: false,
  });
});

test('reads values from the environment', () => {
  const config = loadConfig({ PORT: '3000', LOG_LEVEL: 'debug', APP_ENV: 'staging' });
  assert.equal(config.port, 3000);
  assert.equal(config.logLevel, 'debug');
  assert.equal(config.appEnv, 'staging');
});

test('rejects a bad port or log level', () => {
  assert.throws(() => loadConfig({ PORT: 'abc' }), /PORT/);
  assert.throws(() => loadConfig({ PORT: '70000' }), /PORT/);
  assert.throws(() => loadConfig({ LOG_LEVEL: 'loud' }), /LOG_LEVEL/);
});
