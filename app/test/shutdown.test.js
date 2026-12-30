import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import http from 'node:http';
import { test } from 'node:test';
import { setTimeout as sleep } from 'node:timers/promises';
import { shutdown } from '../src/shutdown.js';

// A server whose every request takes "delayMs", with one request already in flight.
async function serverWithOpenRequest(delayMs) {
  const server = http.createServer((req, res) => setTimeout(() => res.end('done'), delayMs));
  server.listen(0);
  await once(server, 'listening');

  const arrived = once(server, 'request');
  const response = fetch(`http://127.0.0.1:${server.address().port}`).then((res) => res.text());
  await arrived;
  return { server, response };
}

test('an open request finishes before shutdown completes', async () => {
  const { server, response } = await serverWithOpenRequest(300);

  const start = Date.now();
  const finished = await shutdown(server);

  assert.equal(await response, 'done');
  assert.equal(finished, true);
  // Without the idle sweep this takes over 5 seconds.
  assert.ok(Date.now() - start < 2000);
});

test('a request that outlasts the time limit is cut off', async () => {
  const { server, response } = await serverWithOpenRequest(1000);
  const failed = assert.rejects(response);

  assert.equal(await shutdown(server, { timeoutMs: 100 }), false);
  await failed;
  server.closeAllConnections();
});

test('the real process exits cleanly on SIGTERM', { timeout: 10_000 }, async (t) => {
  const child = spawn(process.execPath, ['src/server.js'], {
    env: { ...process.env, PORT: '18080' },
  });
  t.after(() => child.kill('SIGKILL'));

  let output = '';
  child.stdout.on('data', (chunk) => (output += chunk));
  child.stderr.on('data', (chunk) => (output += chunk));
  while (!output.includes('server started')) {
    // Without this check, a server that crashes at startup leaves the loop running forever.
    const running = child.exitCode === null && child.signalCode === null;
    assert.ok(running, `server stopped before it started:\n${output}`);
    await sleep(20);
  }

  child.kill('SIGTERM');
  const [code] = await once(child, 'exit');

  assert.equal(code, 0);
  assert.match(output, /server stopped/);
});
