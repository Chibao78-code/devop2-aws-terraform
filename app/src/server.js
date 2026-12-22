'use strict';

// Creates and starts the HTTP server and returns it with its shutdown
// function. app/server.js calls this when it runs as the main program; the
// tests call it in the same process.

const http = require('node:http');

const { readInstanceMetadata } = require('./imds');
const { createHandler } = require('./handler');
const { writeLog } = require('./log');

// The load balancer closes idle connections after 60 seconds (Task 6). The
// app keeps them 5 seconds longer, so the load balancer never sends a
// request on a connection that the app has just closed (that gives HTTP 502).
const KEEP_ALIVE_TIMEOUT_MS = 65_000;
// Longer than the keep-alive timeout (decision D-06), so the limit on
// receiving request headers can never end a connection earlier than the
// keep-alive timeout allows. It stays below requestTimeout (default 300 s).
const HEADERS_TIMEOUT_MS = 66_000;
// systemd waits 90 seconds by default before it kills a stopping service;
// the app gives up on slow requests well before that.
const SHUTDOWN_TIMEOUT_MS = 10_000;

function listen(server, port, host) {
  return new Promise((resolve, reject) => {
    const onError = (err) => reject(err);
    server.once('error', onError);
    server.listen(port, host, () => {
      server.removeListener('error', onError);
      resolve();
    });
  });
}

async function startServer({
  port = 3000,
  host,
  version = 'unknown',
  imdsEndpoint = 'http://169.254.169.254',
  metadataTimeoutMs = 2000,
  keepAliveTimeoutMs = KEEP_ALIVE_TIMEOUT_MS,
  headersTimeoutMs = HEADERS_TIMEOUT_MS,
  shutdownTimeoutMs = SHUTDOWN_TIMEOUT_MS,
  createHandler: makeHandler = createHandler,
  log = writeLog,
} = {}) {
  // Read once, before the server accepts requests.
  const metadata = await readInstanceMetadata({ endpoint: imdsEndpoint, timeoutMs: metadataTimeoutMs });

  let closing = false;
  const handler = makeHandler({ metadata, version, isClosing: () => closing });

  const server = http.createServer(
    { keepAliveTimeout: keepAliveTimeoutMs, headersTimeout: headersTimeoutMs },
    handler,
  );

  await listen(server, port, host);
  const actualPort = server.address().port;

  const started = {
    event: 'started',
    port: actualPort,
    version,
    instanceId: metadata.instanceId,
    availabilityZone: metadata.availabilityZone,
  };
  if (metadata.error) {
    started.metadataError = metadata.error;
  }
  log(started);

  let shutdownPromise;

  // Stops accepting connections, closes idle keep-alive connections, lets
  // the requests in progress finish, and resolves with { forced: false }
  // once the server has closed. After shutdownTimeoutMs it closes every
  // connection that is still open and resolves with { forced: true }.
  function shutdown() {
    if (!shutdownPromise) {
      shutdownPromise = new Promise((resolve) => {
        closing = true;
        let forced = false;
        const deadline = setTimeout(() => {
          forced = true;
          server.closeAllConnections();
        }, shutdownTimeoutMs);

        server.close(() => {
          clearTimeout(deadline);
          log({ event: 'stopped', forced });
          resolve({ forced });
        });
        // Since Node.js 19, server.close() closes idle connections itself.
        // The docs recommend this extra call after close() anyway, to catch a
        // connection that became idle in between.
        server.closeIdleConnections();
      });
    }
    return shutdownPromise;
  }

  return { server, port: actualPort, metadata, shutdown };
}

module.exports = {
  startServer,
  KEEP_ALIVE_TIMEOUT_MS,
  HEADERS_TIMEOUT_MS,
  SHUTDOWN_TIMEOUT_MS,
};
