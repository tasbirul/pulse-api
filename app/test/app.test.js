import assert from 'node:assert/strict';
import { after, before, describe, test } from 'node:test';
import pkg from '../package.json' with { type: 'json' };
import { startApp } from './helpers.js';

describe('endpoints', () => {
  let app;
  before(async () => {
    app = await startApp();
  });
  after(() => app.close());

  test('GET / returns exactly the three agreed fields', async () => {
    const res = await fetch(`${app.url}/`);
    assert.equal(res.status, 200);
    assert.deepEqual(await res.json(), {
      message: 'Hello from DevOps Task!',
      status: 'running',
      version: pkg.version,
    });
  });

  test('GET /health returns 200', async () => {
    const res = await fetch(`${app.url}/health`);
    assert.equal(res.status, 200);
    assert.deepEqual(await res.json(), { status: 'ok' });
  });

  test('an unknown URL returns 404', async () => {
    const res = await fetch(`${app.url}/nope`);
    assert.equal(res.status, 404);
  });

  test('the debug error route does not exist by default', async () => {
    const res = await fetch(`${app.url}/debug/error`);
    assert.equal(res.status, 404);
  });
});

test('the debug error route returns 500 without leaking details when enabled', async (t) => {
  const app = await startApp({ ENABLE_DEBUG_ROUTES: 'true' });
  t.after(() => app.close());

  const res = await fetch(`${app.url}/debug/error`);
  assert.equal(res.status, 500);
  assert.deepEqual(await res.json(), { error: 'Request failed' });
});
