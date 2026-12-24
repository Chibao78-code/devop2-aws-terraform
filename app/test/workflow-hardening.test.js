'use strict';

// Hardening of the three workflows of .github/workflows, from the final
// review of the pipelines (Task 16). The workflows run only on GitHub, so
// these tests read them as text. They start no program and need no network.
//
// - The plans of pull requests (ci.yml) and of the drift check (drift.yml)
//   save nothing, so they run with -lock=false: a cancelled or timed-out run
//   cannot leave a state lock behind. The plan of prod and both deployments
//   of cd.yml keep the lock, because they save a plan or change AWS.
// - No workflow reads a role ARN from a repository variable. An ARN holds the
//   account ID, and the runner prints the evaluated inputs of a step at the
//   top of its public log, where a secret is masked and a variable is not
//   (GitHub docs, Variables). A job-level if cannot read secrets (Contexts
//   reference, "Context availability"), so the variable TF_STATE_BUCKET
//   switches the jobs on.
// - Every step that prints Terraform output read from AWS turns workflow
//   commands off around it with ::stop-commands:: and a random token, and
//   on again on every path (GitHub docs, Workflow commands, "Stopping and
//   starting workflow commands"). The runner treats a line that starts with
//   :: after its leading spaces as a command (actions/runner,
//   ActionCommand.TryParseV2), and a multi-line value in a plan prints one
//   line per line of the value.
// - No test hard-codes the commit SHA of an action, so a Dependabot update of
//   a pin keeps the required check green.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const repoRoot = path.join(__dirname, '..', '..');
const workflowsDir = path.join(repoRoot, '.github', 'workflows');
const workflows = {
  'ci.yml': path.join(workflowsDir, 'ci.yml'),
  'cd.yml': path.join(workflowsDir, 'cd.yml'),
  'drift.yml': path.join(workflowsDir, 'drift.yml'),
};

function read(file) {
  return fs.readFileSync(file).toString('utf8');
}

function lines(file) {
  return read(file).split('\n');
}

function indentOf(line) {
  return line.length - line.trimStart().length;
}

function jobNames(file) {
  const all = lines(file);
  const jobsIndex = all.indexOf('jobs:');
  assert.notEqual(jobsIndex, -1, `${path.basename(file)} must have a top-level jobs: key`);
  return all.slice(jobsIndex + 1)
    .filter((line) => /^ {2}[A-Za-z0-9_-]+:\s*$/.test(line))
    .map((line) => line.trim().replace(/:$/, ''));
}

// The lines of one job: from the line after "  <name>:" under "jobs:" to the
// next job or the end of the file.
function jobLines(file, name) {
  const all = lines(file);
  const jobsIndex = all.indexOf('jobs:');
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

// The folded job condition, joined as YAML folds it, or '' without one.
function jobCondition(job) {
  const index = job.indexOf('    if: >-');
  if (index === -1) {
    const inline = job.find((line) => /^ {4}if: /.test(line));
    return inline ? inline.replace(/^ {4}if: /, '').trim() : '';
  }
  const parts = [];
  for (let i = index + 1; i < job.length && (job[i].trim() === '' || indentOf(job[i]) > 4); i += 1) {
    parts.push(job[i].trim());
  }
  return parts.filter(Boolean).join(' ');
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

// The run script of a step (block or inline), or '' without one.
function scriptOf(step) {
  const index = step.findIndex((line) => /^ {8}run: /.test(line));
  if (index === -1) {
    return '';
  }
  const value = step[index].replace(/^ {8}run: /, '');
  if (!/^[|>][+-]?$/.test(value)) {
    return value;
  }
  const body = [];
  for (let i = index + 1; i < step.length; i += 1) {
    if (step[i].trim() !== '' && indentOf(step[i]) <= 8) {
      break;
    }
    body.push(step[i]);
  }
  return body.join('\n');
}

// Script lines without indentation, blank lines and comments.
function codeLines(script) {
  return script.split('\n').map((line) => line.trim()).filter((line) => line !== '' && !line.startsWith('#'));
}

// Every step of every job, as { file, job, step, code }.
function allSteps() {
  const result = [];
  for (const [file, filePath] of Object.entries(workflows)) {
    for (const job of jobNames(filePath)) {
      for (const step of steps(jobLines(filePath, job))) {
        result.push({ file, job, step, code: codeLines(scriptOf(step)) });
      }
    }
  }
  return result;
}

const terraformRun = /^terraform (plan|apply) /;

test('the helpers read jobs, conditions, steps and scripts', () => {
  const job = [
    '    if: >-',
    "      vars.A != '' &&",
    "      github.ref == 'refs/heads/main'",
    '    steps:',
    '      - name: One',
    '        run: |',
    '          # a comment',
    '          echo one',
    '',
    '          echo two',
    '      - name: Two',
    '        run: echo three',
  ];
  assert.equal(jobCondition(job), "vars.A != '' && github.ref == 'refs/heads/main'");
  assert.equal(steps(job).length, 2);
  assert.deepEqual(codeLines(scriptOf(steps(job)[0])), ['echo one', 'echo two']);
  assert.equal(scriptOf(steps(job)[1]), 'echo three');
});

test('the plans of pull requests and of the drift check take no lock; the prod plan and both deployments keep it', () => {
  const commands = {};
  for (const { file, code } of allSteps()) {
    for (const line of code.filter((l) => terraformRun.test(l))) {
      (commands[file] = commands[file] || []).push(line);
    }
  }
  assert.equal(commands['ci.yml'].length, 1, 'ci.yml: one plan');
  assert.equal(commands['drift.yml'].length, 1, 'drift.yml: one plan');
  assert.equal(commands['cd.yml'].length, 4, 'cd.yml: plan and deployment of dev, plan and deployment of prod');
  for (const file of ['ci.yml', 'drift.yml']) {
    for (const line of commands[file]) {
      assert.ok(line.split(/\s+/).includes('-lock=false'), `${file}: ${line}`);
      assert.equal(/-lock-timeout|-out=/.test(line), false, `${file}: a plan without a lock saves no file and sets no lock timeout: ${line}`);
    }
  }
  for (const line of commands['cd.yml']) {
    assert.ok(line.split(/\s+/).includes('-lock-timeout=60s'), `cd.yml keeps the lock: ${line}`);
    assert.equal(/-lock=false/.test(line), false, `cd.yml: ${line}`);
  }
});

test('no workflow reads a role ARN, or any variable other than TF_STATE_BUCKET and DEV_AUTO_APPLY, from vars', () => {
  for (const [file, filePath] of Object.entries(workflows)) {
    const text = read(filePath);
    assert.equal(/vars\.[A-Za-z0-9_]*_ARN\b/.test(text), false, `${file} reads an ARN from a repository variable`);
    const names = [...text.matchAll(/vars\.([A-Za-z0-9_]+)/g)].map((m) => m[1]);
    for (const name of names) {
      assert.ok(['TF_STATE_BUCKET', 'DEV_AUTO_APPLY'].includes(name), `${file}: vars.${name}`);
    }
  }
});

test('every job that assumes a role reads its ARN from the repository secret of that role', () => {
  const expected = {
    'ci.yml': { plan: 'AWS_PLAN_ROLE_ARN' },
    'cd.yml': { 'deploy-dev': 'AWS_APPLY_DEV_ROLE_ARN', 'plan-prod': 'AWS_PLAN_ROLE_ARN', 'deploy-prod': 'AWS_APPLY_PROD_ROLE_ARN' },
    'drift.yml': { drift: 'AWS_PLAN_ROLE_ARN' },
  };
  for (const [file, filePath] of Object.entries(workflows)) {
    const found = {};
    for (const job of jobNames(filePath)) {
      const roleLines = jobLines(filePath, job).filter((line) => /role-to-assume:/.test(line));
      if (roleLines.length === 0) {
        continue;
      }
      assert.equal(roleLines.length, 1, `${file} ${job}: one role`);
      const match = /^ {10}role-to-assume: \$\{\{ secrets\.([A-Z_]+) \}\}$/.exec(roleLines[0]);
      assert.ok(match, `${file} ${job}: role-to-assume must be a secret: ${roleLines[0].trim()}`);
      found[job] = match[1];
    }
    assert.deepEqual(found, expected[file], file);
  }
});

test('no job condition reads a secret, and TF_STATE_BUCKET switches on every job that assumes a role', () => {
  for (const [file, filePath] of Object.entries(workflows)) {
    for (const job of jobNames(filePath)) {
      const body = jobLines(filePath, job);
      const condition = jobCondition(body);
      assert.equal(/secrets\./.test(condition), false, `${file} ${job}: a job-level if cannot read secrets`);
      if (body.some((line) => /role-to-assume:/.test(line))) {
        assert.ok(condition.includes("vars.TF_STATE_BUCKET != ''"), `${file} ${job}: ${condition}`);
      }
    }
  }
  assert.ok(jobCondition(jobLines(workflows['cd.yml'], 'deploy-dev')).includes("vars.DEV_AUTO_APPLY == 'true'"),
    'deploy-dev still waits for the cost switch');
});

test('secrets reach a step only through with or env, and only the role ARNs and the plan key are read', () => {
  for (const [file, filePath] of Object.entries(workflows)) {
    const all = lines(filePath);
    for (const [index, line] of all.entries()) {
      if (!/secrets\./.test(line) || line.trim().startsWith('#')) {
        continue;
      }
      const match = /^ {10}(role-to-assume|PLAN_ENCRYPTION_KEY): \$\{\{ secrets\.([A-Z_]+) \}\}$/.exec(line);
      assert.ok(match, `${file}:${index + 1}: ${line.trim()}`);
      if (match[1] === 'PLAN_ENCRYPTION_KEY') {
        assert.equal(match[2], 'PLAN_ENCRYPTION_KEY');
      } else {
        assert.match(match[2], /^AWS_(PLAN|APPLY_DEV|APPLY_PROD)_ROLE_ARN$/);
      }
    }
  }
});

test('every step that prints Terraform output turns workflow commands off around it, and on again on every path', () => {
  let checked = 0;
  for (const { file, job, step, code } of allSteps()) {
    const tf = code.findIndex((l) => terraformRun.test(l));
    const where = `${file} ${job} "${step[0].trim()}"`;
    if (tf === -1) {
      assert.equal(code.some((l) => /stop-commands/.test(l)), false, `${where}: stop-commands only around Terraform`);
      continue;
    }
    checked += 1;
    const tokenLine = code.indexOf('stop_token="$(openssl rand -hex 16)"');
    const stop = code.indexOf('echo "::stop-commands::${stop_token}"');
    const resume = code.indexOf('echo "::${stop_token}::"');
    assert.ok(tokenLine >= 0 && tokenLine < stop && stop < tf && tf < resume,
      `${where}: a random token, stop-commands, Terraform, then the token again`);
    assert.equal(code.filter((l) => /stop-commands|stop_token/.test(l)).length, 3, `${where}: one stop and one resume`);
    const between = code.slice(stop + 1, resume);
    // bash -e would end the script at a failed Terraform before the resume,
    // and the runner keeps commands off for the rest of the job until the
    // token arrives (actions/runner, ActionCommandManager). So the exit code
    // of Terraform is caught, and the script ends only after the resume.
    assert.equal(between.some((l) => /(^|[;&|]\s*)exit\b/.test(l)), false, `${where}: no exit before the resume`);
    const caught = /\|\| exit_code=\$\?$/.test(code[tf]) ||
      (code[tf - 1] === 'set +e' && code[tf + 1] === 'exit_code="${PIPESTATUS[0]}"' && between.includes('set -e'));
    assert.ok(caught, `${where}: the exit code of Terraform is caught: ${code[tf]}`);
    assert.equal(between.some((l) => /::(error|warning|notice|add-mask|debug|group)/.test(l)), false,
      `${where}: workflow commands only after the resume`);
    if (!code.slice(resume + 1).some((l) => /^case "\$\{exit_code\}" in$/.test(l))) {
      assert.equal(code[code.length - 1], 'exit "${exit_code}"', `${where}: the step ends with the exit code of Terraform`);
    }
  }
  assert.equal(checked, 6, 'the plans of ci.yml and drift.yml, and the two plans and two deployments of cd.yml');
});

test('no workflow traps signals, and cd.yml does not claim that a deployment is never cancelled', () => {
  for (const { file, job, code } of allSteps()) {
    assert.equal(code.some((l) => /^trap\b/.test(l)), false, `${file} ${job}: no trap`);
  }
  const cd = read(workflows['cd.yml']);
  assert.equal(/never cancelled half-way/.test(cd), false, 'a manual cancel or timeout-minutes can cancel a deployment');
  assert.ok(cd.includes('A deployment job was cancelled or timed out (Task 16)'), 'cd.yml points to the runbook section');
});

test('the comments of ci.yml do not promise the same dependency versions as a local run', () => {
  const ci = read(workflows['ci.yml']);
  assert.equal(/green local run means a green CI run/.test(ci), false);
  assert.match(ci, /no lock file/, 'ci.yml says that the modules have no lock file in Git');
  assert.match(ci, /dependencies of Checkov/, 'ci.yml says that pip resolves the dependencies of Checkov on every run');
});

// --- Action pins ---------------------------------------------------------------

// The pin rules of the workflow tests: a full 40-character SHA, the release
// tag in a comment, and one SHA per action in every workflow.
function pinProblems(texts) {
  const problems = [];
  const shaOf = new Map();
  for (const [file, text] of Object.entries(texts)) {
    for (const line of text.split('\n').filter((l) => /^\s*(-\s+)?uses:/.test(l))) {
      const match = /^\s*(?:-\s+)?uses:\s*([A-Za-z0-9_.-]+\/[A-Za-z0-9_.\/-]+)@([0-9a-f]{40}) # v[0-9]+\.[0-9]+\.[0-9]+$/.exec(line);
      if (!match) {
        problems.push(`${file}: not pinned: ${line.trim()}`);
        continue;
      }
      if (shaOf.has(match[1]) && shaOf.get(match[1]) !== match[2]) {
        problems.push(`${file}: ${match[1]} differs from another pin`);
      }
      shaOf.set(match[1], match[2]);
    }
  }
  return problems;
}

// What a Dependabot pull request does: a new SHA and a new tag for one action
// in every workflow that uses it.
function bump(texts, action, sha, version) {
  const result = {};
  for (const [file, text] of Object.entries(texts)) {
    result[file] = text.replace(new RegExp(`(uses: ${action.replace('/', '\\/')})@[0-9a-f]{40} # v\\S+`, 'g'), `$1@${sha} # ${version}`);
  }
  return result;
}

test('a Dependabot update of any pinned action keeps the pin rules green', () => {
  const texts = Object.fromEntries(Object.entries(workflows).map(([file, filePath]) => [file, read(filePath)]));
  assert.deepEqual(pinProblems(texts), []);
  const newSha = '0123456789abcdef'.repeat(3).slice(0, 40);
  const actions = new Set(Object.values(texts).flatMap((text) => [...text.matchAll(/uses: ([A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+)@/g)].map((m) => m[1])));
  assert.ok(actions.size >= 8, 'every action of the three workflows');
  for (const action of actions) {
    const bumped = bump(texts, action, newSha, 'v99.1.0');
    assert.notDeepEqual(bumped, texts, `the bump of ${action} changes the text`);
    assert.deepEqual(pinProblems(bumped), [], action);
  }
  // Positive control: a short SHA and an update of only one workflow fail.
  assert.equal(pinProblems({ x: '      - uses: actions/checkout@abc123 # v1.0.0' }).length, 1);
  const half = { ...texts, 'cd.yml': bump({ 'cd.yml': texts['cd.yml'] }, 'actions/checkout', newSha, 'v99.1.0')['cd.yml'] };
  assert.ok(pinProblems(half).length > 0, 'one action with two SHAs');
});

test('no test hard-codes a 40-character commit SHA, so a Dependabot update does not fail node --test', () => {
  const problems = [];
  for (const name of fs.readdirSync(__dirname).filter((f) => f.endsWith('.js')).sort()) {
    const text = read(path.join(__dirname, name));
    for (const match of text.matchAll(/(?<![0-9a-f])[0-9a-f]{40}(?![0-9a-f])/g)) {
      problems.push(`${name}: ${match[0].slice(0, 8)}...`);
    }
  }
  assert.deepEqual(problems, []);
});
