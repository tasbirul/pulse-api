// Stop taking new connections, let open requests finish, then resolve.
// Resolves true if everything finished, false if the time limit cut requests off.
export function shutdown(server, { timeoutMs = 10_000 } = {}) {
  return new Promise((resolve) => {
    let finished = true;

    // server.close() waits for every connection to end. A kept-alive connection stays
    // open for seconds after its request is done, so close each one once it is idle.
    const sweep = setInterval(() => server.closeIdleConnections(), 100);
    const deadline = setTimeout(() => {
      finished = false;
      server.closeAllConnections();
    }, timeoutMs);

    server.close(() => {
      clearInterval(sweep);
      clearTimeout(deadline);
      resolve(finished);
    });
  });
}
