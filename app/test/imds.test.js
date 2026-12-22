'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

const { readInstanceMetadata } = require('../src/imds');
const { startFakeImds, closedPortUrl } = require('./fake-imds');

test('reads the instance ID and the AZ through IMDSv2', async (t) => {
  const imds = await startFakeImds({ instanceId: 'i-0aaaabbbbccccdddd', availabilityZone: 'ap-southeast-1b' });
  t.after(() => imds.close());

  const metadata = await readInstanceMetadata({ endpoint: imds.url, timeoutMs: 2000 });

  assert.equal(metadata.instanceId, 'i-0aaaabbbbccccdddd');
  assert.equal(metadata.availabilityZone, 'ap-southeast-1b');
  assert.equal(metadata.error, undefined);
});

// The fake answers 401 to a metadata request without the token, so a client
// that skips the IMDSv2 token would get "unknown" and fail the test above.
test('gets a token with PUT and the TTL header first, then sends it with every metadata request', async (t) => {
  const imds = await startFakeImds({ token: 'tok-42' });
  t.after(() => imds.close());

  await readInstanceMetadata({ endpoint: imds.url, timeoutMs: 2000 });

  assert.equal(imds.requests.length, 3);
  assert.deepEqual(imds.requests[0], { method: 'PUT', url: '/latest/api/token', ttl: '60', token: undefined });

  const metadataRequests = imds.requests.slice(1);
  assert.deepEqual(
    metadataRequests.map((r) => r.url).sort(),
    ['/latest/meta-data/instance-id', '/latest/meta-data/placement/availability-zone'],
  );
  for (const r of metadataRequests) {
    assert.equal(r.method, 'GET');
    assert.equal(r.token, 'tok-42');
  }
});

test('returns "unknown" within the timeout when the metadata service does not answer', async (t) => {
  const imds = await startFakeImds({ mode: 'hang' });
  t.after(() => imds.close());

  const started = Date.now();
  const metadata = await readInstanceMetadata({ endpoint: imds.url, timeoutMs: 300 });
  const elapsedMs = Date.now() - started;

  assert.equal(metadata.instanceId, 'unknown');
  assert.equal(metadata.availabilityZone, 'unknown');
  assert.match(metadata.error, /.+/);
  // One deadline for the whole read, not one per request.
  assert.ok(elapsedMs < 1500, `the read took ${elapsedMs} ms`);
});

test('returns "unknown" when nothing listens on the endpoint', async () => {
  const url = await closedPortUrl();

  const metadata = await readInstanceMetadata({ endpoint: url, timeoutMs: 3000 });

  assert.equal(metadata.instanceId, 'unknown');
  assert.equal(metadata.availabilityZone, 'unknown');
  assert.match(metadata.error, /.+/);
});

// A metadata server built from a function that answers every metadata path,
// after a valid token.
async function startMetadataServer(t, answerMetadata) {
  const http = require('node:http');
  const server = http.createServer((req, res) => {
    if (req.url === '/latest/api/token') res.writeHead(200).end('token-ok');
    else answerMetadata(req, res);
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise((resolve) => { server.closeAllConnections(); server.close(resolve); }));
  return `http://127.0.0.1:${server.address().port}`;
}

test('a metadata answer longer than 1024 bytes is refused', async (t) => {
  const endpoint = await startMetadataServer(t, (req, res) => res.writeHead(200).end('x'.repeat(4096)));

  const metadata = await readInstanceMetadata({ endpoint, timeoutMs: 2000 });

  assert.equal(metadata.instanceId, 'unknown');
  assert.equal(metadata.availabilityZone, 'unknown');
  assert.match(metadata.error, /longer than 1024 bytes/);
});

test('an answer of exactly 1024 bytes is accepted', async (t) => {
  const endpoint = await startMetadataServer(t, (req, res) => res.writeHead(200).end('i'.repeat(1024)));

  const metadata = await readInstanceMetadata({ endpoint, timeoutMs: 2000 });

  assert.equal(metadata.instanceId, 'i'.repeat(1024));
  assert.equal(metadata.error, undefined);
});

test('an empty metadata answer gives "unknown"', async (t) => {
  const endpoint = await startMetadataServer(t, (req, res) => res.writeHead(200).end(' \n'));

  const metadata = await readInstanceMetadata({ endpoint, timeoutMs: 2000 });

  assert.equal(metadata.instanceId, 'unknown');
  assert.equal(metadata.availabilityZone, 'unknown');
  assert.match(metadata.error, /empty answer/);
});

test('returns "unknown" when the token is refused', async (t) => {
  // A server that knows no token path answers 404 to the PUT.
  const http = require('node:http');
  const server = http.createServer((req, res) => res.writeHead(404).end());
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise((resolve) => server.close(resolve)));

  const metadata = await readInstanceMetadata({
    endpoint: `http://127.0.0.1:${server.address().port}`,
    timeoutMs: 2000,
  });

  assert.equal(metadata.instanceId, 'unknown');
  assert.equal(metadata.availabilityZone, 'unknown');
});
