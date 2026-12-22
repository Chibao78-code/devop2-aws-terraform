'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');

const { startServer } = require('../src/server');
const { createHandler } = require('../src/handler');
const { startFakeImds, closedPortUrl, get } = require('./fake-imds');

// Log lines go to an array instead of standard output.
function memoryLog() {
  const lines = [];
  const log = (fields) => lines.push(fields);
  return { lines, log };
}

async function startWithFakeImds(t, options = {}) {
  const imds = await startFakeImds({ instanceId: 'i-0fedcba9876543210', availabilityZone: 'ap-southeast-1b' });
  t.after(() => imds.close());
  const { lines, log } = memoryLog();
  const app = await startServer({
    port: 0,
    host: '127.0.0.1',
    version: 'a1b2c3d4e5f6',
    imdsEndpoint: imds.url,
    metadataTimeoutMs: 2000,
    log,
    ...options,
  });
  t.after(() => app.shutdown());
  return { app, imds, lines };
}

test('GET /health returns 200 with {"status":"ok"} as JSON', async (t) => {
  const { app } = await startWithFakeImds(t);

  const res = await get(app.port, '/health');

  assert.equal(res.status, 200);
  assert.match(res.headers['content-type'], /^application\/json/);
  assert.deepEqual(JSON.parse(res.body), { status: 'ok' });
});

test('GET / returns the instance ID and the AZ from the metadata service and the version', async (t) => {
  const { app } = await startWithFakeImds(t);

  const res = await get(app.port, '/');

  assert.equal(res.status, 200);
  assert.match(res.headers['content-type'], /^application\/json/);
  assert.deepEqual(JSON.parse(res.body), {
    instanceId: 'i-0fedcba9876543210',
    availabilityZone: 'ap-southeast-1b',
    version: 'a1b2c3d4e5f6',
  });
});

test('reads the metadata once at startup, not on every request', async (t) => {
  const { app, imds } = await startWithFakeImds(t);
  const before = imds.requests.length;

  await get(app.port, '/');
  await get(app.port, '/');

  assert.equal(before, 3);
  assert.equal(imds.requests.length, before);
});

test('an unknown path returns 404 with {"error":"not found"}', async (t) => {
  const { app } = await startWithFakeImds(t);

  for (const path of ['/nope', '/health/extra', '/healthz']) {
    const res = await get(app.port, path);
    assert.equal(res.status, 404, path);
    assert.match(res.headers['content-type'], /^application\/json/);
    assert.deepEqual(JSON.parse(res.body), { error: 'not found' });
  }
});

test('the query string does not change the route', async (t) => {
  const { app } = await startWithFakeImds(t);

  const res = await get(app.port, '/health?probe=1');

  assert.equal(res.status, 200);
});

test('a method other than GET or HEAD returns 405 with an Allow header', async (t) => {
  const { app } = await startWithFakeImds(t);

  const res = await new Promise((resolve, reject) => {
    const req = http.request({ host: '127.0.0.1', port: app.port, path: '/health', method: 'POST', agent: false }, (r) => {
      r.resume();
      r.on('end', () => resolve(r));
    });
    req.on('error', reject);
    req.end();
  });

  assert.equal(res.statusCode, 405);
  assert.equal(res.headers.allow, 'GET, HEAD');
});

test('the app starts and reports "unknown" when the metadata service does not answer', async (t) => {
  const imds = await startFakeImds({ mode: 'hang' });
  t.after(() => imds.close());
  const { log } = memoryLog();

  const started = Date.now();
  const app = await startServer({
    port: 0,
    host: '127.0.0.1',
    version: 'v1',
    imdsEndpoint: imds.url,
    metadataTimeoutMs: 300,
    log,
  });
  t.after(() => app.shutdown());
  const elapsedMs = Date.now() - started;

  assert.ok(elapsedMs < 1500, `startup took ${elapsedMs} ms`);
  const health = await get(app.port, '/health');
  assert.equal(health.status, 200);
  const root = await get(app.port, '/');
  assert.deepEqual(JSON.parse(root.body), { instanceId: 'unknown', availabilityZone: 'unknown', version: 'v1' });
});

test('the app starts and reports "unknown" when nothing listens on the metadata endpoint', async (t) => {
  const { log } = memoryLog();
  const app = await startServer({
    port: 0,
    host: '127.0.0.1',
    version: 'v1',
    imdsEndpoint: await closedPortUrl(),
    metadataTimeoutMs: 3000,
    log,
  });
  t.after(() => app.shutdown());

  const root = await get(app.port, '/');

  assert.equal(root.status, 200);
  assert.equal(JSON.parse(root.body).instanceId, 'unknown');
});

test('keepAliveTimeout is 65000 ms and headersTimeout is longer', async (t) => {
  const { app } = await startWithFakeImds(t);

  assert.equal(app.server.keepAliveTimeout, 65000);
  assert.ok(
    app.server.headersTimeout > app.server.keepAliveTimeout,
    `headersTimeout ${app.server.headersTimeout} must be longer than keepAliveTimeout`,
  );
  assert.ok(app.server.requestTimeout >= app.server.headersTimeout);
});

test('a keep-alive client is told the 65-second timeout', async (t) => {
  const { app } = await startWithFakeImds(t);
  const agent = new http.Agent({ keepAlive: true });
  t.after(() => agent.destroy());

  const res = await get(app.port, '/health', { agent });

  assert.equal(res.headers.connection, 'keep-alive');
  assert.equal(res.headers['keep-alive'], 'timeout=65');
});

test('writes one JSON log line at startup with port, version, instance ID and AZ', async (t) => {
  const { app, lines } = await startWithFakeImds(t);

  assert.equal(lines.length, 1);
  assert.deepEqual(lines[0], {
    event: 'started',
    port: app.port,
    version: 'a1b2c3d4e5f6',
    instanceId: 'i-0fedcba9876543210',
    availabilityZone: 'ap-southeast-1b',
  });
});

test('the default logger writes exactly one line of JSON', () => {
  const { formatLogLine } = require('../src/log');

  const line = formatLogLine({ event: 'started', note: 'two\nlines' }, new Date('2026-12-22T00:00:00.000Z'));

  assert.ok(line.endsWith('\n'));
  assert.equal(line.indexOf('\n'), line.length - 1);
  assert.deepEqual(JSON.parse(line), { time: '2026-12-22T00:00:00.000Z', event: 'started', note: 'two\nlines' });
});

test('shutdown: the request in progress completes, new connections are refused, idle keep-alive connections close, before the deadline', async (t) => {
  const imds = await startFakeImds();
  t.after(() => imds.close());
  const { lines, log } = memoryLog();

  // A handler that answers after 300 ms, to have a request in progress when
  // the shutdown starts. It wraps the real handler.
  let markInProgress;
  const inProgress = new Promise((resolve) => {
    markInProgress = resolve;
  });
  const slowHandler = (handlerOptions) => {
    const real = createHandler(handlerOptions);
    return (req, res) => {
      if (req.url === '/slow') {
        markInProgress();
        setTimeout(() => {
          req.url = '/health';
          real(req, res);
        }, 300);
        return;
      }
      real(req, res);
    };
  };

  const app = await startServer({
    port: 0,
    host: '127.0.0.1',
    version: 'v1',
    imdsEndpoint: imds.url,
    metadataTimeoutMs: 2000,
    shutdownTimeoutMs: 5000,
    createHandler: slowHandler,
    log,
  });

  // 1. An idle keep-alive connection: one finished request on a keep-alive
  // agent leaves its socket open in the agent pool.
  const agent = new http.Agent({ keepAlive: true });
  t.after(() => agent.destroy());
  let idleSocket;
  const first = await get(app.port, '/health', { agent, onSocket: (s) => (idleSocket = s) });
  assert.equal(first.status, 200);
  const idleClosed = new Promise((resolve) => idleSocket.once('close', resolve));

  // 2. A request in progress on its own keep-alive connection. With
  // agent: false the client would ask for Connection: close itself, and the
  // test could not show that the server closes the connection.
  const busyAgent = new http.Agent({ keepAlive: true });
  t.after(() => busyAgent.destroy());
  let busySocket;
  const slow = get(app.port, '/slow', { agent: busyAgent, onSocket: (s) => (busySocket = s) });
  await inProgress;
  const busyClosed = new Promise((resolve) => busySocket.once('close', resolve));

  // 3. Shut down while the slow request runs.
  const started = Date.now();
  const shutdownDone = app.shutdown();

  // The server stops listening at once, so a new connection is refused.
  await assert.rejects(get(app.port, '/health'), (err) => err.code === 'ECONNREFUSED');

  // The idle connection is closed by the server, without waiting for the
  // 65-second keep-alive timeout.
  await idleClosed;

  // The request in progress still gets its answer, with Connection: close,
  // and the server then closes that connection too.
  const slowRes = await slow;
  assert.equal(slowRes.status, 200);
  assert.deepEqual(JSON.parse(slowRes.body), { status: 'ok' });
  assert.equal(slowRes.headers.connection, 'close');
  await busyClosed;

  const result = await shutdownDone;
  const elapsedMs = Date.now() - started;
  assert.equal(result.forced, false);
  assert.ok(elapsedMs < 5000, `shutdown took ${elapsedMs} ms`);
  assert.equal(app.server.listening, false);

  assert.deepEqual(lines.slice(1), [{ event: 'stopped', forced: false }]);
});

test('shutdown: after the deadline, open connections are closed and the result says forced', async (t) => {
  const imds = await startFakeImds();
  t.after(() => imds.close());
  const { lines, log } = memoryLog();

  let markInProgress;
  const inProgress = new Promise((resolve) => {
    markInProgress = resolve;
  });
  // A handler that never answers /hang.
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

  const app = await startServer({
    port: 0,
    host: '127.0.0.1',
    version: 'v1',
    imdsEndpoint: imds.url,
    metadataTimeoutMs: 2000,
    shutdownTimeoutMs: 300,
    createHandler: hangingHandler,
    log,
  });

  const hanging = get(app.port, '/hang');
  await inProgress;

  const started = Date.now();
  const result = await app.shutdown();
  const elapsedMs = Date.now() - started;

  assert.equal(result.forced, true);
  assert.ok(elapsedMs >= 250 && elapsedMs < 2000, `shutdown took ${elapsedMs} ms`);
  await assert.rejects(hanging, (err) => err.code === 'ECONNRESET');
  assert.deepEqual(lines.slice(1), [{ event: 'stopped', forced: true }]);
});

test('calling shutdown twice returns the same result', async (t) => {
  const { app } = await startWithFakeImds(t);

  const [a, b] = await Promise.all([app.shutdown(), app.shutdown()]);

  assert.deepEqual(a, b);
});
