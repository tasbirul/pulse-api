import assert from 'node:assert/strict';
import { test } from 'node:test';
import { startApp } from './helpers.js';

test('a request is logged as JSON without its query string', async (t) => {
  const app = await startApp({ APP_ENV: 'staging' });
  t.after(() => app.close());

  await (await fetch(`${app.url}/?token=secret`)).json();

  const line = app.logs.find((entry) => entry.msg === 'request completed');
  assert.equal(line.level, 'info');
  assert.equal(line.env, 'staging');
  assert.equal(line.path, '/');
  assert.equal(line.status, 200);
  assert.ok(!JSON.stringify(app.logs).includes('secret'));
});

test('health checks are not logged at the default level', async (t) => {
  const app = await startApp();
  t.after(() => app.close());

  await (await fetch(`${app.url}/health`)).json();

  assert.deepEqual(app.logs, []);
});

test('a server error is logged with its cause', async (t) => {
  const app = await startApp({ ENABLE_DEBUG_ROUTES: 'true' });
  t.after(() => app.close());

  await (await fetch(`${app.url}/debug/error`)).json();

  const line = app.logs.find((entry) => entry.msg === 'request failed');
  assert.equal(line.level, 'error');
  assert.match(line.err.message, /Deliberate error/);
});
