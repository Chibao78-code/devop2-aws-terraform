'use strict';

// QA edge cases for the Task 7 review (docs/qa/review-task-07.md, section 5).
// Every server here listens on 127.0.0.1 with a random port; no test reaches
// the real metadata address or any other host.

const test = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');

const { loadConfig } = require('../src/config');
const { readInstanceMetadata } = require('../src/imds');
const { startServer } = require('../src/server');
const { startFakeImds, get } = require('./fake-imds');

// A metadata service whose answers come from the given handler.
async function startCustomImds(t, handler) {
  const server = http.createServer(handler);
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(
    () =>
      new Promise((resolve) => {
        server.closeAllConnections();
        server.close(() => resolve());
      }),
  );
  return `http://127.0.0.1:${server.address().port}`;
}

async function startApp(t, options = {}) {
  const imds = await startFakeImds({ instanceId: 'i-0123456789abcdef0', availabilityZone: 'ap-southeast-1a' });
  t.after(() => imds.close());
  const lines = [];
  const app = await startServer({
    port: 0,
    host: '127.0.0.1',
    version: 'qa0123456789',
    imdsEndpoint: imds.url,
    metadataTimeoutMs: 2000,
    log: (fields) => lines.push(fields),
    ...options,
  });
  t.after(() => app.shutdown());
  return { app, lines };
}

// Like get() in fake-imds.js, but with any method.
function send(port, method, path) {
  return new Promise((resolve, reject) => {
    const req = http.request({ host: '127.0.0.1', port, path, method, agent: false }, (res) => {
      const chunks = [];
      res.on('data', (chunk) => chunks.push(chunk));
      res.on('end', () =>
        resolve({ status: res.statusCode, headers: res.headers, body: Buffer.concat(chunks).toString('utf8') }),
      );
      res.on('error', reject);
    });
    req.on('error', reject);
    req.end();
  });
}

// --- Routing and methods ----------------------------------------------------

test('QA: HEAD /health returns 200, the JSON content type and no body', async (t) => {
  const { app } = await startApp(t);

  const res = await send(app.port, 'HEAD', '/health');

  assert.equal(res.status, 200);
  assert.match(res.headers['content-type'], /^application\/json/);
  assert.equal(res.body, '');
});

test('QA: a method other than GET or HEAD on / returns 405 with an Allow header', async (t) => {
  const { app } = await startApp(t);

  for (const method of ['POST', 'PUT', 'DELETE', 'PATCH', 'OPTIONS']) {
    const res = await send(app.port, method, '/');
    assert.equal(res.status, 405, method);
    assert.equal(res.headers.allow, 'GET, HEAD', method);
    assert.deepEqual(JSON.parse(res.body), { error: 'method not allowed' }, method);
  }
});

test('QA: an unknown path returns 404 for every method, not 405', async (t) => {
  const { app } = await startApp(t);

  for (const method of ['GET', 'POST', 'DELETE']) {
    const res = await send(app.port, method, '/admin');
    assert.equal(res.status, 404, method);
    assert.deepEqual(JSON.parse(res.body), { error: 'not found' }, method);
  }
});

test('QA: a query string on / keeps the metadata answer', async (t) => {
  const { app } = await startApp(t);

  const res = await get(app.port, '/?from=qa&x=1');

  assert.equal(res.status, 200);
  assert.deepEqual(JSON.parse(res.body), {
    instanceId: 'i-0123456789abcdef0',
    availabilityZone: 'ap-southeast-1a',
    version: 'qa0123456789',
  });
});

test('QA: near misses of the health check path return 404', async (t) => {
  const { app } = await startApp(t);

  for (const path of ['/health/', '/HEALTH', '//health', '/health%20', '/health.json']) {
    const res = await get(app.port, path);
    assert.equal(res.status, 404, path);
  }
});

// --- Metadata service errors and slowness -------------------------------------

test('QA: metadata answers 401 even with a token: "unknown", and the read ends', async (t) => {
  const url = await startCustomImds(t, (req, res) => {
    if (req.method === 'PUT' && req.url === '/latest/api/token') {
      res.writeHead(200).end('token-ok');
      return;
    }
    res.writeHead(401).end();
  });

  const metadata = await readInstanceMetadata({ endpoint: url, timeoutMs: 2000 });

  assert.equal(metadata.instanceId, 'unknown');
  assert.equal(metadata.availabilityZone, 'unknown');
  assert.match(metadata.error, /401/);
});

test('QA: the token request answers 500: "unknown"', async (t) => {
  const url = await startCustomImds(t, (req, res) => res.writeHead(500).end('internal error'));

  const metadata = await readInstanceMetadata({ endpoint: url, timeoutMs: 2000 });

  assert.equal(metadata.instanceId, 'unknown');
  assert.equal(metadata.availabilityZone, 'unknown');
  assert.match(metadata.error, /500/);
});

test('QA: one metadata value answers 500: both values are "unknown"', async (t) => {
  const url = await startCustomImds(t, (req, res) => {
    if (req.url === '/latest/api/token') {
      res.writeHead(200).end('token-ok');
    } else if (req.url === '/latest/meta-data/instance-id') {
      res.writeHead(200).end('i-0aaaabbbbccccdddd');
    } else {
      res.writeHead(500).end();
    }
  });

  const metadata = await readInstanceMetadata({ endpoint: url, timeoutMs: 2000 });

  assert.deepEqual(
    { instanceId: metadata.instanceId, availabilityZone: metadata.availabilityZone },
    { instanceId: 'unknown', availabilityZone: 'unknown' },
  );
});

test('QA: the token arrives but the metadata requests hang: "unknown" within the one deadline', async (t) => {
  const url = await startCustomImds(t, (req, res) => {
    if (req.url === '/latest/api/token') {
      res.writeHead(200).end('token-ok');
    }
    // Metadata requests never get an answer.
  });

  const started = Date.now();
  const metadata = await readInstanceMetadata({ endpoint: url, timeoutMs: 300 });
  const elapsedMs = Date.now() - started;

  assert.equal(metadata.instanceId, 'unknown');
  assert.match(metadata.error, /timed out after 300 ms/);
  assert.ok(elapsedMs < 1500, `the read took ${elapsedMs} ms`);
});

test('QA: when the metadata read fails, the app still serves /health and logs the reason', async (t) => {
  const url = await startCustomImds(t, (req, res) => res.writeHead(500).end());
  const lines = [];

  const app = await startServer({
    port: 0,
    host: '127.0.0.1',
    version: 'v1',
    imdsEndpoint: url,
    metadataTimeoutMs: 2000,
    log: (fields) => lines.push(fields),
  });
  t.after(() => app.shutdown());

  const health = await get(app.port, '/health');
  assert.equal(health.status, 200);
  assert.equal(lines[0].event, 'started');
  assert.equal(lines[0].instanceId, 'unknown');
  assert.match(lines[0].metadataError, /500/);
});

// --- Settings ----------------------------------------------------------------

test('QA: PORT accepts the ends of the range 1 and 65535', () => {
  assert.equal(loadConfig({ PORT: '1' }).port, 1);
  assert.equal(loadConfig({ PORT: '65535' }).port, 65535);
});

test('QA: PORT rejects signs, spaces, hex, exponents and other non-digit forms', () => {
  for (const value of ['+3000', ' 3000', '3000 ', '0x10', '1e3', '3000\n', '\u0663\u0660\u0660\u0660']) {
    assert.throws(() => loadConfig({ PORT: value }), /PORT/, `PORT=${JSON.stringify(value)} must be rejected`);
  }
});

test('QA: IMDS_ENDPOINT loses its trailing slashes, so the request paths stay absolute', () => {
  assert.equal(loadConfig({ IMDS_ENDPOINT: 'http://127.0.0.1:9999/' }).imdsEndpoint, 'http://127.0.0.1:9999');
  assert.equal(loadConfig({ IMDS_ENDPOINT: 'http://127.0.0.1:9999//' }).imdsEndpoint, 'http://127.0.0.1:9999');
});

// --- Shutdown ----------------------------------------------------------------

test('QA: shutdown with no open connection ends at once and is not forced', async (t) => {
  const { app, lines } = await startApp(t, { shutdownTimeoutMs: 5000 });

  const started = Date.now();
  const result = await app.shutdown();
  const elapsedMs = Date.now() - started;

  assert.equal(result.forced, false);
  assert.ok(elapsedMs < 1000, `shutdown took ${elapsedMs} ms`);
  assert.equal(app.server.listening, false);
  assert.deepEqual(lines.at(-1), { event: 'stopped', forced: false });
});

test('QA: the default shutdown deadline is 10 seconds, below the 90-second stop timeout of systemd', () => {
  const { SHUTDOWN_TIMEOUT_MS, KEEP_ALIVE_TIMEOUT_MS, HEADERS_TIMEOUT_MS } = require('../src/server');

  assert.equal(SHUTDOWN_TIMEOUT_MS, 10000);
  assert.ok(SHUTDOWN_TIMEOUT_MS < 90000);
  assert.equal(KEEP_ALIVE_TIMEOUT_MS, 65000);
  assert.ok(HEADERS_TIMEOUT_MS > KEEP_ALIVE_TIMEOUT_MS);
});
