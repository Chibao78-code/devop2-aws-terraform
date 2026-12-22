'use strict';

// stopApp() is what app/server.js runs on SIGTERM and SIGINT. The tests pass
// their own exit function, so the test process never exits.

const test = require('node:test');
const assert = require('node:assert/strict');

const { stopApp, FORCE_EXIT_AFTER_MS } = require('../src/stop');
const { startServer, SHUTDOWN_TIMEOUT_MS } = require('../src/server');
const { createHandler } = require('../src/handler');
const { startFakeImds, get } = require('./fake-imds');

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// A stand-in for the object that startServer returns.
function fakeApp({ shutdownResult }) {
  const calls = { closeAllConnections: 0, shutdown: 0 };
  return {
    calls,
    server: { closeAllConnections: () => (calls.closeAllConnections += 1) },
    shutdown: () => {
      calls.shutdown += 1;
      return shutdownResult;
    },
  };
}

function recorder() {
  const exits = [];
  const lines = [];
  let resolveExit;
  const exited = new Promise((resolve) => (resolveExit = resolve));
  return {
    exits,
    lines,
    exited,
    exit: (code) => {
      exits.push(code);
      resolveExit(code);
    },
    log: (fields) => lines.push(fields),
  };
}

test('stop: a clean shutdown exits with code 0 once, and the fallback never fires', async () => {
  const app = fakeApp({ shutdownResult: Promise.resolve({ forced: false }) });
  const r = recorder();

  stopApp({ app, signal: 'SIGTERM', exit: r.exit, log: r.log, forceExitAfterMs: 100 });
  assert.equal(await r.exited, 0);
  await sleep(250);

  assert.deepEqual(r.exits, [0]);
  assert.equal(app.calls.shutdown, 1);
  assert.equal(app.calls.closeAllConnections, 0);
  assert.deepEqual(r.lines, [{ event: 'stopping', signal: 'SIGTERM' }]);
});

test('stop: when the shutdown never ends, the fallback closes every connection and exits', async () => {
  const app = fakeApp({ shutdownResult: new Promise(() => {}) });
  const r = recorder();

  const started = Date.now();
  stopApp({ app, signal: 'SIGTERM', exit: r.exit, log: r.log, forceExitAfterMs: 100 });
  assert.equal(await r.exited, 0);
  const elapsedMs = Date.now() - started;

  assert.ok(elapsedMs >= 90 && elapsedMs < 1000, `exit came after ${elapsedMs} ms`);
  assert.equal(app.calls.closeAllConnections, 1);
  assert.deepEqual(r.exits, [0]);
  assert.deepEqual(r.lines, [
    { event: 'stopping', signal: 'SIGTERM' },
    { event: 'stopped', forced: true, fallback: true },
  ]);
});

test('stop: the fallback timer does not keep the process alive', () => {
  const app = fakeApp({ shutdownResult: new Promise(() => {}) });
  const r = recorder();

  const timer = stopApp({ app, signal: 'SIGINT', exit: r.exit, log: r.log, forceExitAfterMs: 60_000 });
  const hasRef = timer.hasRef();
  clearTimeout(timer);

  assert.equal(hasRef, false);
});

test('stop: the default fallback comes after the shutdown deadline and before systemd kills the service', () => {
  // systemd sends SIGKILL 90 seconds after SIGTERM by default (TimeoutStopSec).
  assert.ok(FORCE_EXIT_AFTER_MS > SHUTDOWN_TIMEOUT_MS, `${FORCE_EXIT_AFTER_MS} <= ${SHUTDOWN_TIMEOUT_MS}`);
  assert.ok(FORCE_EXIT_AFTER_MS < 90_000, `${FORCE_EXIT_AFTER_MS} >= 90000`);
});

// The timeout ends the test if the fallback does not cut the request.
test('stop: with a real server, a request that never ends is cut at the fallback and the app exits', { timeout: 10_000 }, async (t) => {
  const imds = await startFakeImds();
  t.after(() => imds.close());

  let markInProgress;
  const inProgress = new Promise((resolve) => (markInProgress = resolve));
  const hangingHandler = (handlerOptions) => {
    const real = createHandler(handlerOptions);
    return (req, res) => {
      if (req.url === '/hang') {
        markInProgress();
        return;
      }
      real(req, res);
    };
  };

  // The shutdown deadline is far away, so only the fallback can end the
  // hanging request within the test.
  const app = await startServer({
    port: 0,
    host: '127.0.0.1',
    version: 'v1',
    imdsEndpoint: imds.url,
    metadataTimeoutMs: 2000,
    shutdownTimeoutMs: 30_000,
    createHandler: hangingHandler,
    log: () => {},
  });
  t.after(() => app.shutdown());

  const hanging = get(app.port, '/hang');
  await inProgress;

  const r = recorder();
  const started = Date.now();
  stopApp({ app, signal: 'SIGTERM', exit: r.exit, log: r.log, forceExitAfterMs: 200 });

  assert.equal(await r.exited, 0);
  const elapsedMs = Date.now() - started;
  assert.ok(elapsedMs >= 150 && elapsedMs < 2000, `exit came after ${elapsedMs} ms`);
  await assert.rejects(hanging, (err) => err.code === 'ECONNRESET');
  assert.deepEqual(r.exits, [0]);
});
