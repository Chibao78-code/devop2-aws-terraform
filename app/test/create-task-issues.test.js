'use strict';

// scripts/create-task-issues.ps1 runs on the owner's machine under Windows
// PowerShell 5.1 and calls the GitHub CLI. These tests read the script as
// text; they start no program and need no network.
//
// Windows PowerShell 5.1 turns a line that a native command writes to a
// redirected stderr into an error record. With $ErrorActionPreference =
// 'Stop', that record ends the script before it can check the exit code, so
// "gh auth status" while gh is not signed in printed a NativeCommandError
// instead of the script's own message. Every native call therefore runs in a
// helper that sets the preference to 'Continue' in its own scope, and the
// exit code decides.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const scriptPath = path.join(__dirname, '..', '..', 'scripts', 'create-task-issues.ps1');
const bytes = fs.readFileSync(scriptPath);
const text = bytes.toString('utf8');
const all = text.split('\n');

// The lines of a PowerShell function, from "function <name> {" to the first
// "}" at the start of a line.
function functionBody(name) {
  const start = all.indexOf(`function ${name} {`);
  assert.notEqual(start, -1, `function ${name} not found`);
  const end = all.findIndex((line, i) => i > start && line === '}');
  assert.notEqual(end, -1, `function ${name} has no closing brace`);
  return all.slice(start + 1, end).map((line) => line.trim()).filter((line) => line !== '' && !line.startsWith('#'));
}

// The criteria of one task in the $tasks table.
function criteriaOf(number) {
  const start = all.findIndex((line) => line.trim() === `Number = ${number}`);
  assert.notEqual(start, -1, `task ${number} not found`);
  const open = all.findIndex((line, i) => i > start && line.trim() === 'Criteria = @(');
  const close = all.findIndex((line, i) => i > open && line.trim() === ')');
  return all.slice(open + 1, close).map((line) => line.trim().replace(/^'|',?$/g, ''));
}

test('the script is ASCII only and uses LF line endings', () => {
  const offending = [];
  bytes.forEach((byte, index) => {
    if (byte > 0x7e || (byte < 0x20 && byte !== 0x0a)) {
      offending.push(index);
    }
  });
  assert.deepEqual(offending, [], 'every byte must be printable ASCII or LF (no tab, no CR, no BOM)');
});

test('the native-call helper sets ErrorActionPreference to Continue in its own scope and resets the exit code', () => {
  const body = functionBody('Invoke-NativeCommand');
  assert.deepEqual(body, [
    'param([scriptblock]$Command)',
    "$ErrorActionPreference = 'Continue'",
    '$global:LASTEXITCODE = 0',
    '& $Command',
  ]);
  // The script itself keeps 'Stop' for its own cmdlets.
  assert.ok(all.includes("$ErrorActionPreference = 'Stop'"));
  assert.ok(all.indexOf('function Invoke-NativeCommand {') < all.findIndex((l) => /& gh /.test(l)),
    'the helper is defined before the first gh call');
});

test('every gh call runs through the helper, and its exit code is checked on the next line', () => {
  const native = all.map((line, index) => ({ line, index })).filter(({ line }) => /& gh /.test(line) && !/^\s*#/.test(line));
  assert.equal(native.length, 3, 'gh auth status, gh issue list and gh issue create');
  for (const { line, index } of native) {
    assert.match(line, /Invoke-NativeCommand \{ & gh [^}]+ \}/, `line ${index + 1} must call gh through the helper: ${line.trim()}`);
    assert.match(all[index + 1].trim(), /^if \(\$LASTEXITCODE -ne 0\) \{$/, `line ${index + 2} must check the exit code`);
  }
  const auth = native.find(({ line }) => /gh auth status/.test(line));
  assert.match(auth.line, /& gh auth status \*> \$null \}/, 'the status output is discarded');
  assert.equal(all[auth.index + 2].trim(), "throw 'gh is not signed in. Run: gh auth login'");
});

test('the Task 12 issue describes the low-healthy-hosts alarm, not the old unhealthy-hosts alarm', () => {
  const criteria = criteriaOf(12);
  assert.ok(criteria[0].startsWith('Four CloudWatch alarms: low-healthy-hosts (fewer healthy targets than the group minimum)'), criteria[0]);
  assert.equal(/unhealthy hosts|UnHealthyHostCount/i.test(text), false);
});
