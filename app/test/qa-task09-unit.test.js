'use strict';

// QA checks for the Task 9 review: the systemd unit in the boot script of
// modules/compute must fit the app. The test reads the template file of the
// repository; it starts no program.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const { SHUTDOWN_TIMEOUT_MS } = require('../src/server');
const { FORCE_EXIT_AFTER_MS } = require('../src/stop');
const { loadConfig } = require('../src/config');

const templatePath = path.join(__dirname, '..', '..', 'modules', 'compute', 'templates', 'user_data.sh.tftpl');

function unitText() {
  const script = fs.readFileSync(templatePath, 'utf8');
  const match = script.match(/<<'UNIT'\n([\s\S]*?)\nUNIT\n/);
  assert.ok(match, 'the template must write the unit with a quoted UNIT heredoc');
  return match[1];
}

function unitValues(name) {
  return unitText()
    .split('\n')
    .filter((line) => line.startsWith(`${name}=`))
    .map((line) => line.slice(name.length + 1));
}

test('TimeoutStopSec is longer than the fallback exit of the app', () => {
  const values = unitValues('TimeoutStopSec');
  assert.equal(values.length, 1);
  assert.match(values[0], /^[0-9]+$/);
  const timeoutMs = Number(values[0]) * 1000;
  assert.ok(FORCE_EXIT_AFTER_MS > SHUTDOWN_TIMEOUT_MS);
  assert.ok(
    timeoutMs > FORCE_EXIT_AFTER_MS,
    `TimeoutStopSec (${timeoutMs} ms) must be longer than the fallback exit (${FORCE_EXIT_AFTER_MS} ms)`,
  );
});

test('the unit sets exactly the environment variables that the app reads', () => {
  const names = unitValues('Environment').map((pair) => pair.split('=')[0]).sort();
  assert.deepEqual(names, ['APP_VERSION', 'PORT']);

  // The rendered values (a port number and a version) load without error.
  const config = loadConfig({ PORT: '3000', APP_VERSION: '0123456789ab' });
  assert.equal(config.port, 3000);
  assert.equal(config.version, '0123456789ab');
});

test('ExecStart runs server.js, the entry point at the root of the release', () => {
  const values = unitValues('ExecStart');
  assert.deepEqual(values, ['/usr/bin/node-24 /opt/app/current/server.js']);
  assert.ok(fs.existsSync(path.join(__dirname, '..', 'server.js')), 'app/server.js must exist');
});

test('the template uses LF line endings only', () => {
  const script = fs.readFileSync(templatePath, 'utf8');
  assert.ok(!script.includes('\r'), 'the template must not contain CR characters');
});
