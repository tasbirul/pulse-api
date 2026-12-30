import assert from 'node:assert/strict';
import { test } from 'node:test';
import { startApp } from './helpers.js';

async function get(url) {
  const res = await fetch(url);
  return { res, body: await res.text() };
}

test('/metrics counts requests, errors and latency by route', async (t) => {
  const app = await startApp({ ENABLE_DEBUG_ROUTES: 'true' });
  t.after(() => app.close());

  await get(`${app.url}/`);
  await get(`${app.url}/debug/error`);
  const { res, body } = await get(`${app.url}/metrics`);

  assert.equal(res.status, 200);
  assert.match(res.headers.get('content-type'), /^text\/plain/);
  assert.match(body, /http_requests_total\{method="GET",route="\/",status_code="200"\} 1/);
  assert.match(body, /http_errors_total\{method="GET",route="\/debug\/error",status_code="500"\} 1/);
  assert.match(body, /http_request_duration_seconds_bucket\{.*route="\/".*\}/);
  // A successful request must not count as an error.
  assert.doesNotMatch(body, /http_errors_total\{[^}]*route="\/"/);
});

test('unknown URLs share one label instead of creating a series each', async (t) => {
  const app = await startApp();
  t.after(() => app.close());

  await get(`${app.url}/random-1`);
  await get(`${app.url}/random-2`);
  const { body } = await get(`${app.url}/metrics`);

  assert.match(body, /http_requests_total\{method="GET",route="unmatched",status_code="404"\} 2/);
  assert.doesNotMatch(body, /random-/);
});
