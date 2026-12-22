'use strict';

// Reads the instance ID and the Availability Zone from the instance metadata
// service with IMDSv2: first PUT /latest/api/token with a TTL header, then a
// GET for each value with the token header. The launch template requires
// IMDSv2 (Task 9), so a request without a token gets 401.
// https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/instance-metadata-v2-how-it-works.html
//
// The whole read has one deadline. On any error or timeout both values are
// "unknown", so the app still starts and /health never depends on metadata.
// An answer that is empty or longer than MAX_BODY_BYTES counts as an error.

const http = require('node:http');

const UNKNOWN = 'unknown';
const MAX_BODY_BYTES = 1024;

const PATHS = Object.freeze({
  instanceId: '/latest/meta-data/instance-id',
  availabilityZone: '/latest/meta-data/placement/availability-zone',
});

// One HTTP request. Resolves with the body of a 200 answer, rejects otherwise.
function request(endpoint, path, { method, headers, signal }) {
  return new Promise((resolve, reject) => {
    const req = http.request(
      new URL(path, endpoint),
      // agent: false gives a fresh connection that is closed afterwards, so no
      // keep-alive socket to the metadata service stays open.
      { method, headers, signal, agent: false },
      (res) => {
        const chunks = [];
        let size = 0;
        let tooLong = false;
        res.on('data', (chunk) => {
          if (tooLong) return;
          size += chunk.length;
          if (size > MAX_BODY_BYTES) {
            // Destroying the request does not stop the response from
            // emitting 'end', so the flag makes 'end' reject as well.
            tooLong = true;
            const err = new Error(`${method} ${path}: answer longer than ${MAX_BODY_BYTES} bytes`);
            reject(err);
            req.destroy(err);
            return;
          }
          chunks.push(chunk);
        });
        res.on('end', () => {
          if (tooLong) return;
          if (res.statusCode !== 200) {
            reject(new Error(`${method} ${path}: HTTP ${res.statusCode}`));
            return;
          }
          const body = Buffer.concat(chunks).toString('utf8').trim();
          if (body === '') {
            reject(new Error(`${method} ${path}: empty answer`));
            return;
          }
          resolve(body);
        });
        res.on('error', reject);
      },
    );
    req.on('error', reject);
    req.end();
  });
}

async function readInstanceMetadata({ endpoint, timeoutMs = 2000, tokenTtlSeconds = 60 }) {
  const controller = new AbortController();
  const timer = setTimeout(
    () => controller.abort(new Error(`metadata read timed out after ${timeoutMs} ms`)),
    timeoutMs,
  );
  const signal = controller.signal;

  try {
    const token = await request(endpoint, '/latest/api/token', {
      method: 'PUT',
      headers: { 'X-aws-ec2-metadata-token-ttl-seconds': String(tokenTtlSeconds) },
      signal,
    });
    const headers = { 'X-aws-ec2-metadata-token': token };
    const [instanceId, availabilityZone] = await Promise.all([
      request(endpoint, PATHS.instanceId, { method: 'GET', headers, signal }),
      request(endpoint, PATHS.availabilityZone, { method: 'GET', headers, signal }),
    ]);
    return { instanceId, availabilityZone };
  } catch (err) {
    const reason = signal.aborted && signal.reason instanceof Error ? signal.reason : err;
    return { instanceId: UNKNOWN, availabilityZone: UNKNOWN, error: reason.message || String(reason) };
  } finally {
    clearTimeout(timer);
    // Ends any request that is still open, for example the second GET when
    // the first one failed.
    controller.abort();
  }
}

module.exports = { readInstanceMetadata, UNKNOWN };
