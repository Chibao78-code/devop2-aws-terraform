'use strict';

// QA edge cases for the Task 7 fixes made at the start of Task 8: the size
// limit on metadata answers (finding R7-01) and the fallback exit after
// SIGTERM (finding R7-06). Every server listens on 127.0.0.1 port 0.

const http = require('node:http');
const test = require('node:test');
const assert = require('node:assert/strict');

const { readInstanceMetadata } = require('../src/imds');
const { stopApp } = require('../src/stop');

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// A metadata server: answerToken answers PUT /latest/api/token, answerMetadata
// answers every other path.
async function startServer(t, { answerToken, answerMetadata }) {
  const server = http.createServer((req, res) => {
    if (req.url === '/latest/api/token') answerToken(req, res);
    else answerMetadata(req, res);
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise((resolve) => { server.closeAllConnections(); server.close(resolve); }));
  return `http://127.0.0.1:${server.address().port}`;
}

const validToken = (req, res) => res.writeHead(200).end('token-ok');

test('QA: an answer of 1025 bytes, one over the limit, gives "unknown"', async (t) => {
  const endpoint = await startServer(t, {
    answerToken: validToken,
    answerMetadata: (req, res) => res.writeHead(200).end('i'.repeat(1025)),
  });

  const metadata = await readInstanceMetadata({ endpoint, timeoutMs: 2000 });

  assert.equal(metadata.instanceId, 'unknown');
  assert.equal(metadata.availabilityZone, 'unknown');
  assert.match(metadata.error, /longer than 1024 bytes/);
});

// The size counts across chunks: two chunks of 600 bytes are each under the
// limit, together over it.
test('QA: an answer that goes over the limit only across two chunks gives "unknown"', async (t) => {
  const endpoint = await startServer(t, {
    answerToken: validToken,
    answerMetadata: (req, res) => {
      res.writeHead(200, { 'Content-Type': 'text/plain' });
      res.write('a'.repeat(600));
      setTimeout(() => res.end('b'.repeat(600)), 50);
    },
  });

  const metadata = await readInstanceMetadata({ endpoint, timeoutMs: 2000 });

  assert.equal(metadata.instanceId, 'unknown');
  assert.equal(metadata.availabilityZone, 'unknown');
  assert.match(metadata.error, /longer than 1024 bytes/);
});

test('QA: a token longer than the limit gives "unknown" and no metadata request is sent', async (t) => {
  let metadataRequests = 0;
  const endpoint = await startServer(t, {
    answerToken: (req, res) => res.writeHead(200).end('t'.repeat(4096)),
    answerMetadata: (req, res) => {
      metadataRequests += 1;
      res.writeHead(200).end('i-0aaaabbbbccccdddd');
    },
  });

  const metadata = await readInstanceMetadata({ endpoint, timeoutMs: 2000 });

  assert.equal(metadata.instanceId, 'unknown');
  assert.match(metadata.error, /PUT \/latest\/api\/token: answer longer than 1024 bytes/);
  assert.equal(metadataRequests, 0);
});

test('QA: an empty token gives "unknown" and no metadata request is sent', async (t) => {
  let metadataRequests = 0;
  const endpoint = await startServer(t, {
    answerToken: (req, res) => res.writeHead(200).end(''),
    answerMetadata: (req, res) => {
      metadataRequests += 1;
      res.writeHead(200).end('i-0aaaabbbbccccdddd');
    },
  });

  const metadata = await readInstanceMetadata({ endpoint, timeoutMs: 2000 });

  assert.equal(metadata.instanceId, 'unknown');
  assert.match(metadata.error, /empty answer/);
  assert.equal(metadataRequests, 0);
});

// A stand-in for the object that startServer returns, with a shutdown that
// the test resolves by hand.
function manualApp() {
  let resolveShutdown;
  const calls = { closeAllConnections: 0 };
  return {
    calls,
    resolveShutdown: (value) => resolveShutdown(value),
    server: { closeAllConnections: () => (calls.closeAllConnections += 1) },
    shutdown: () => new Promise((resolve) => (resolveShutdown = resolve)),
  };
}

test('QA: stop exits once when the shutdown ends after the fallback has fired', async () => {
  const app = manualApp();
  const exits = [];
  const lines = [];

  stopApp({ app, signal: 'SIGTERM', exit: (code) => exits.push(code), log: (l) => lines.push(l), forceExitAfterMs: 50 });
  await sleep(150);
  assert.deepEqual(exits, [0]);

  app.resolveShutdown({ forced: true });
  await sleep(50);

  assert.deepEqual(exits, [0]);
  assert.equal(app.calls.closeAllConnections, 1);
});

test('QA: stop exits with code 0 when the shutdown itself was forced, and the fallback stays off', async () => {
  const app = manualApp();
  const exits = [];

  const timer = stopApp({ app, signal: 'SIGTERM', exit: (code) => exits.push(code), log: () => {}, forceExitAfterMs: 100 });
  app.resolveShutdown({ forced: true });
  await sleep(200);

  assert.deepEqual(exits, [0]);
  assert.equal(app.calls.closeAllConnections, 0);
  assert.equal(timer.hasRef(), false);
});
