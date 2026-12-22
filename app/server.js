'use strict';

// Entry point: node server.js
// Reads PORT, APP_VERSION and IMDS_ENDPOINT, reads the instance metadata
// once, listens on every interface, and shuts down cleanly on SIGTERM (what
// systemd sends on stop and restart) and SIGINT (Ctrl+C).

const { loadConfig } = require('./src/config');
const { startServer } = require('./src/server');
const { writeLog } = require('./src/log');

async function main() {
  const config = loadConfig(process.env);
  const app = await startServer({
    port: config.port,
    version: config.version,
    imdsEndpoint: config.imdsEndpoint,
  });

  const stop = (signal) => {
    writeLog({ event: 'stopping', signal });
    // The same shutdown function that the tests call. Exit code 0 also when
    // the deadline forced the remaining connections closed: the stop itself
    // worked, and the "stopped" log line records forced: true.
    app.shutdown().then(() => process.exit(0));
  };
  process.once('SIGTERM', () => stop('SIGTERM'));
  process.once('SIGINT', () => stop('SIGINT'));

  return app;
}

if (require.main === module) {
  main().catch((err) => {
    writeLog({ event: 'failed', error: err.message });
    process.exit(1);
  });
}

module.exports = { main, startServer };
