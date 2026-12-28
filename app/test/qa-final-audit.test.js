'use strict';

// QA tests for the fixes of the final audit (tester, docs/qa/review-final-audit.md).
// They cover what the tests of the fixes leave open:
//
// - no if of any job or step reads a secret (a job or step condition cannot
//   read secrets, GitHub docs, Contexts reference, "Context availability");
// - TF_STATE_BUCKET is a top-level term of the && chain of every job that
//   assumes a role, so an unset variable skips the job whatever the other
//   terms say; deploy-dev also keeps DEV_AUTO_APPLY that way;
// - the retry loop of the release download in the user data, read as bash
//   under set -euo pipefail: no arithmetic command that returns 1 when its
//   value is 0, set -e and the ERR trap before the loop, exit 1 only after
//   the last attempt, and a model of the loop that counts the attempts;
// - the published documents that still contradict the fixes (known problems
//   RA-01 to RA-03 of the review), so a new contradiction fails, and a fixed
//   one fails until its entry is removed here.
//
// The files are read as text; no program is started and no network is used.
// This file is ASCII only.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const repoRoot = path.join(__dirname, '..', '..');

function read(relative) {
  return fs.readFileSync(path.join(repoRoot, relative)).toString('utf8');
}

function lines(text) {
  return text.replace(/\r/g, '').split('\n');
}

const workflowFiles = ['.github/workflows/ci.yml', '.github/workflows/cd.yml', '.github/workflows/drift.yml'];

// --- Workflow conditions ------------------------------------------------------

// Every if of a workflow, job level or step level, as one string. A folded
// scalar (if: >-) is joined as YAML folds it.
function ifConditions(text) {
  const all = lines(text);
  const result = [];
  all.forEach((line, index) => {
    const match = /^(\s*)(?:-\s+)?if:\s*(.*)$/.exec(line);
    if (!match || line.trim().startsWith('#')) {
      return;
    }
    const indent = match[1].length;
    let value = match[2].trim();
    if (/^[>|][+-]?$/.test(value)) {
      const parts = [];
      for (let i = index + 1; i < all.length; i += 1) {
        if (all[i].trim() !== '' && all[i].length - all[i].trimStart().length <= indent) {
          break;
        }
        parts.push(all[i].trim());
      }
      value = parts.filter(Boolean).join(' ');
    }
    result.push({ line: index + 1, indent, value });
  });
  return result;
}

// The terms of the top-level && chain of an expression: && inside
// parentheses or quotes does not split.
function topLevelTerms(expression) {
  const terms = [];
  let depth = 0;
  let quote = false;
  let current = '';
  for (let i = 0; i < expression.length; i += 1) {
    const c = expression[i];
    if (c === "'") {
      quote = !quote;
    } else if (!quote && c === '(') {
      depth += 1;
    } else if (!quote && c === ')') {
      depth -= 1;
    } else if (!quote && depth === 0 && expression.startsWith('&&', i)) {
      terms.push(current.trim());
      current = '';
      i += 1;
      continue;
    } else if (!quote && depth === 0 && expression.startsWith('||', i)) {
      // A top-level || makes the whole expression one term.
      return [expression.trim()];
    }
    current += c;
  }
  terms.push(current.trim());
  return terms;
}

// The job-level if of each job that assumes a role, keyed by job name.
function roleJobConditions(file) {
  const all = lines(read(file));
  const jobsIndex = all.indexOf('jobs:');
  const result = {};
  let job = null;
  let hasRole = false;
  let condition = '';
  const flush = () => {
    if (job && hasRole) {
      result[job] = condition;
    }
  };
  for (let i = jobsIndex + 1; i < all.length; i += 1) {
    const header = /^ {2}([A-Za-z0-9_-]+):\s*$/.exec(all[i]);
    if (header) {
      flush();
      job = header[1];
      hasRole = false;
      condition = '';
      continue;
    }
    if (/^ {10}role-to-assume:/.test(all[i])) {
      hasRole = true;
    }
  }
  flush();
  for (const c of ifConditions(read(file)).filter((x) => x.indent === 4)) {
    // Assign each job-level if to the job above it.
    let name = null;
    for (let i = c.line - 1; i > jobsIndex; i -= 1) {
      const header = /^ {2}([A-Za-z0-9_-]+):\s*$/.exec(all[i - 1]);
      if (header) {
        name = header[1];
        break;
      }
    }
    if (name && name in result) {
      result[name] = c.value;
    }
  }
  return result;
}

test('no if of any job or step in the three workflows reads a secret', () => {
  let count = 0;
  for (const file of workflowFiles) {
    for (const c of ifConditions(read(file))) {
      count += 1;
      assert.equal(/secrets\./.test(c.value), false, `${file}:${c.line}: ${c.value}`);
    }
  }
  assert.ok(count >= 10, `found ${count} if conditions`);
});

test('TF_STATE_BUCKET is a top-level && term of every job that assumes a role, and DEV_AUTO_APPLY of deploy-dev', () => {
  const expectedJobs = {
    '.github/workflows/ci.yml': ['plan'],
    '.github/workflows/cd.yml': ['deploy-dev', 'plan-prod', 'deploy-prod'],
    '.github/workflows/drift.yml': ['drift'],
  };
  for (const file of workflowFiles) {
    const conditions = roleJobConditions(file);
    assert.deepEqual(Object.keys(conditions).sort(), expectedJobs[file].slice().sort(), file);
    for (const [job, condition] of Object.entries(conditions)) {
      const terms = topLevelTerms(condition);
      assert.ok(terms.includes("vars.TF_STATE_BUCKET != ''"), `${file} ${job}: ${condition}`);
      if (job === 'deploy-dev') {
        assert.ok(terms.includes("vars.DEV_AUTO_APPLY == 'true'"), `${file} ${job}: ${condition}`);
      }
    }
  }
  // Positive control: a top-level || or a switch inside parentheses is not a
  // top-level term, and && inside quotes does not split.
  assert.deepEqual(topLevelTerms("a == 'x' || vars.TF_STATE_BUCKET != ''"), ["a == 'x' || vars.TF_STATE_BUCKET != ''"]);
  assert.deepEqual(topLevelTerms("(a || vars.TF_STATE_BUCKET != '') && b"), ["(a || vars.TF_STATE_BUCKET != '')", 'b']);
  assert.deepEqual(topLevelTerms("a == 'p && q' && b"), ["a == 'p && q'", 'b']);
});

// --- User data retry loop -----------------------------------------------------

const userData = lines(read('modules/compute/templates/user_data.sh.tftpl'));

function indexOfLine(pattern) {
  return userData.findIndex((line) => pattern.test(line));
}

test('the user data has no arithmetic command that set -e would stop at', () => {
  // ((expr)) and let return 1 when the value is 0, so ((attempt++)) with
  // attempt=0 would end the script under set -e (bash manual, "Shell
  // Arithmetic" and "The Set Builtin"). An assignment with $(( )) returns 0.
  const code = userData.filter((line) => !line.trim().startsWith('#'));
  assert.equal(code.some((line) => /(^|[;&|]\s*)\(\(/.test(line.trim())), false, 'no (( )) command');
  assert.equal(code.some((line) => /(^|[;&|]\s*)(let|expr)\s/.test(line.trim())), false, 'no let or expr');
  assert.ok(code.includes('  attempt=$((attempt + 1))'), 'the counter grows by an assignment');
});

test('set -euo pipefail and the ERR trap come before the loop, and exit 1 only after the last attempt', () => {
  const setE = userData.indexOf('set -euo pipefail');
  const trap = indexOfLine(/^trap '.*' ERR$/);
  const start = indexOfLine(/^until aws s3 cp /);
  const end = userData.findIndex((line, i) => i > start && line === 'done');
  assert.ok(setE >= 0 && setE < trap && trap < start && start < end, 'set -e, trap, loop');
  assert.equal(userData.filter((line) => /^until /.test(line)).length, 1, 'one until loop');
  assert.equal(userData[start - 2], 'attempt=1');
  assert.equal(userData[start - 1], 'max_attempts=5');
  const body = userData.slice(start + 1, end);
  assert.deepEqual(body, [
    '  if [ "$attempt" -ge "$max_attempts" ]; then',
    '    log "release download failed $attempt times, giving up"',
    '    exit 1',
    '  fi',
    '  log "release download attempt $attempt of $max_attempts failed, retrying in 10 seconds"',
    '  attempt=$((attempt + 1))',
    '  sleep 10',
  ]);
  // The only exit of the script is the one after the last attempt.
  assert.deepEqual(userData.map((l, i) => ({ l: l.trim(), i })).filter(({ l }) => /^exit\b/.test(l)).map(({ i }) => i), [start + 3]);
});

// A model of the loop: the condition is the download; the body runs after a
// failed download. Numbers come from the template, so a change of the start
// value, the limit or the comparison changes the model.
function runLoop(failures) {
  const initial = Number(/^attempt=(\d+)$/.exec(userData[indexOfLine(/^attempt=\d+$/)])[1]);
  const limit = Number(/^max_attempts=(\d+)$/.exec(userData[indexOfLine(/^max_attempts=\d+$/)])[1]);
  assert.ok(userData.includes('  if [ "$attempt" -ge "$max_attempts" ]; then'));
  let attempt = initial;
  let downloads = 0;
  let sleeps = 0;
  for (;;) {
    downloads += 1;
    if (downloads > failures) {
      return { downloads, sleeps, exitCode: null };
    }
    if (attempt >= limit) {
      return { downloads, sleeps, exitCode: 1 };
    }
    attempt += 1;
    sleeps += 1;
  }
}

test('the download runs at most 5 times, 10 seconds apart, and the boot fails after the fifth failure', () => {
  assert.deepEqual(runLoop(0), { downloads: 1, sleeps: 0, exitCode: null });
  assert.deepEqual(runLoop(1), { downloads: 2, sleeps: 1, exitCode: null });
  assert.deepEqual(runLoop(4), { downloads: 5, sleeps: 4, exitCode: null });
  assert.deepEqual(runLoop(5), { downloads: 5, sleeps: 4, exitCode: 1 });
  assert.deepEqual(runLoop(100), { downloads: 5, sleeps: 4, exitCode: 1 });
});

// --- Published documents that still contradict the fixes ----------------------

const ignoredNames = new Set(['.git', '.terraform', 'build', 'node_modules', '.idea']);
const ignoredFiles = new Set(['docs/plan.md', 'docs/handoff.md', 'docs/owner-steps.md']);

function walk(relativeDir, predicate, out = []) {
  const absolute = path.join(repoRoot, relativeDir);
  if (!fs.existsSync(absolute)) {
    return out;
  }
  for (const entry of fs.readdirSync(absolute, { withFileTypes: true })) {
    if (ignoredNames.has(entry.name)) {
      continue;
    }
    const relative = relativeDir === '' ? entry.name : `${relativeDir}/${entry.name}`;
    if (entry.isDirectory()) {
      walk(relative, predicate, out);
    } else if (!ignoredFiles.has(relative) && predicate(relative)) {
      out.push(relative);
    }
  }
  return out.sort();
}

// What a reader of the repository sees, without the QA reviews (they quote
// the old state on purpose), the tests and the agent kit.
function publishedFiles() {
  return walk('', (f) => !f.startsWith('docs/qa/') && !f.startsWith('app/test/') && !f.startsWith('agent-kit/') &&
    /\.(md|tf|yml|ps1|hcl|tftpl|js)$/.test(f));
}

const contradictions = {
  // R4-03: the role ARNs are repository secrets.
  'role ARN as repository variable': /repository variables? `?AWS_[A-Z_]*_ROLE_ARN|role ARNs? (live|lives|are stored|is stored) in (GitHub )?repository variables|vars\.AWS_[A-Z_]*_ROLE_ARN/i,
  // R1-01: the alarm is low-healthy-hosts.
  'old alarm name': /devop2-(dev|prod|<env>)-unhealthy-hosts|unhealthy_hosts\s*=|\["unhealthy_hosts"\]/,
  // R4-01: the plans of pull requests and of the drift check take no lock.
  'old drift lock timeout': /-lock-timeout=5m/,
  // R3-01: the backend blocks set no encrypt.
  'backend with encrypt = true': /`use_lockfile = true` and `encrypt = true`|^\s*encrypt\s*=\s*true\s*$/,
};

// Lines that quote the old state as history, by file and text.
const history = [
  { file: 'docs/learning/task-12.md', text: '(`UnHealthyHostCount` t' },
];

// Known problems of the review. Remove an entry when its line is fixed.
const knownProblems = [
  'role ARN as repository variable: bootstrap/outputs.tf: Store it only in the GitHub repository variable AWS_PLAN_ROLE_ARN', // RA-01
  'role ARN as repository variable: bootstrap/outputs.tf: Store it only in the GitHub repository variable AWS_APPLY_DEV_ROLE_ARN', // RA-01
  'role ARN as repository variable: bootstrap/outputs.tf: Store it only in the GitHub repository variable AWS_APPLY_PROD_ROLE_ARN', // RA-01
  'role ARN as repository variable: docs/conventions.md: CI role ARNs live in GitHub repository variables', // RA-02
  'backend with encrypt = true: docs/backlog/task-03.md: `use_lockfile = true` and `encrypt = true`', // RA-03
];

function contradictionsOf(fileTexts) {
  const found = [];
  for (const [file, text] of fileTexts) {
    for (const line of lines(text)) {
      for (const [name, pattern] of Object.entries(contradictions)) {
        if (!pattern.test(line)) {
          continue;
        }
        if (history.some((h) => h.file === file && line.includes(h.text))) {
          continue;
        }
        found.push({ name, file, line });
      }
    }
  }
  return found;
}

function matchesKnown(item) {
  return knownProblems.find((k) => {
    const [name, file, ...rest] = k.split(': ');
    return name === item.name && file === item.file && item.line.includes(rest.join(': '));
  });
}

test('no published file contradicts the fixes, apart from the known problems RA-01 to RA-03', () => {
  const files = publishedFiles();
  assert.ok(files.includes('docs/runbook.md') && files.includes('bootstrap/outputs.tf') && files.includes('.github/workflows/cd.yml'));
  const found = contradictionsOf(files.map((f) => [f, read(f)]));
  const unknown = found.filter((item) => !matchesKnown(item)).map((item) => `${item.name}: ${item.file}: ${item.line.trim()}`);
  assert.deepEqual(unknown, []);
  const stale = knownProblems.filter((k) => !found.some((item) => matchesKnown(item) === k));
  assert.deepEqual(stale, [], 'a known problem is fixed: remove its entry');
});

test('positive control: each contradiction pattern finds its old text', () => {
  const samples = [
    ['x.md', '| `AWS_PLAN_ROLE_ARN` | set the repository variable `AWS_PLAN_ROLE_ARN` |'],
    ['x.yml', '          role-to-assume: ${{ vars.AWS_PLAN_ROLE_ARN }}'],
    ['x.md', 'The alarm `devop2-dev-unhealthy-hosts` fires.'],
    ['x.tf', '    unhealthy_hosts = {'],
    ['x.yml', 'terraform plan -detailed-exitcode -lock-timeout=5m'],
    ['x.tf', '    encrypt      = true'],
  ];
  const found = contradictionsOf(samples);
  assert.equal(found.length, samples.length, JSON.stringify(found));
  // The current text does not match.
  const current = [
    ['x.md', 'The role ARN is the repository secret `AWS_PLAN_ROLE_ARN`.'],
    ['x.md', 'The alarm `devop2-dev-low-healthy-hosts` fires.'],
    ['x.yml', 'terraform plan -detailed-exitcode -no-color -input=false -lock=false | tee plan.txt'],
    ['x.tf', '  # With encrypt = true and no kms_key_id,'],
  ];
  assert.deepEqual(contradictionsOf(current), []);
});
