'use strict';

// QA checks for the Task 10 review: scripts/loadtest.js is a k6 script, so
// Node.js cannot run it. These tests read the file of the repository as text
// and check the rules of the backlog: ASCII only, LF line endings, the base
// URL from an environment variable, no hard-coded target or secret, and the
// executors and thresholds of the two profiles. They start no program.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const scriptPath = path.join(__dirname, '..', '..', 'scripts', 'loadtest.js');

function scriptBuffer() {
  return fs.readFileSync(scriptPath);
}

function scriptText() {
  return scriptBuffer().toString('utf8');
}

// Lines that are not comments.
function codeLines() {
  return scriptText()
    .split('\n')
    .filter((line) => !/^\s*\/\//.test(line));
}

test('loadtest.js is ASCII only and has no byte order mark', () => {
  const bytes = scriptBuffer();
  const offending = [];
  bytes.forEach((byte, index) => {
    if (byte > 0x7e || (byte < 0x20 && byte !== 0x0a)) {
      offending.push(index);
    }
  });
  assert.deepEqual(offending, [], 'every byte must be printable ASCII or LF (no tab, no CR)');
});

test('loadtest.js uses LF line endings and ends with a newline', () => {
  const text = scriptText();
  assert.equal(text.includes('\r'), false);
  assert.equal(text.endsWith('\n'), true);
});

test('the base URL comes only from the BASE_URL environment variable', () => {
  const code = codeLines().join('\n');
  assert.match(code, /__ENV\.BASE_URL/);
  assert.match(code, /const BASE_URL = __ENV\.BASE_URL\.replace\(/);
  // Every request goes to BASE_URL.
  const calls = code.match(/http\.(get|post|put|del|request|batch)\([^)]*/g) || [];
  assert.ok(calls.length >= 1, 'the script must send requests');
  for (const call of calls) {
    assert.match(call, /^http\.get\(BASE_URL \+ /, `request not built from BASE_URL: ${call}`);
  }
});

test('no hard-coded URL outside comments, except the example in the error message', () => {
  const withUrl = codeLines().filter((line) => line.includes('://'));
  for (const line of withUrl) {
    assert.match(line, /throw new Error\('Set BASE_URL to /, `unexpected URL in code: ${line.trim()}`);
  }
  assert.ok(withUrl.length <= 1);
});

test('no secret, key or account ID in the script', () => {
  const text = scriptText();
  assert.doesNotMatch(text, /AKIA[0-9A-Z]{16}/);
  assert.doesNotMatch(text, /aws_secret_access_key|aws_session_token|password|bearer|authorization/i);
  assert.doesNotMatch(text, /\b[0-9]{12}\b/, 'no 12-digit account ID');
});

test('the scale profile ramps an arrival rate, the deploy profile keeps a constant one', () => {
  const code = codeLines().join('\n');
  const scale = code.match(/scale: \{\n\s+executor: '([a-z-]+)'/);
  const deploy = code.match(/deploy: \{\n\s+executor: '([a-z-]+)'/);
  assert.ok(scale && deploy, 'both profiles must name an executor');
  assert.equal(scale[1], 'ramping-arrival-rate');
  assert.equal(deploy[1], 'constant-arrival-rate');
  // Options required by the k6 documentation of the two executors.
  for (const option of ['startRate', 'timeUnit', 'preAllocatedVUs', 'maxVUs', 'stages', 'rate', 'duration']) {
    assert.match(code, new RegExp(`\\b${option}:`), `missing option ${option}`);
  }
});

test('the deploy profile fails on any failed request or check', () => {
  const code = codeLines().join('\n');
  const deploy = code.match(/deploy: \{[^}]*http_req_failed: \['rate==0'\],\s*checks: \['rate==1'\],/);
  assert.ok(deploy, "deploy thresholds must be http_req_failed rate==0 and checks rate==1");
  assert.match(code, /http_req_failed: \['rate<0\.01'\]/, 'the scale profile allows less than 1% failures');
});

test('every request checks status 200', () => {
  const code = codeLines().join('\n');
  assert.match(code, /'status is 200': \(r\) => r\.status === 200/);
});

// k6 documents rate as an integer option of constant-arrival-rate, so RATE
// must be a whole number above 0. The function is cut out of the script and
// run here with a fake __ENV; the rest of the script needs k6.
function rateReader(env) {
  const code = scriptText();
  const match = code.match(/\nfunction positiveInteger\(name, fallback\) \{\n[\s\S]*?\n\}\n/);
  assert.ok(match, 'the script must define function positiveInteger(name, fallback)');
  // eslint-disable-next-line no-new-func
  return new Function('__ENV', `${match[0]}\nreturn positiveInteger;`)(env);
}

test('RATE goes through positiveInteger in both profiles', () => {
  const code = codeLines().join('\n');
  const uses = code.match(/positiveInteger\('RATE', \d+\)/g) || [];
  assert.equal(uses.length, 3, 'two stages of scale and the rate of deploy');
  assert.doesNotMatch(code, /positiveNumber\(/);
});

test('RATE accepts whole numbers above 0 and the default', () => {
  assert.equal(rateReader({})('RATE', 5), 5);
  assert.equal(rateReader({ RATE: '1' })('RATE', 5), 1);
  assert.equal(rateReader({ RATE: '40' })('RATE', 5), 40);
});

test('RATE rejects fractions, zero, negatives, signs and text with a clear message', () => {
  for (const value of ['2.5', '0', '-3', '+3', '', ' ', '1e2', 'abc', '03', 'Infinity']) {
    assert.throws(
      () => rateReader({ RATE: value })('RATE', 5),
      (err) => err instanceof Error && /^RATE must be a whole number above 0/.test(err.message),
      `RATE=${JSON.stringify(value)} must be rejected`,
    );
  }
});
