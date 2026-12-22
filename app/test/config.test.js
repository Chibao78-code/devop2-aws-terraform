'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

const { loadConfig } = require('../src/config');

test('defaults: port 3000, version unknown, the IPv4 metadata address', () => {
  assert.deepEqual(loadConfig({}), {
    port: 3000,
    version: 'unknown',
    imdsEndpoint: 'http://169.254.169.254',
  });
});

test('reads PORT, APP_VERSION and IMDS_ENDPOINT', () => {
  assert.deepEqual(
    loadConfig({ PORT: '8080', APP_VERSION: 'abc123def456', IMDS_ENDPOINT: 'http://127.0.0.1:9999' }),
    { port: 8080, version: 'abc123def456', imdsEndpoint: 'http://127.0.0.1:9999' },
  );
});

test('empty values fall back to the defaults', () => {
  assert.deepEqual(loadConfig({ PORT: '', APP_VERSION: '', IMDS_ENDPOINT: '' }), loadConfig({}));
});

test('rejects a PORT that is not a whole number from 1 to 65535', () => {
  for (const value of ['0', '65536', '-1', '3000.5', 'abc', '30 00']) {
    assert.throws(() => loadConfig({ PORT: value }), /PORT/, `PORT=${value} must be rejected`);
  }
});

test('rejects an IMDS_ENDPOINT that is not an http URL', () => {
  for (const value of ['169.254.169.254', 'ftp://169.254.169.254', 'https://169.254.169.254']) {
    assert.throws(() => loadConfig({ IMDS_ENDPOINT: value }), /IMDS_ENDPOINT/, `IMDS_ENDPOINT=${value} must be rejected`);
  }
});
