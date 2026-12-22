'use strict';

// Request handler. Every answer is JSON.
//   GET /health  200 {"status":"ok"}  (the load balancer health check)
//   GET /        200 {"instanceId", "availabilityZone", "version"}
//   other paths  404 {"error":"not found"}
// HEAD works like GET without a body; other methods on a known path get 405.

function createHandler({ metadata, version, isClosing = () => false }) {
  const rootBody = {
    instanceId: metadata.instanceId,
    availabilityZone: metadata.availabilityZone,
    version,
  };

  return function handle(req, res) {
    const path = req.url.split('?', 1)[0];
    const known = path === '/' || path === '/health';

    if (!known) {
      send(req, res, 404, { error: 'not found' }, isClosing);
      return;
    }
    if (req.method !== 'GET' && req.method !== 'HEAD') {
      res.setHeader('Allow', 'GET, HEAD');
      send(req, res, 405, { error: 'method not allowed' }, isClosing);
      return;
    }
    send(req, res, 200, path === '/health' ? { status: 'ok' } : rootBody, isClosing);
  };
}

function send(req, res, status, body, isClosing) {
  const text = JSON.stringify(body);
  res.statusCode = status;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.setHeader('Content-Length', Buffer.byteLength(text));
  res.setHeader('Cache-Control', 'no-store');
  // During shutdown, tell the client not to reuse the connection. Node.js
  // then closes it after this answer. Without the header a keep-alive
  // connection would stay open until keepAliveTimeout (65 s), and the
  // shutdown would wait for it.
  if (isClosing()) {
    res.setHeader('Connection', 'close');
  }
  res.end(req.method === 'HEAD' ? undefined : text);
}

module.exports = { createHandler };
