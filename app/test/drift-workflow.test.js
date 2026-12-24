'use strict';

// Task 15: .github/workflows/drift.yml runs only on GitHub, so these tests
// read it as text and check the rules of the backlog: the triggers (a daily
// schedule and a manual run without inputs), the permissions of the job, the
// condition, the matrix and the concurrency group, every action pinned to a
// full commit SHA, no ${{ }} expression inside a run script, the skip of an
// empty state, the plan with -detailed-exitcode and its three exit codes, the
// issue "Drift detected: <env>" built from a masked plan, and no step that
// closes an issue. They start no program and need no network.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const repoRoot = path.join(__dirname, '..', '..');
const workflowsDir = path.join(repoRoot, '.github', 'workflows');
const driftPath = path.join(workflowsDir, 'drift.yml');
const ciPath = path.join(workflowsDir, 'ci.yml');
const cdPath = path.join(workflowsDir, 'cd.yml');
const runbookPath = path.join(repoRoot, 'docs', 'runbook.md');

// GitHub refuses an issue body or a comment longer than 65536 characters
// ("Body is too long (maximum is 65536 characters)", the error of the REST
// API; the REST documentation does not list the limit).
const issueBodyLimitCharacters = 65536;

function lines(file = driftPath) {
  return fs.readFileSync(file).toString('utf8').split('\n');
}

function indentOf(line) {
  return line.length - line.trimStart().length;
}

// The lines of one job: from the line after "  <name>:" under "jobs:" to the
// next job or the end of the file.
function jobLines(name, file = driftPath) {
  const all = lines(file);
  const jobsIndex = all.findIndex((line) => line === 'jobs:');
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

function jobNames(file = driftPath) {
  const all = lines(file);
  const jobsIndex = all.findIndex((line) => line === 'jobs:');
  return all.slice(jobsIndex + 1)
    .filter((line) => /^ {2}[A-Za-z0-9_-]+:\s*$/.test(line))
    .map((line) => line.trim().replace(/:$/, ''));
}

// The child lines of a mapping key, without comments and blank lines.
function childLines(all, keyLine) {
  const start = all.indexOf(keyLine);
  assert.notEqual(start, -1, `line not found: ${keyLine}`);
  const keyIndent = indentOf(keyLine);
  const result = [];
  for (let i = start + 1; i < all.length; i += 1) {
    if (all[i].trim() === '') {
      continue;
    }
    if (indentOf(all[i]) <= keyIndent) {
      break;
    }
    if (all[i].trim().startsWith('#')) {
      continue;
    }
    result.push(all[i]);
  }
  return result;
}

// Every run script of the given lines, as { line, text }. A "run:" key with
// no value is the mapping jobs.<job_id>.defaults.run, not a script.
function runScripts(all) {
  const scripts = [];
  for (let i = 0; i < all.length; i += 1) {
    const match = /^(\s*)(-\s+)?run:\s*(.*)$/.exec(all[i]);
    if (!match) {
      continue;
    }
    const value = match[3].trim();
    if (value === '') {
      continue;
    }
    const keyColumn = match[1].length + (match[2] ? match[2].length : 0);
    if (/^[|>][+-]?$/.test(value)) {
      const body = [];
      for (let j = i + 1; j < all.length; j += 1) {
        if (all[j].trim() !== '' && indentOf(all[j]) <= keyColumn) {
          break;
        }
        body.push(all[j]);
      }
      scripts.push({ line: i + 1, text: body.join('\n') });
    } else {
      scripts.push({ line: i + 1, text: value });
    }
  }
  return scripts;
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

function stepIndex(job, pattern) {
  return steps(job).findIndex((step) => step.some((line) => pattern.test(line)));
}

function stepWith(pattern) {
  const job = jobLines('drift');
  const index = stepIndex(job, pattern);
  assert.notEqual(index, -1, `no step matches ${pattern}`);
  return steps(job)[index];
}

function scriptOf(step) {
  const scripts = runScripts(step);
  assert.equal(scripts.length, 1, 'one run script per step');
  return scripts[0].text;
}

function scriptLines(script) {
  return script.split('\n').map((l) => l.trim()).filter((l) => l !== '' && !l.startsWith('#'));
}

// The text of one branch of a case statement: from the line "<label>)" to
// the line that ends with ";;".
function caseBranch(script, label) {
  const all = scriptLines(script);
  const start = all.findIndex((l) => l.startsWith(`${label})`));
  assert.notEqual(start, -1, `case branch ${label}) not found`);
  const end = all.findIndex((l, i) => i >= start && l.endsWith(';;'));
  assert.notEqual(end, -1, `case branch ${label}) has no ;;`);
  return all.slice(start, end + 1).join('\n');
}

// The sed command of a script.
function sedPattern(scriptText) {
  const match = /^\s*sed -E 's\/([^/]*)\/([^/]*)\/g' (\S+) > (\S+)$/m.exec(scriptText);
  assert.ok(match, 'one sed -E substitution with the g flag');
  return { pattern: match[1], replacement: match[2], input: match[3], output: match[4] };
}

test('the helpers find scripts, steps and case branches', () => {
  const sample = [
    '    defaults:',
    '      run:',
    '        shell: bash',
    '    steps:',
    '      - name: Inline',
    '        run: echo "${{ vars.X }}"',
    '      - run: |',
    '          case "${x}" in',
    '            0) echo zero ;;',
    '            2)',
    '              echo two',
    '              ;;',
    '            *) exit 1 ;;',
    '          esac',
    '      - name: After',
    '        env:',
    '          X: ${{ vars.X }}',
  ];
  const scripts = runScripts(sample);
  assert.equal(scripts.length, 2);
  assert.equal(scripts[0].text, 'echo "${{ vars.X }}"');
  assert.equal(scripts[1].text.includes('X: ${{ vars.X }}'), false, 'the block ends at the next key');
  assert.equal(steps(sample.slice(3)).length, 3);
  assert.equal(caseBranch(scripts[1].text, '0'), '0) echo zero ;;');
  assert.equal(caseBranch(scripts[1].text, '2'), '2)\necho two\n;;');
  assert.equal(caseBranch(scripts[1].text, '*'), '*) exit 1 ;;');
});

test('drift.yml is ASCII only, uses LF line endings and holds no account ID', () => {
  const bytes = fs.readFileSync(driftPath);
  const offending = [];
  bytes.forEach((byte, index) => {
    if (byte > 0x7e || (byte < 0x20 && byte !== 0x0a)) {
      offending.push(index);
    }
  });
  assert.deepEqual(offending, [], 'every byte must be printable ASCII or LF (no tab, no CR)');
  const text = bytes.toString('utf8').replace(/@[0-9a-f]{40}/g, '@SHA');
  assert.equal(/[0-9]{4}-?[0-9]{4}-?[0-9]{4}/.test(text), false, 'no account ID may be written into the workflow');
  assert.equal(/arn:aws:iam::/.test(text), false, 'the role ARN comes from a repository secret');
});

test('the only triggers are a daily schedule at 01:17 UTC and a manual run without inputs', () => {
  const all = lines();
  const keys = childLines(all, 'on:').map((line) => line.trim());
  // Minute 17, not 0: GitHub names the start of every hour as a high-load
  // time, when scheduled runs can be delayed and queued jobs dropped.
  assert.deepEqual(keys, [
    'schedule:',
    '- cron: "17 1 * * *"',
    'workflow_dispatch:',
  ]);
  assert.equal(all.some((line) => /^ {2}(push|pull_request|pull_request_target|workflow_run|issue_comment|issues|repository_dispatch|workflow_call):/.test(line)), false,
    'no other trigger');
  assert.equal(all.some((line) => /^\s*inputs:|inputs\./.test(line)), false, 'the manual run has no inputs');
  assert.equal(all.some((line) => /checkov:skip/.test(line)), false, 'no Checkov skip in drift.yml');
});

test('the workflow has one job, drift, that plans dev and prod with fail-fast off', () => {
  assert.deepEqual(jobNames(), ['drift']);
  const job = jobLines('drift');
  assert.deepEqual(childLines(job, '    strategy:').map((l) => l.trim()), [
    'fail-fast: false',
    'matrix:',
    'env: [dev, prod]',
  ]);
  assert.ok(job.includes('    runs-on: ubuntu-26.04'), 'the same runner image as ci.yml and cd.yml');
  assert.ok(job.some((line) => /^ {4}timeout-minutes: [0-9]+$/.test(line)), 'a job timeout');
});

test('the workflow token reads only; the job adds id-token: write and issues: write', () => {
  const all = lines();
  assert.deepEqual(childLines(all, 'permissions:').map((l) => l.trim()), ['contents: read']);
  assert.deepEqual(childLines(jobLines('drift'), '    permissions:').map((l) => l.trim()).sort(),
    ['contents: read', 'id-token: write', 'issues: write']);
  const writes = all.filter((line) => /^\s*[a-z-]+:\s*write\s*$/.test(line)).map((l) => l.trim()).sort();
  assert.deepEqual(writes, ['id-token: write', 'issues: write'], 'no other write permission');
});

test('the job runs only on main and only when the state bucket variable is set', () => {
  const job = jobLines('drift');
  assert.ok(job.includes('    if: >-'), 'a folded if expression');
  // The role ARN is a secret, which a job-level if cannot read.
  assert.equal(childLines(job, '    if: >-').map((l) => l.trim()).join(' '),
    "github.ref == 'refs/heads/main' && " +
    "vars.TF_STATE_BUCKET != ''");
  assert.equal(job.some((line) => /^\s*environment:/.test(line)), false,
    'no GitHub environment, so the subject is <prefix>:ref:refs/heads/main of the plan role');
});

test('each environment has its own concurrency group that never cancels a running plan', () => {
  assert.deepEqual(childLines(jobLines('drift'), '    concurrency:').map((l) => l.trim()),
    ['group: drift-${{ matrix.env }}', 'cancel-in-progress: false']);
  assert.equal(lines().some((line) => line === 'concurrency:'), false, 'no workflow-level group');
});

test('the job runs bash in envs/<env> and hides no failure', () => {
  const job = jobLines('drift');
  assert.deepEqual(childLines(job, '    defaults:').map((l) => l.trim()), [
    'run:',
    'shell: bash',
    'working-directory: envs/${{ matrix.env }}',
  ]);
  assert.deepEqual(job.filter((line) => /^\s*shell:/.test(line)).map((l) => l.trim()), ['shell: bash'],
    'one shell, in defaults.run, so GitHub adds -eo pipefail');
  assert.equal(job.some((line) => /continue-on-error/.test(line)), false);
  for (const script of runScripts(job)) {
    assert.equal(/\|\|\s*true|set \+o pipefail/.test(script.text), false, `drift.yml:${script.line} must not hide a failure`);
  }
});

test('every action is pinned to a full commit SHA with its version, the same pins as ci.yml and cd.yml', () => {
  const pins = new Map();
  for (const file of [ciPath, cdPath]) {
    for (const line of lines(file).filter((l) => /^\s*(-\s+)?uses:/.test(l))) {
      const match = /uses:\s*(\S+)@([0-9a-f]{40}) # (v\S+)$/.exec(line);
      pins.set(match[1], `${match[2]} # ${match[3]}`);
    }
  }
  const used = [];
  for (const line of lines().filter((l) => /^\s*(-\s+)?uses:/.test(l))) {
    const match = /^\s*(?:-\s+)?uses:\s*([A-Za-z0-9_.-]+\/[A-Za-z0-9_.\/-]+)@([0-9a-f]{40}) # (v[0-9]+\.[0-9]+\.[0-9]+)$/.exec(line);
    assert.ok(match, `not pinned to a 40-character SHA with "# vX.Y.Z": ${line.trim()}`);
    const [, action, sha, version] = match;
    assert.equal(`${sha} # ${version}`, pins.get(action), `${action} must use the pin of ci.yml and cd.yml`);
    used.push(action);
  }
  assert.deepEqual(used, [
    'actions/checkout',
    'hashicorp/setup-terraform',
    'aws-actions/configure-aws-credentials',
  ], 'no new action: checkout, Terraform and AWS credentials only');
});

test('no ${{ }} expression is written into a run script', () => {
  const scripts = runScripts(lines());
  assert.ok(scripts.length >= 5, 'mask, init, state list, plan and issue steps');
  for (const script of scripts) {
    assert.equal(script.text.includes('${{'), false, `run script at drift.yml:${script.line} holds an expression`);
  }
});

test('the job assumes the read-only plan role with a masked account ID before any Terraform step', () => {
  const job = jobLines('drift');
  assert.ok(job.includes('          role-to-assume: ${{ secrets.AWS_PLAN_ROLE_ARN }}'));
  assert.ok(job.includes('          mask-aws-account-id: true'));
  assert.ok(job.includes('          aws-region: ap-southeast-1'));
  assert.equal(job.some((line) => /AWS_APPLY_|aws-access-key-id|aws-secret-access-key/.test(line)), false,
    'only the plan role, never a deployment role or a key');
  const checkout = stepIndex(job, /uses: actions\/checkout@/);
  const credentials = stepIndex(job, /uses: aws-actions\/configure-aws-credentials@/);
  const mask = stepIndex(job, /echo "::add-mask::\$\{account_id\}"/);
  const init = stepIndex(job, /terraform init -input=false -backend-config="bucket=\$\{TF_STATE_BUCKET\}"/);
  const state = stepIndex(job, /terraform state list/);
  const plan = stepIndex(job, /terraform plan /);
  const issue = stepIndex(job, /gh issue /);
  assert.ok(checkout === 0 && checkout < credentials && credentials < mask && mask < init && init < state &&
    state < plan && plan < issue, 'checkout, credentials, add-mask, init, state list, plan, issue');
  assert.ok(job.includes('          TF_STATE_BUCKET: ${{ vars.TF_STATE_BUCKET }}'));
  assert.ok(steps(job)[checkout].join('\n').includes('persist-credentials: false'));
});

test('an empty state ends the job with success, a skip message, no plan and no issue', () => {
  const state = stepWith(/terraform state list/);
  const stateText = state.join('\n');
  assert.ok(stateText.includes('        id: state'));
  assert.deepEqual(childLines(state, '        env:').map((l) => l.trim()), ['ENVIRONMENT: ${{ matrix.env }}']);
  const script = scriptOf(state);
  assert.match(script, /No state file was found/, 'a missing state object counts as empty');
  const decision = scriptLines(script).filter((l) => /^(if|elif|else)\b/.test(l) && l.includes('"${resources}"'));
  assert.deepEqual(decision, ['if [ -n "${resources}" ]; then'], 'one decision on the resource list');
  const afterIf = script.slice(script.indexOf('if [ -n "${resources}" ]; then'));
  const [deployedBranch, emptyBranch] = afterIf.split(/^\s*else\s*$/m);
  assert.match(deployedBranch, /echo "deployed=true" >> "\$\{GITHUB_OUTPUT\}"/);
  assert.match(emptyBranch, /echo "deployed=false" >> "\$\{GITHUB_OUTPUT\}"/);
  assert.match(emptyBranch, /skipped: %s has no state/, 'the summary names the environment');
  assert.match(emptyBranch, /GITHUB_STEP_SUMMARY/);
  assert.equal(/exit [1-9]/.test(emptyBranch), false, 'the skip is a success');

  // Every later step runs only for a deployed environment, through the
  // output of the plan step, so a skip makes no plan and opens no issue.
  const plan = stepWith(/terraform plan /);
  assert.ok(plan.includes("        if: steps.state.outputs.deployed == 'true'"));
  const issue = stepWith(/gh issue /);
  assert.ok(issue.includes("        if: steps.plan.outputs.drift == 'true'"));
});

test('the plan uses -detailed-exitcode and keeps the exit code instead of failing on 2', () => {
  const plan = stepWith(/terraform plan /);
  assert.ok(plan.includes('        id: plan'));
  const all = scriptLines(scriptOf(plan));
  const planIndex = all.findIndex((l) => l.startsWith('terraform plan '));
  const command = all[planIndex];
  // -lock=false: the plan saves nothing and writes nothing, so a cancelled
  // or timed-out run cannot leave a lock that blocks a deployment.
  for (const flag of ['-detailed-exitcode', '-no-color', '-input=false', '-lock=false']) {
    assert.ok(command.split(/\s+/).includes(flag), `terraform plan needs ${flag}`);
  }
  assert.equal(/-out=|-refresh-only|-auto-approve|-lock-timeout/.test(command), false,
    'a normal plan, no saved plan file, no lock');
  assert.match(command, /\| tee plan\.txt$/, 'the text of the plan goes to the log and to plan.txt');
  // bash -e would stop the script at exit code 2. set +e turns that off for
  // the plan only, the exit code of terraform (first command of the pipe) is
  // saved at once, and set -e turns it on again.
  assert.equal(all[planIndex - 1], 'set +e');
  assert.equal(all[planIndex + 1], 'exit_code="${PIPESTATUS[0]}"');
  assert.equal(all[planIndex + 2], 'set -e');
  assert.equal(all.filter((l) => l === 'set +e').length, 1, 'set +e only around the plan');
});

test('exit code 0 reports No drift, 2 reports drift and keeps the job green, any other code fails the job', () => {
  const script = scriptOf(stepWith(/terraform plan /));
  assert.ok(scriptLines(script).includes('case "${exit_code}" in'));
  const zero = caseBranch(script, '0');
  assert.match(zero, /echo "drift=false" >> "\$\{GITHUB_OUTPUT\}"/);
  assert.match(zero, /No drift/);
  assert.match(zero, /GITHUB_STEP_SUMMARY/);
  const two = caseBranch(script, '2');
  assert.match(two, /echo "drift=true" >> "\$\{GITHUB_OUTPUT\}"/);
  assert.equal(/\bexit\b/.test(two), false, 'drift is a finding: the issue is the alert, the job stays green');
  const other = caseBranch(script, '*');
  assert.match(other, /exit "\$\{exit_code\}"/, 'exit code 1 (an error) fails the job');
  assert.match(other, /::error::/);
  assert.ok(lines().join('\n').includes('stays green'), 'a comment explains why drift keeps the job green');
});

test('the issue text is built from the plan with the account ID masked as in ci.yml', () => {
  const ciSummary = runScripts(jobLines('plan', ciPath)).find((s) => s.text.includes('GITHUB_STEP_SUMMARY'));
  const ciSed = sedPattern(ciSummary.text);
  const script = scriptOf(stepWith(/gh issue /));
  const sed = sedPattern(script);
  assert.equal(sed.pattern, ciSed.pattern, 'the same pattern as ci.yml: 12 digits, also as 1234-5678-9012');
  assert.equal(sed.replacement, ciSed.replacement);
  assert.equal(sed.input, 'plan.txt');
  assert.equal(sed.output, 'plan-masked.txt');
  const after = script.slice(script.indexOf('sed -E'));
  assert.equal(/(^|[^-])plan\.txt/.test(after.split('\n').slice(1).join('\n')), false,
    'nothing reads the unmasked plan.txt after the sed line');
  assert.ok(script.indexOf('sed -E') < script.indexOf('gh issue'), 'mask first, then call GitHub');
  // The summary of the plan step holds no plan text, only the result.
  const planScript = scriptOf(stepWith(/terraform plan /));
  const summaryLines = planScript.split('\n').filter((l) => l.includes('GITHUB_STEP_SUMMARY'));
  for (const line of summaryLines) {
    assert.equal(/plan\.txt/.test(line), false, 'no unmasked plan in the job summary');
  }
});

test('the issue body has the run link, the Plan line, the plan in a details block cut below the limit, and the runbook', () => {
  const script = scriptOf(stepWith(/gh issue /));
  assert.ok(script.includes('${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}'), 'link to the run');
  assert.match(script, /awk '\/\^Plan: \/ \{ print; exit \}' plan-masked\.txt/, 'the Plan: line of the masked plan');
  assert.ok(script.includes('<details>') && script.includes('</details>'), 'the plan is folded in a details block');
  const limit = /^\s*limit_bytes=([0-9]+)$/m.exec(script);
  assert.ok(limit, 'a byte limit for the plan text');
  // The plan is cut by bytes, and a character is at least one byte, so the
  // plan part has at most limit_bytes characters. The text around it must
  // fit into the rest of the limit.
  assert.ok(Number(limit[1]) <= issueBodyLimitCharacters - 4000, 'leave room for the text around the plan');
  assert.match(script, /head -c "\$\{limit_bytes\}" plan-masked\.txt/);
  assert.match(script, /Handling drift \(Task 15\)/, 'the body points to the runbook section');
  const bodyWrites = script.split('\n').filter((l) => /> issue-body\.md|>> issue-body\.md/.test(l));
  assert.equal(bodyWrites.length, 1, 'one block writes the body');
  // The pointer must lead somewhere: the runbook has that section.
  assert.ok(lines(runbookPath).includes('## Handling drift (Task 15)'));
});

test('an open issue with exactly the title "Drift detected: <env>" gets a comment, otherwise a new issue is created', () => {
  const issue = stepWith(/gh issue /);
  const envLines = childLines(issue, '        env:').map((l) => l.trim()).sort();
  assert.deepEqual(envLines, [
    'ENVIRONMENT: ${{ matrix.env }}',
    'GH_REPO: ${{ github.repository }}',
    'GH_TOKEN: ${{ github.token }}',
  ]);
  const script = scriptOf(issue);
  const all = scriptLines(script);
  assert.ok(all.includes('issue_title="Drift detected: ${ENVIRONMENT}"'), 'the exact title');
  // The environment name goes into a jq string below, so only the two names
  // of the matrix are accepted.
  assert.ok(script.indexOf('dev|prod)') >= 0 && script.indexOf('dev|prod)') < script.indexOf('gh issue list'));

  const list = all.find((l) => l.includes('gh issue list'));
  assert.ok(list, 'gh issue list finds the open issue');
  assert.match(list, /--state open/);
  // A plain list reads the issues directly. The search index can lag behind a
  // new issue, so a second run soon after the first could open a duplicate.
  assert.doesNotMatch(list, /--search/, 'list the open issues, do not search');
  assert.match(list, /--limit 1000/, 'read enough open issues to find the title');
  assert.match(list, /--json number,title/);
  assert.match(list, /--jq "map\(select\(\.title == \\"\$\{issue_title\}\\"\)\) \| \.\[0\]\.number \/\/ empty"/,
    'the list holds every open title, so jq keeps only the exact title');

  const decision = all.findIndex((l) => l === 'if [ -n "${issue_number}" ]; then');
  const otherwise = all.findIndex((l, i) => i > decision && l === 'else');
  const end = all.findIndex((l, i) => i > otherwise && l === 'fi');
  assert.ok(decision >= 0 && decision < otherwise && otherwise < end);
  const existing = all.slice(decision + 1, otherwise).join('\n');
  const created = all.slice(otherwise + 1, end).join('\n');
  assert.match(existing, /gh issue comment "\$\{issue_number\}" --body-file issue-body\.md/);
  assert.equal(/gh issue create/.test(existing), false, 'no second issue');
  assert.match(created, /gh issue create --title "\$\{issue_title\}" --body-file issue-body\.md/);
  assert.equal(all.filter((l) => /gh issue (create|comment)/.test(l)).length, 2);
});

test('no step closes, reopens or edits an issue, and nothing changes AWS', () => {
  const text = lines().join('\n');
  for (const script of runScripts(lines())) {
    assert.equal(/gh issue (close|reopen|edit|delete|lock|transfer)/.test(script.text), false, `drift.yml:${script.line}`);
    assert.equal(/gh api|curl /.test(script.text), false, `drift.yml:${script.line}: only the gh issue commands`);
    assert.equal(/terraform (apply|destroy|import|state (rm|mv|push))|-auto-approve|force-unlock/.test(script.text), false,
      `drift.yml:${script.line} must not change state or AWS`);
  }
  assert.equal(/upload-artifact|actions\/cache/.test(text), false, 'the plan is not uploaded');
  // The job token comes from github.token; the only secret is the ARN of the
  // read-only plan role, which holds the account ID.
  assert.deepEqual(lines().filter((line) => /secrets\./.test(line)).map((l) => l.trim()),
    ['role-to-assume: ${{ secrets.AWS_PLAN_ROLE_ARN }}']);
});
