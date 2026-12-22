'use strict';

// Entry point: node server.js
// Reads PORT, APP_VERSION and IMDS_ENDPOINT, reads the instance metadata
// once, listens on every interface, and shuts down cleanly on SIGTERM (what
// systemd sends on stop and restart) and SIGINT (Ctrl+C).

const { loadConfig } = require('./src/config');
const { startServer } = require('./src/server');
const { stopApp } = require('./src/stop');
const { writeLog } = require('./src/log');

async function main() {
  const config = loadConfig(process.env);
  const app = await startServer({
    port: config.port,
    version: config.version,
    imdsEndpoint: config.imdsEndpoint,
  });

  // stopApp runs the same shutdown function that the tests call, and exits
  // when it ends, or at the latest a few seconds after its deadline.
  process.once('SIGTERM', () => stopApp({ app, signal: 'SIGTERM' }));
  process.once('SIGINT', () => stopApp({ app, signal: 'SIGINT' }));

  return app;
}

if (require.main === module) {
  main().catch((err) => {
    writeLog({ event: 'failed', error: err.message });
    process.exit(1);
  });
}

module.exports = { main, startServer };
