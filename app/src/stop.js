'use strict';

// What the app does on SIGTERM (systemd stop and restart) and SIGINT
// (Ctrl+C): run the shutdown of src/server.js and exit when it ends.
//
// The shutdown has its own deadline (SHUTDOWN_TIMEOUT_MS), after which it
// closes every connection, and it normally ends right after that. This file
// adds a second timer as a last guard: if the shutdown still has not ended a
// few seconds after its deadline, the app closes every connection again and
// exits anyway. The process therefore always exits well before systemd sends
// SIGKILL (90 seconds after SIGTERM by default).

const { SHUTDOWN_TIMEOUT_MS } = require('./server');
const { writeLog } = require('./log');

const FORCE_EXIT_AFTER_MS = SHUTDOWN_TIMEOUT_MS + 5_000;

// Returns the fallback timer, so a test can inspect it.
function stopApp({
  app,
  signal,
  exit = (code) => process.exit(code),
  log = writeLog,
  forceExitAfterMs = FORCE_EXIT_AFTER_MS,
}) {
  log({ event: 'stopping', signal });

  let exited = false;
  let fallback;
  const exitOnce = (code) => {
    if (exited) return;
    exited = true;
    clearTimeout(fallback);
    exit(code);
  };

  fallback = setTimeout(() => {
    app.server.closeAllConnections();
    log({ event: 'stopped', forced: true, fallback: true });
    exitOnce(0);
  }, forceExitAfterMs);
  // The timer alone must not keep the process running.
  fallback.unref();

  // Exit code 0 also when the deadline forced the remaining connections
  // closed: the stop itself worked, and the "stopped" log line records
  // forced: true.
  app.shutdown().then(() => exitOnce(0));

  return fallback;
}

module.exports = { stopApp, FORCE_EXIT_AFTER_MS };
