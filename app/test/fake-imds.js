'use strict';

// Test helpers: a fake instance metadata service (IMDSv2) and a small HTTP
// client. node --test also loads this file because it sits in test/; it
// defines no tests, so it only adds one empty file to the report.

const http = require('node:http');

const TOKEN_PATH = '/latest/api/token';
const TTL_HEADER = 'x-aws-ec2-metadata-token-ttl-seconds';
const TOKEN_HEADER = 'x-aws-ec2-metadata-token';

// Starts a fake metadata service on 127.0.0.1 and a random port.
// mode 'ok': behaves like IMDSv2 with tokens required:
//   - PUT /latest/api/token needs the TTL header (1 to 21600) and returns
//     a token;
//   - GET of a metadata path needs that token, otherwise 401.
// mode 'hang': accepts connections and never answers.
async function startFakeImds({
  mode = 'ok',
  instanceId = 'i-0123456789abcdef0',
  availabilityZone = 'ap-southeast-1a',
  token = 'fake-token-123',
} = {}) {
  const requests = [];
  const values = {
    '/latest/meta-data/instance-id': instanceId,
    '/latest/meta-data/placement/availability-zone': availabilityZone,
  };

  const server = http.createServer((req, res) => {
    requests.push({
      method: req.method,
      url: req.url,
      ttl: req.headers[TTL_HEADER],
      token: req.headers[TOKEN_HEADER],
    });

    if (mode === 'hang') {
      return;
    }

    if (req.url === TOKEN_PATH) {
      const ttl = Number(req.headers[TTL_HEADER]);
      if (req.method !== 'PUT') {
        res.writeHead(405).end();
      } else if (!Number.isInteger(ttl) || ttl < 1 || ttl > 21600) {
        res.writeHead(400).end();
      } else {
        res.writeHead(200, { 'Content-Type': 'text/plain' }).end(token);
      }
      return;
    }

    if (Object.hasOwn(values, req.url)) {
      if (req.method !== 'GET') {
        res.writeHead(405).end();
      } else if (req.headers[TOKEN_HEADER] !== token) {
        res.writeHead(401).end();
      } else {
        res.writeHead(200, { 'Content-Type': 'text/plain' }).end(values[req.url]);
      }
      return;
    }

    res.writeHead(404).end();
  });

  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();

  return {
    url: `http://127.0.0.1:${port}`,
    requests,
    close: () =>
      new Promise((resolve) => {
        server.closeAllConnections();
        server.close(() => resolve());
      }),
  };
}

// Returns the URL of a port on 127.0.0.1 that nothing listens on.
async function closedPortUrl() {
  const server = http.createServer();
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  await new Promise((resolve) => server.close(resolve));
  return `http://127.0.0.1:${port}`;
}

// GET helper. Resolves with status, headers, body and the client socket.
function get(port, path, { agent = false, onSocket } = {}) {
  return new Promise((resolve, reject) => {
    const req = http.get({ host: '127.0.0.1', port, path, agent }, (res) => {
      const chunks = [];
      res.on('data', (chunk) => chunks.push(chunk));
      res.on('end', () =>
        resolve({
          status: res.statusCode,
          headers: res.headers,
          body: Buffer.concat(chunks).toString('utf8'),
        }),
      );
      res.on('error', reject);
    });
    req.on('socket', (socket) => {
      if (onSocket) onSocket(socket);
    });
    req.on('error', reject);
  });
}

module.exports = { startFakeImds, closedPortUrl, get };
