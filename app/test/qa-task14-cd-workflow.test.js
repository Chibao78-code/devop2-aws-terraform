'use strict';

// QA tests for .github/workflows/cd.yml (Task 14, tester). They add checks
// that cd-workflow.test.js does not make: the encrypted artifact travels from
// plan-prod to deploy-prod under one name and one path, decryption mirrors
// encryption, the archive holds only tfplan and build/ and is unpacked inside
// envs/prod, no plain plan leaves the runner, and every checkout runs the
// commit of the run without stored credentials. The workflow is read as text;
// no program is started and no network is used.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const cdPath = path.join(__dirname, '..', '..', '.github', 'workflows', 'cd.yml');
const all = fs.readFileSync(cdPath).toString('utf8').split('\n');

function indentOf(line) {
  return line.length - line.trimStart().length;
}

// The lines of one job, from the line after "  <name>:" to the next job.
function jobLines(name) {
  const jobsIndex = all.indexOf('jobs:');
  assert.notEqual(jobsIndex, -1, 'the workflow must have a top-level jobs: key');
  const start = all.findIndex((line, i) => i > jobsIndex && line === `  ${name}:`);
  assert.notEqual(start, -1, `job ${name} not found`);
  let end = all.length;
  for (let i = start + 1; i < all.length; i += 1) {
    if (/^ {2}[A-Za-z0-9_-]+:\s*$/.test(all[i]) || /^\S/.test(all[i])) {
      end = i;
      break;
    }
  }
  return all.slice(start + 1, end);
}

// The steps of a job, as arrays of lines, each starting at "      - ".
function steps(job) {
  const result = [];
  let current = null;
  for (const line of job) {
    if (/^ {6}- /.test(line)) {
      current = [line];
      result.push(current);
    } else if (current && (line.trim() === '' || indentOf(line) > 6)) {
      current.push(line);
    } else {
      current = null;
    }
  }
  return result;
}

function stepWith(job, pattern) {
  const found = steps(job).filter((step) => step.some((line) => pattern.test(line)));
  assert.equal(found.length, 1, `exactly one step matches ${pattern}`);
  return found[0];
}

// The value of "<key>: <value>" inside a step, or undefined. With a parent
// ("with" or "env"), only the lines under that mapping are searched, so the
// step name does not count as the input "name".
function stepValue(step, key, parent) {
  let lines = step;
  if (parent !== undefined) {
    const start = step.findIndex((l) => new RegExp(`^\\s*${parent}:\\s*$`).test(l));
    if (start === -1) {
      return undefined;
    }
    lines = [];
    for (let i = start + 1; i < step.length; i += 1) {
      if (step[i].trim() !== '' && indentOf(step[i]) <= indentOf(step[start])) {
        break;
      }
      lines.push(step[i]);
    }
  }
  const line = lines.find((l) => new RegExp(`^\\s*(-\\s+)?${key}:\\s`).test(l));
  return line === undefined ? undefined : line.replace(new RegExp(`^\\s*(-\\s+)?${key}:\\s*`), '').trim();
}

// The script lines of a "run: |" step, trimmed, without comments and blanks.
function scriptLines(step) {
  const start = step.findIndex((l) => /^\s*run: \|$/.test(l));
  assert.notEqual(start, -1, 'a block run script');
  return step.slice(start + 1).map((l) => l.trim()).filter((l) => l !== '' && !l.startsWith('#'));
}

// The options of an openssl enc line, without the file names.
function opensslOptions(line) {
  const tokens = line.split(/\s+/);
  assert.equal(tokens[0], 'openssl');
  assert.equal(tokens[1], 'enc');
  const options = [];
  for (let i = 2; i < tokens.length; i += 1) {
    if (tokens[i] === '-in' || tokens[i] === '-out') {
      i += 1;
    } else {
      options.push(tokens[i]);
    }
  }
  return options;
}

test('the encrypted artifact goes from plan-prod to deploy-prod under one name and one path', () => {
  const upload = stepWith(jobLines('plan-prod'), /uses: actions\/upload-artifact@/);
  const download = stepWith(jobLines('deploy-prod'), /uses: actions\/download-artifact@/);
  assert.equal(stepValue(upload, 'name', 'with'), 'prod-plan');
  assert.equal(stepValue(download, 'name', 'with'), 'prod-plan');
  // upload-artifact and download-artifact take paths relative to the
  // workspace; defaults.run.working-directory applies to run steps only.
  assert.equal(stepValue(upload, 'path', 'with'), 'envs/prod/prod-plan.tar.gz.enc');
  assert.equal(stepValue(download, 'path', 'with'), 'envs/prod');
  assert.equal(stepValue(upload, 'retention-days', 'with'), '1');
  assert.ok(jobLines('deploy-prod').includes('        working-directory: envs/prod'));
  // Download from this run only, unpacked by the action, with the digest
  // check of the action left at its default (error).
  for (const key of ['artifact-ids', 'pattern', 'merge-multiple', 'run-id', 'github-token', 'repository', 'skip-decompress', 'digest-mismatch']) {
    assert.equal(stepValue(download, key, 'with'), undefined, `download-artifact must not set ${key}`);
  }
  assert.equal(stepValue(upload, 'overwrite', 'with'), undefined, 'an existing artifact of the same name makes the upload fail');
  assert.equal(stepValue(upload, 'archive', 'with'), undefined, 'the default archive: true keeps the file name');

  const decrypt = scriptLines(stepWith(jobLines('deploy-prod'), /openssl enc -d/));
  assert.match(decrypt[0], / -in prod-plan\.tar\.gz\.enc /, 'deploy-prod decrypts the downloaded file');
});

test('decryption uses the same cipher, key derivation and key as encryption', () => {
  const encrypt = scriptLines(stepWith(jobLines('plan-prod'), /openssl enc /)).find((l) => l.startsWith('openssl enc '));
  const decrypt = scriptLines(stepWith(jobLines('deploy-prod'), /openssl enc /)).find((l) => l.startsWith('openssl enc '));
  const encOptions = opensslOptions(encrypt).filter((o) => o !== '-salt');
  const decOptions = opensslOptions(decrypt).filter((o) => o !== '-d');
  assert.deepEqual(decOptions, encOptions, 'the same options on both sides, apart from -d and -salt');
  assert.ok(opensslOptions(encrypt).includes('-salt'));
  assert.ok(opensslOptions(decrypt).includes('-d'));
  assert.equal(opensslOptions(encrypt).includes('-d'), false);
  assert.deepEqual(encOptions, ['-aes-256-cbc', '-pbkdf2', '-pass', 'env:PLAN_ENCRYPTION_KEY']);
  // Both steps read the key from the same secret through the same variable.
  for (const [job, pattern] of [['plan-prod', /openssl enc -aes/], ['deploy-prod', /openssl enc -d/]]) {
    const step = stepWith(jobLines(job), pattern);
    assert.equal(stepValue(step, 'PLAN_ENCRYPTION_KEY', 'env'), '${{ secrets.PLAN_ENCRYPTION_KEY }}');
  }
});

test('the archive holds only tfplan and build, and is unpacked inside envs/prod', () => {
  const pack = scriptLines(stepWith(jobLines('plan-prod'), /tar -czf /));
  const unpack = scriptLines(stepWith(jobLines('deploy-prod'), /tar -xzf /));
  assert.ok(pack.includes('tar -czf prod-plan.tar.gz tfplan build'), 'relative names only');
  assert.ok(unpack.includes('tar -xzf prod-plan.tar.gz'), 'no target directory, so the working directory envs/prod');
  // GNU tar strips a leading / and refuses member names that leave the
  // working directory unless -P (--absolute-names) is given; -h follows
  // symbolic links (GNU tar manual, "Absolute File Names").
  const tarLines = all.map((l) => l.trim()).filter((l) => /^tar\s/.test(l));
  assert.equal(tarLines.length, 2);
  for (const line of tarLines) {
    assert.equal(/\s(-P|--absolute-names|-h|--dereference|-C|--directory)(\s|=|$)/.test(line), false, line);
  }
});

test('no plain plan leaves the runner', () => {
  const planProd = jobLines('plan-prod');
  const encrypt = stepWith(planProd, /openssl enc -aes/);
  const lines = scriptLines(encrypt);
  const opensslIndex = lines.findIndex((l) => l.startsWith('openssl enc '));
  const removeIndex = lines.indexOf('rm -f prod-plan.tar.gz tfplan');
  assert.ok(opensslIndex >= 0 && removeIndex > opensslIndex, 'the plain archive and plan are removed after the encryption');
  // The plain archive is never named by an uploading step.
  const uploads = all.filter((l) => /uses: actions\/(upload-artifact|cache)@/.test(l));
  assert.equal(uploads.length, 1, 'one upload and no cache in the workflow');
  const stepIndex = (pattern) => steps(planProd).findIndex((s) => s.some((l) => pattern.test(l)));
  assert.ok(stepIndex(/openssl enc -aes/) >= 0 && stepIndex(/openssl enc -aes/) < stepIndex(/upload-artifact@/), 'encrypt, then upload');
  for (const name of ['deploy-dev', 'deploy-prod']) {
    assert.equal(jobLines(name).some((l) => /upload-artifact@|cache@/.test(l)), false, `${name} uploads nothing`);
  }
  // deploy-prod removes the downloaded and the plain archive after unpacking.
  const unpack = scriptLines(stepWith(jobLines('deploy-prod'), /tar -xzf /));
  assert.ok(unpack.indexOf('rm -f prod-plan.tar.gz prod-plan.tar.gz.enc') > unpack.indexOf('tar -xzf prod-plan.tar.gz'));
});

test('every checkout runs the commit of the run without stored credentials', () => {
  for (const name of ['deploy-dev', 'plan-prod', 'deploy-prod']) {
    const checkout = stepWith(jobLines(name), /uses: actions\/checkout@/);
    assert.equal(stepValue(checkout, 'persist-credentials', 'with'), 'false', `${name}: persist-credentials: false`);
    for (const key of ['ref', 'repository', 'token', 'ssh-key']) {
      assert.equal(stepValue(checkout, key, 'with'), undefined, `${name}: checkout must not set ${key}`);
    }
  }
});

test('the helpers of this file read steps and values as expected', () => {
  const step = [
    '      - name: Upload',
    '        uses: actions/upload-artifact@abc # v1.0.0',
    '        with:',
    '          name: prod-plan',
    '          path: envs/prod/x.enc',
    '        env:',
    '          KEY: value',
  ];
  assert.equal(steps(step).length, 1);
  assert.equal(stepValue(step, 'name'), 'Upload');
  assert.equal(stepValue(step, 'name', 'with'), 'prod-plan');
  assert.equal(stepValue(step, 'path', 'with'), 'envs/prod/x.enc');
  assert.equal(stepValue(step, 'KEY', 'with'), undefined, 'a key under env: is not an input');
  assert.equal(stepValue(step, 'KEY', 'env'), 'value');
  assert.equal(stepValue(step, 'ref', 'with'), undefined);
  assert.deepEqual(opensslOptions('openssl enc -d -aes-256-cbc -in a -out b -pass env:K'), ['-d', '-aes-256-cbc', '-pass', 'env:K']);
});
