'use strict';

// QA checks for the Task 13 review: .github/workflows/ci.yml runs only on
// GitHub, so these tests read it as text and check the rules of the backlog:
// every action pinned to a full commit SHA with its version in a comment, no
// ${{ }} expression inside a run script, id-token: write only in the plan
// job, the conditions of the plan job, a bash shell (which GitHub runs with
// -eo pipefail), and the sed expression that masks 12-digit account IDs in
// the job summary. They start no program and need no network.
//
// 123456789012 and 111122223333 are the example account IDs of the AWS
// documentation, not real accounts.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const workflowPath = path.join(__dirname, '..', '..', '.github', 'workflows', 'ci.yml');

function workflowBuffer() {
  return fs.readFileSync(workflowPath);
}

function workflowLines() {
  return workflowBuffer().toString('utf8').split('\n');
}

function indentOf(line) {
  return line.length - line.trimStart().length;
}

// The lines of one job: from the line after "  <name>:" under "jobs:" to the
// next job or the end of the file.
function jobLines(name) {
  const lines = workflowLines();
  const jobsIndex = lines.findIndex((line) => line === 'jobs:');
  assert.notEqual(jobsIndex, -1, 'ci.yml must have a top-level jobs: key');
  const start = lines.findIndex((line, i) => i > jobsIndex && line === `  ${name}:`);
  assert.notEqual(start, -1, `job ${name} not found`);
  let end = lines.length;
  for (let i = start + 1; i < lines.length; i += 1) {
    if (/^ {2}[A-Za-z0-9_-]+:\s*$/.test(lines[i]) || /^\S/.test(lines[i])) {
      end = i;
      break;
    }
  }
  return lines.slice(start + 1, end);
}

// The child lines of a mapping key at the given indent, for example the
// lines under "    permissions:".
function childLines(lines, keyLine) {
  const start = lines.indexOf(keyLine);
  assert.notEqual(start, -1, `line not found: ${keyLine}`);
  const keyIndent = indentOf(keyLine);
  const result = [];
  for (let i = start + 1; i < lines.length; i += 1) {
    if (lines[i].trim() === '') {
      continue;
    }
    if (indentOf(lines[i]) <= keyIndent) {
      break;
    }
    result.push(lines[i]);
  }
  return result;
}

// Every run script of the given lines, as { line, text }. A "run:" key with
// no value is the mapping jobs.<job_id>.defaults.run (shell and
// working-directory), not a script, so it is skipped.
function runScripts(lines) {
  const scripts = [];
  for (let i = 0; i < lines.length; i += 1) {
    const match = /^(\s*)(-\s+)?run:\s*(.*)$/.exec(lines[i]);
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
      for (let j = i + 1; j < lines.length; j += 1) {
        if (lines[j].trim() !== '' && indentOf(lines[j]) <= keyColumn) {
          break;
        }
        body.push(lines[j]);
      }
      scripts.push({ line: i + 1, text: body.join('\n') });
    } else {
      scripts.push({ line: i + 1, text: value });
    }
  }
  return scripts;
}

test('the run script parser finds block and inline scripts and skips defaults.run', () => {
  const sample = [
    '    defaults:',
    '      run:',
    '        shell: bash',
    '        working-directory: envs/${{ matrix.env }}',
    '    steps:',
    '      - name: Inline',
    '        run: echo "${{ vars.X }}"',
    '      - run: |',
    '          echo one',
    '',
    '          echo "${{ github.head_ref }}"',
    '      - name: After',
    '        env:',
    '          X: ${{ vars.X }}',
  ];
  const scripts = runScripts(sample);
  assert.equal(scripts.length, 2);
  assert.equal(scripts[0].text, 'echo "${{ vars.X }}"');
  assert.ok(scripts[1].text.includes('echo "${{ github.head_ref }}"'));
  assert.equal(scripts[1].text.includes('X: ${{ vars.X }}'), false, 'the block ends at the next key');
});

test('ci.yml is ASCII only, uses LF line endings and holds no 12-digit number', () => {
  const bytes = workflowBuffer();
  const offending = [];
  bytes.forEach((byte, index) => {
    if (byte > 0x7e || (byte < 0x20 && byte !== 0x0a)) {
      offending.push(index);
    }
  });
  assert.deepEqual(offending, [], 'every byte must be printable ASCII or LF (no tab, no CR)');
  assert.equal(/[0-9]{12}/.test(bytes.toString('utf8').replace(/@[0-9a-f]{40}/g, '@SHA')), false,
    'no account ID may be written into the workflow');
});

test('the workflow still runs only on pull requests into main', () => {
  const lines = workflowLines();
  const on = childLines(lines, 'on:');
  assert.deepEqual(on.map((line) => line.trim()), ['pull_request:', 'branches:', '- main']);
  assert.equal(lines.some((line) => /pull_request_target|workflow_run|issue_comment/.test(line)), false,
    'no trigger that runs with the permissions of the base repository');
});

test('every action is pinned to a full commit SHA with its version in a comment', () => {
  const uses = workflowLines().filter((line) => /^\s*(-\s+)?uses:/.test(line));
  assert.ok(uses.length >= 7, 'checks has 5 actions and plan has 3');
  const shaOf = new Map();
  for (const line of uses) {
    const match = /^\s*(?:-\s+)?uses:\s*([A-Za-z0-9_.-]+\/[A-Za-z0-9_.\/-]+)@([0-9a-f]{40}) # v[0-9]+\.[0-9]+\.[0-9]+$/.exec(line);
    assert.ok(match, `not pinned to a 40-character SHA with "# vX.Y.Z": ${line.trim()}`);
    const [, action, sha] = match;
    if (shaOf.has(action)) {
      assert.equal(sha, shaOf.get(action), `${action} must use the same SHA in every job`);
    }
    shaOf.set(action, sha);
  }
  // The exact SHA is not written here: Dependabot updates the SHA and the tag
  // comment together, and its pull request must pass the checks. The
  // reviewer checks that the new SHA is the commit of the new tag.
  assert.ok(uses.some((line) => /aws-actions\/configure-aws-credentials@/.test(line)),
    'the plan job uses aws-actions/configure-aws-credentials');
});

test('no ${{ }} expression is written into a run script', () => {
  const scripts = runScripts(workflowLines());
  assert.ok(scripts.length >= 6, 'checks has 2 run steps and plan has 4');
  for (const script of scripts) {
    assert.equal(script.text.includes('${{'), false, `run script at ci.yml:${script.line} holds an expression`);
  }
});

test('only the plan job may request an OIDC token', () => {
  const lines = workflowLines();
  assert.deepEqual(childLines(lines, 'permissions:').map((l) => l.trim()), ['contents: read'],
    'the workflow-level permissions stay contents: read');
  assert.equal(lines.filter((line) => /id-token:/.test(line)).length, 1, 'id-token appears once');
  assert.equal(jobLines('checks').some((line) => /^\s*permissions:/.test(line)), false,
    'checks keeps the workflow-level permissions');
  const plan = jobLines('plan');
  assert.deepEqual(childLines(plan, '    permissions:').map((l) => l.trim()).sort(),
    ['contents: read', 'id-token: write']);
});

test('the plan job needs checks and runs only for this repository, with the state bucket variable, not for Dependabot', () => {
  const plan = jobLines('plan');
  assert.ok(plan.includes('    needs: checks'));
  assert.ok(plan.includes('    if: >-'), 'a folded if expression');
  const condition = childLines(plan, '    if: >-').map((l) => l.trim()).join(' ');
  // The role ARN is a secret, which a job-level if cannot read, so the
  // variable TF_STATE_BUCKET is the switch of the job.
  assert.equal(condition,
    "vars.TF_STATE_BUCKET != '' && " +
    'github.event.pull_request.head.repo.full_name == github.repository && ' +
    "github.actor != 'dependabot[bot]'");
  // matrix is not available in jobs.<job_id>.if (GitHub docs, Contexts
  // reference, "Context availability").
  assert.equal(/matrix\.|secrets\.|\|\|/.test(condition), false);
  assert.ok(plan.some((line) => /^\s+timeout-minutes: [0-9]+$/.test(line)), 'a timeout');
  assert.ok(plan.includes('      fail-fast: false'));
  assert.ok(plan.includes('        env: [dev, prod]'));
});

test('the plan job runs bash, so a failed terraform plan fails the pipe into tee', () => {
  // GitHub docs, Workflow syntax, jobs.<job_id>.steps[*].shell: "bash" runs
  // bash --noprofile --norc -eo pipefail {0}; unspecified runs bash -e {0}.
  const plan = jobLines('plan');
  const shells = plan.filter((line) => /^\s*shell:/.test(line)).map((l) => l.trim());
  assert.deepEqual(shells, ['shell: bash'], 'one shell, in defaults.run, and no step overrides it');
  assert.deepEqual(childLines(plan, '    defaults:').map((l) => l.trim()),
    ['run:', 'shell: bash', 'working-directory: envs/${{ matrix.env }}']);
  const scripts = runScripts(plan);
  const planStep = scripts.find((s) => /terraform plan/.test(s.text));
  assert.ok(planStep, 'a terraform plan step');
  // -lock=false: the plan saves nothing, and a cancelled run cannot leave a
  // lock behind. The exit code of terraform is kept and ends the step after
  // workflow commands are turned on again.
  const code = planStep.text.split('\n').map((l) => l.trim()).filter((l) => l !== '' && !l.startsWith('#'));
  assert.ok(code.includes('terraform plan -input=false -no-color -lock=false | tee plan.txt || exit_code=$?'), planStep.text);
  assert.equal(code[code.length - 1], 'exit "${exit_code}"', 'a failed plan still fails the step');
  for (const script of scripts) {
    assert.equal(/\|\|\s*true|set \+e|set \+o pipefail|continue-on-error/.test(script.text), false,
      `ci.yml:${script.line} must not hide a failure`);
  }
  assert.equal(plan.some((line) => /continue-on-error/.test(line)), false);
});

test('the credentials step masks the account ID before any Terraform step', () => {
  const plan = jobLines('plan');
  const at = (pattern) => plan.findIndex((line) => pattern.test(line));
  const credentials = at(/uses: aws-actions\/configure-aws-credentials@/);
  const mask = at(/echo "::add-mask::\$\{account_id\}"/);
  const init = at(/run: terraform init /);
  const planRun = at(/^\s+terraform plan /);
  const summary = at(/sed -E /);
  assert.ok(credentials > 0 && credentials < mask && mask < init && init < planRun && planRun < summary,
    'order: credentials, add-mask, init, plan, summary');
  assert.ok(plan.includes('          mask-aws-account-id: true'));
  // The ARN holds the account ID, and the runner prints the inputs of the
  // step in the log before the action masks the account ID; a secret is
  // masked there, a variable is not (GitHub docs, Variables).
  assert.ok(plan.includes('          role-to-assume: ${{ secrets.AWS_PLAN_ROLE_ARN }}'));
  assert.ok(plan.includes('          aws-region: ap-southeast-1'));
  assert.equal(plan.some((line) => /aws-access-key-id|aws-secret-access-key/.test(line)), false, 'no access key');
  assert.deepEqual(plan.filter((line) => /secrets\./.test(line)).map((l) => l.trim()),
    ['role-to-assume: ${{ secrets.AWS_PLAN_ROLE_ARN }}'], 'the role ARN is the only secret');
  assert.ok(plan.includes('          TF_STATE_BUCKET: ${{ vars.TF_STATE_BUCKET }}'));
  assert.ok(plan.includes('        run: terraform init -input=false -backend-config="bucket=${TF_STATE_BUCKET}"'));
  assert.equal(plan.some((line) => /upload-artifact|-out=/.test(line)), false, 'no plan file is saved or uploaded');
});

// The sed command of the summary step, as written in ci.yml.
function sedCommand() {
  const scripts = runScripts(jobLines('plan'));
  const summary = scripts.find((s) => s.text.includes('GITHUB_STEP_SUMMARY'));
  assert.ok(summary, 'a summary step');
  const match = /^\s*sed -E 's\/([^/]*)\/([^/]*)\/g' (\S+) > (\S+)$/m.exec(summary.text);
  assert.ok(match, 'one sed -E substitution with the g flag');
  const [, pattern, replacement, input, output] = match;
  return { summary: summary.text, pattern, replacement, input, output };
}

// The same substitution in JavaScript. The pattern uses only character
// classes, bounded repeats and the optional hyphen "-?", which have the same
// meaning in POSIX ERE and in JavaScript. A digit and a hyphen never match
// the same character, so at each start position there is at most one way to
// match, and the leftmost-longest (sed) and leftmost-first (JavaScript) rules
// pick the same text. sed works line by line; neither [0-9] nor "-" matches a
// newline, so a global replace on the whole text gives the same result.
function maskLikeSed(text) {
  const { pattern, replacement } = sedCommand();
  assert.match(pattern, /^[[\]0-9{}?-]+$/, 'the pattern uses only the ERE syntax checked here');
  assert.equal(/[&\\]/.test(replacement), false, 'no & or \\ in the replacement, which sed would expand');
  return text.replace(new RegExp(pattern, 'g'), replacement);
}

test('the summary reads only the masked copy of the plan', () => {
  const { summary, pattern, replacement, input, output } = sedCommand();
  // 12 digits in a row (the form of AWS APIs and Terraform) or with a hyphen
  // after the 4th and 8th digit (the form of the AWS console), R13-09.
  assert.equal(pattern, '[0-9]{4}-?[0-9]{4}-?[0-9]{4}');
  assert.equal(replacement, '************');
  assert.equal(input, 'plan.txt');
  assert.equal(output, 'plan-masked.txt');
  const afterSed = summary.split('\n').slice(summary.split('\n').findIndex((l) => l.includes('sed -E')) + 1).join('\n');
  assert.equal(/(^|[^-])plan\.txt/.test(afterSed), false, 'plan.txt is not read after the sed line');
  assert.match(afterSed, /awk '[^']*' plan-masked\.txt/);
  assert.match(afterSed, /head -c "\$\{limit_bytes\}" plan-masked\.txt/);
  const limit = /limit_bytes=([0-9]+)/.exec(afterSed);
  assert.ok(limit && Number(limit[1]) <= 1024 * 1024 - 8192,
    'the plan text leaves room for the headings within the 1 MiB step limit');
});

test('the sed expression masks every account ID in a plan', () => {
  const plan = [
    '  # aws_iam_role.ci_plan will be created',
    '      + arn = "arn:aws:iam::123456789012:role/devop2-ci-plan"',
    '      + Resource = "arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts"',
    '      + "aws:SourceAccount" = "111122223333"',
    '      + owner_id = "123456789012"',
    '      + principals = "arn:aws:iam::123456789012:root,arn:aws:iam::111122223333:root"',
    '123456789012',
    'Plan: 43 to add, 0 to change, 0 to destroy.',
  ].join('\n');
  const masked = maskLikeSed(plan);
  assert.equal(/[0-9]{12}/.test(masked), false);
  assert.equal(masked.includes('123456789012'), false);
  assert.equal(masked.includes('111122223333'), false);
  assert.ok(masked.includes('arn:aws:iam::************:role/devop2-ci-plan'));
  assert.ok(masked.includes('arn:aws:iam::************:root,arn:aws:iam::************:root'));
});

test('the sed expression keeps the rest of the plan readable', () => {
  const plan = [
    'Plan: 43 to add, 0 to change, 0 to destroy.',
    '      + cidr_block = "10.10.0.0/16"',
    '      + image_id = "ami-0123456789abcdef0"',
    '      + bucket = "devop2-tfstate-a1b2c3"',
    '      + max_session_duration = 3600',
    '      + deregistration_delay = "30"',
    '      + key = "app/dev/app-0123456789ab.zip"',
  ].join('\n');
  assert.equal(maskLikeSed(plan), plan, 'runs shorter than 12 digits stay as they are');
});

test('the sed expression also hides an account ID next to other digits', () => {
  // 13 or more digits in a row: the first 12 are masked, so no 12-digit
  // account ID can be read back, though a trailing digit stays.
  assert.equal(maskLikeSed('x9123456789012y'), 'x************2y');
  assert.equal(maskLikeSed('123456789012111122223333'), '************************');
  assert.equal(/[0-9]{12}/.test(maskLikeSed('0'.repeat(37))), false);
});

test('the sed expression masks the hyphenated form of the AWS console', () => {
  // The console shows the account ID as 1234-5678-9012 (R13-09).
  assert.equal(maskLikeSed('Account ID: 1234-5678-9012'), 'Account ID: ************');
  assert.equal(maskLikeSed('1111-2222-3333 and 123456789012'), '************ and ************');
  // Dates, times and shorter digit groups with hyphens stay readable.
  const readable = [
    'created_date = "2026-12-22T10:00:00Z"',
    'phone = "1234-5678"',
    'id = "12-3456-7890-12"',
    'range = "1234-56789-0123"',
  ].join('\n');
  assert.equal(maskLikeSed(readable), readable);
});
