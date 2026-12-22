'use strict';

// Reads the settings from environment variables. Empty values count as unset.
//   PORT           TCP port to listen on (default 3000)
//   APP_VERSION    release version shown by GET / (default "unknown")
//   IMDS_ENDPOINT  base URL of the instance metadata service (default
//                  http://169.254.169.254, its IPv4 address). Tests point it
//                  at a fake server on 127.0.0.1.

const DEFAULTS = Object.freeze({
  port: 3000,
  version: 'unknown',
  imdsEndpoint: 'http://169.254.169.254',
});

function valueOf(env, name) {
  const value = env[name];
  return typeof value === 'string' && value !== '' ? value : undefined;
}

function parsePort(text) {
  if (!/^[0-9]+$/.test(text)) {
    throw new Error(`PORT must be a whole number from 1 to 65535, got "${text}"`);
  }
  const port = Number(text);
  if (port < 1 || port > 65535) {
    throw new Error(`PORT must be a whole number from 1 to 65535, got "${text}"`);
  }
  return port;
}

function parseEndpoint(text) {
  let url;
  try {
    url = new URL(text);
  } catch {
    throw new Error(`IMDS_ENDPOINT must be an http:// URL, got "${text}"`);
  }
  // The metadata service only speaks plain HTTP, and the client uses node:http.
  if (url.protocol !== 'http:') {
    throw new Error(`IMDS_ENDPOINT must be an http:// URL, got "${text}"`);
  }
  return text.replace(/\/+$/, '');
}

function loadConfig(env) {
  const port = valueOf(env, 'PORT');
  const version = valueOf(env, 'APP_VERSION');
  const endpoint = valueOf(env, 'IMDS_ENDPOINT');
  return {
    port: port === undefined ? DEFAULTS.port : parsePort(port),
    version: version === undefined ? DEFAULTS.version : version,
    imdsEndpoint: endpoint === undefined ? DEFAULTS.imdsEndpoint : parseEndpoint(endpoint),
  };
}

module.exports = { loadConfig, DEFAULTS };
