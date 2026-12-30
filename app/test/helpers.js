import { createApp } from '../src/app.js';
import { loadConfig } from '../src/config.js';

// Start the app on a free port and return its URL and a way to stop it.
export async function startApp(env = {}) {
  const app = createApp({ config: loadConfig(env) });
  const server = app.listen(0);
  await new Promise((resolve) => server.once('listening', resolve));

  return {
    url: `http://127.0.0.1:${server.address().port}`,
    close: () => new Promise((resolve) => server.close(resolve)),
  };
}
