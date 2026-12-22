'use strict';

// Task 14: .github/workflows/cd.yml runs only on GitHub, so these tests read
// it as text and check the rules of the backlog: the triggers, an OIDC token
// per job, the GitHub environment and the conditions of each job, one
// concurrency group per environment, every action pinned to a full commit
// SHA, no ${{ }} expression inside a run script, the empty prod state, and
// the prod plan encrypted before the upload and kept one day. They start no
// program and need no network.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const workflowsDir = path.join(__dirname, '..', '..', '.github', 'workflows');
const cdPath = path.join(workflowsDir, 'cd.yml');
const ciPath = path.join(workflowsDir, 'ci.yml');

function lines(file) {
  return fs.readFileSync(file).toString('utf8').split('\n');
}

function indentOf(line) {
  return line.length - line.trimStart().length;
}

// The lines of one job: from the line after "  <name>:" under "jobs:" to the
// next job or the end of the file.
function jobLines(name, file = cdPath) {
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

function jobNames(file = cdPath) {
  const all = lines(file);
  const jobsIndex = all.findIndex((line) => line === 'jobs:');
  return all.slice(jobsIndex + 1)
    .filter((line) => /^ {2}[A-Za-z0-9_-]+:\s*$/.test(line))
    .map((line) => line.trim().replace(/:$/, ''));
}

// The child lines of a mapping key, for example the lines under
// "    permissions:".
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

function condition(job) {
  assert.ok(job.includes('    if: >-'), 'a folded if expression');
  return childLines(job, '    if: >-').map((l) => l.trim()).join(' ');
}

test('the run script parser finds block and inline scripts and skips defaults.run', () => {
  const sample = [
    '    defaults:',
    '      run:',
    '        shell: bash',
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
  assert.equal(steps(sample.slice(3)).length, 3);
});

test('cd.yml is ASCII only, uses LF line endings and holds no account ID', () => {
  const bytes = fs.readFileSync(cdPath);
  const offending = [];
  bytes.forEach((byte, index) => {
    if (byte > 0x7e || (byte < 0x20 && byte !== 0x0a)) {
      offending.push(index);
    }
  });
  assert.deepEqual(offending, [], 'every byte must be printable ASCII or LF (no tab, no CR)');
  const text = bytes.toString('utf8').replace(/@[0-9a-f]{40}/g, '@SHA');
  assert.equal(/[0-9]{4}-?[0-9]{4}-?[0-9]{4}/.test(text), false, 'no account ID may be written into the workflow');
  assert.equal(/arn:aws:iam::/.test(text), false, 'role ARNs come from repository variables');
});

test('the only triggers are a push to main and a manual run without inputs', () => {
  const all = lines(cdPath);
  const keys = childLines(all, 'on:').map((line) => line.trim()).filter((line) => !line.startsWith('#'));
  assert.deepEqual(keys, [
    'push:',
    'branches:',
    '- main',
    'workflow_dispatch:',
  ]);
  assert.equal(all.some((line) => /pull_request|workflow_run|issue_comment|schedule:|repository_dispatch/.test(line)), false,
    'no trigger that someone outside the repository can start');
  // A manual run is itself the signal to plan an empty prod state, so the
  // run takes no user parameter (Checkov CKV_GHA_7 passes without a skip).
  assert.equal(all.some((line) => /^\s*inputs:|inputs\.|create_prod/.test(line)), false,
    'workflow_dispatch has no inputs, and nothing reads one');
  assert.equal(all.some((line) => /checkov:skip/.test(line)), false, 'no Checkov skip in cd.yml');
});

test('the workflow has exactly the jobs deploy-dev, plan-prod and deploy-prod', () => {
  assert.deepEqual(jobNames(), ['deploy-dev', 'plan-prod', 'deploy-prod']);
});

test('every action is pinned to a full commit SHA with its version, and uses the same SHA as ci.yml', () => {
  const pins = new Map();
  for (const file of [ciPath, cdPath]) {
    for (const line of lines(file).filter((l) => /^\s*(-\s+)?uses:/.test(l))) {
      const match = /^\s*(?:-\s+)?uses:\s*([A-Za-z0-9_.-]+\/[A-Za-z0-9_.\/-]+)@([0-9a-f]{40}) # v[0-9]+\.[0-9]+\.[0-9]+$/.exec(line);
      assert.ok(match, `not pinned to a 40-character SHA with "# vX.Y.Z": ${line.trim()}`);
      const [, action, sha] = match;
      if (pins.has(action)) {
        assert.equal(sha, pins.get(action), `${action} must use the same SHA in every job and workflow`);
      }
      pins.set(action, sha);
    }
  }
  const cdText = lines(cdPath).join('\n');
  // GitHub API, GET /repos/actions/upload-artifact/git/ref/tags/v7.0.2 and
  // /repos/actions/download-artifact/git/ref/tags/v8.0.2, read 2026-12-22:
  // both tags point straight to these commits.
  assert.match(cdText, /actions\/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9 # v7\.0\.2\n/);
  assert.match(cdText, /actions\/download-artifact@9000827ccba6bdab643e8b6fd33ac0654aef8333 # v8\.0\.2\n/);
});

test('no ${{ }} expression is written into a run script', () => {
  const scripts = runScripts(lines(cdPath));
  assert.ok(scripts.length >= 12, 'every job has several run steps');
  for (const script of scripts) {
    assert.equal(script.text.includes('${{'), false, `run script at cd.yml:${script.line} holds an expression`);
  }
});

test('the workflow token reads only, and each job asks for its own OIDC token', () => {
  const all = lines(cdPath);
  assert.deepEqual(childLines(all, 'permissions:').map((l) => l.trim()), ['contents: read']);
  assert.equal(all.filter((line) => /id-token:/.test(line)).length, 3, 'one id-token line per job');
  for (const name of jobNames()) {
    assert.deepEqual(childLines(jobLines(name), '    permissions:').map((l) => l.trim()).sort(),
      ['contents: read', 'id-token: write'], `${name} must have contents: read and id-token: write only`);
  }
  assert.equal(all.some((line) => /:\s*write/.test(line) && !/id-token:\s*write/.test(line)), false,
    'no other write permission');
});

test('each job runs bash and hides no failure', () => {
  for (const name of jobNames()) {
    const job = jobLines(name);
    assert.deepEqual(job.filter((line) => /^\s*shell:/.test(line)).map((l) => l.trim()), ['shell: bash'],
      `${name}: one shell, in defaults.run, so GitHub adds -eo pipefail`);
    assert.ok(job.includes(`        working-directory: envs/${name.endsWith('dev') ? 'dev' : 'prod'}`));
    assert.equal(job.some((line) => /continue-on-error/.test(line)), false);
    for (const script of runScripts(job)) {
      assert.equal(/\|\|\s*true|set \+e|set \+o pipefail/.test(script.text), false,
        `cd.yml:${script.line} must not hide a failure`);
    }
  }
});

test('each environment has its own concurrency group that never cancels a running job', () => {
  const groupOf = (name) => childLines(jobLines(name), '    concurrency:').map((l) => l.trim());
  assert.deepEqual(groupOf('deploy-dev'), ['group: cd-dev', 'cancel-in-progress: false']);
  // plan-prod takes the lock of the prod state, so it waits for a running
  // deploy-prod instead of failing on the lock.
  assert.deepEqual(groupOf('plan-prod'), ['group: cd-prod', 'cancel-in-progress: false']);
  assert.deepEqual(groupOf('deploy-prod'), ['group: cd-prod', 'cancel-in-progress: false']);
  assert.equal(lines(cdPath).some((line) => line === 'concurrency:'), false, 'no workflow-level group');
});

test('every job assumes its role with a masked account ID before any Terraform step', () => {
  const roles = {
    'deploy-dev': 'AWS_APPLY_DEV_ROLE_ARN',
    'plan-prod': 'AWS_PLAN_ROLE_ARN',
    'deploy-prod': 'AWS_APPLY_PROD_ROLE_ARN',
  };
  for (const [name, variable] of Object.entries(roles)) {
    const job = jobLines(name);
    assert.ok(job.includes(`          role-to-assume: \${{ vars.${variable} }}`), `${name} must use ${variable}`);
    assert.ok(job.includes('          mask-aws-account-id: true'));
    assert.ok(job.includes('          aws-region: ap-southeast-1'));
    const credentials = stepIndex(job, /uses: aws-actions\/configure-aws-credentials@/);
    const mask = stepIndex(job, /echo "::add-mask::\$\{account_id\}"/);
    const init = stepIndex(job, /terraform init -input=false -backend-config="bucket=\$\{TF_STATE_BUCKET\}"/);
    assert.ok(credentials >= 0 && credentials < mask && mask < init, `${name}: credentials, add-mask, init`);
    assert.ok(job.includes('          TF_STATE_BUCKET: ${{ vars.TF_STATE_BUCKET }}'));
    assert.equal(job.some((line) => /aws-access-key-id|aws-secret-access-key/.test(line)), false);
  }
});

test('deploy-dev runs in the dev environment only while DEV_AUTO_APPLY is true', () => {
  const job = jobLines('deploy-dev');
  assert.ok(job.includes('    environment: dev'));
  assert.equal(condition(job),
    "github.ref == 'refs/heads/main' && " +
    "vars.DEV_AUTO_APPLY == 'true' && " +
    "vars.TF_STATE_BUCKET != '' && " +
    "vars.AWS_APPLY_DEV_ROLE_ARN != ''");
  const scripts = runScripts(job).map((s) => s.text);
  const plan = scripts.findIndex((t) => /^terraform plan -input=false -no-color -lock-timeout=60s -out=tfplan \| tee plan\.txt$/m.test(t));
  const deploy = scripts.findIndex((t) => /^terraform apply -input=false -no-color -lock-timeout=60s tfplan \| tee apply\.txt$/m.test(t));
  assert.ok(plan >= 0 && plan < deploy, 'deploy-dev saves a plan, then runs exactly that plan');
  assert.equal(job.some((line) => /upload-artifact|-auto-approve/.test(line)), false);
});

test('plan-prod plans with the read-only role, after deploy-dev succeeded or was skipped', () => {
  const job = jobLines('plan-prod');
  assert.equal(job.some((line) => /^\s*environment:/.test(line)), false,
    'no GitHub environment, so the subject is <prefix>:ref:refs/heads/main');
  assert.ok(job.includes('    needs: deploy-dev'));
  assert.equal(condition(job),
    '!failure() && !cancelled() && ' +
    "github.ref == 'refs/heads/main' && " +
    "vars.TF_STATE_BUCKET != '' && " +
    "vars.AWS_PLAN_ROLE_ARN != '' && " +
    "vars.AWS_APPLY_PROD_ROLE_ARN != ''");
  assert.deepEqual(childLines(job, '    outputs:').map((l) => l.trim()),
    ["has_changes: ${{ steps.plan.outputs.has_changes == 'true' }}"]);
});

test('plan-prod skips the plan on an empty prod state, except in a manual run', () => {
  const job = jobLines('plan-prod');
  const state = steps(job).find((step) => step.some((line) => /terraform state list/.test(line)));
  assert.ok(state, 'a step runs terraform state list');
  const stateText = state.join('\n');
  assert.ok(stateText.includes('        id: state'));
  assert.deepEqual(childLines(state, '        env:').map((l) => l.trim()),
    ['EVENT_NAME: ${{ github.event_name }}'], 'the event name is the only input of the step');
  // Three outcomes, in this order: resources in the state, then a manual run,
  // then the skip. A push to main with an empty state ends in the skip.
  const script = runScripts(state)[0].text;
  const branches = script.split('\n').map((l) => l.trim()).filter((l) => /^(if|elif|else)\b/.test(l));
  const decision = branches.slice(branches.findIndex((l) => l.includes('"${resources}"')));
  assert.deepEqual(decision, [
    'if [ -n "${resources}" ]; then',
    'elif [ "${EVENT_NAME}" = "workflow_dispatch" ]; then',
    'else',
  ]);
  const afterManual = script.slice(script.indexOf('elif [ "${EVENT_NAME}" = "workflow_dispatch" ]'));
  assert.match(afterManual.split('\n')[1], /^\s*echo "plan=true" >> "\$\{GITHUB_OUTPUT\}"$/,
    'a manual run plans prod even when its state is empty');
  assert.match(script.slice(script.lastIndexOf('else')), /echo "plan=false" >> "\$\{GITHUB_OUTPUT\}"/,
    'any other event with an empty state makes no plan');
  assert.match(stateText, /skipped: prod state is empty/);
  assert.match(stateText, /run this workflow by hand on main/);
  assert.match(stateText, /GITHUB_STEP_SUMMARY/);
  assert.match(stateText, /No state file was found/, 'a missing state object counts as empty');

  const planStep = stepIndex(job, /terraform plan /);
  assert.ok(stepIndex(job, /terraform state list/) < planStep, 'state list before the plan');
  const plan = steps(job)[planStep].join('\n');
  assert.ok(plan.includes("        if: steps.state.outputs.plan == 'true'"));
  assert.ok(plan.includes('        id: plan'));
  assert.match(plan, /terraform plan -input=false -no-color -lock-timeout=60s -detailed-exitcode -out=tfplan \| tee plan\.txt \|\| exit_code=\$\?/);
  assert.match(plan, /0\) echo "has_changes=false" >> "\$\{GITHUB_OUTPUT\}" ;;/);
  assert.match(plan, /2\) echo "has_changes=true" >> "\$\{GITHUB_OUTPUT\}" ;;/);
  assert.match(plan, /\*\) exit "\$\{exit_code\}" ;;/, 'exit code 1 fails the job');
});

test('the prod plan and build/ are encrypted with PLAN_ENCRYPTION_KEY before the upload, which keeps them one day', () => {
  const job = jobLines('plan-prod');
  const encryptIndex = stepIndex(job, /openssl enc -aes-256-cbc/);
  const uploadIndex = stepIndex(job, /uses: actions\/upload-artifact@/);
  assert.ok(encryptIndex >= 0 && encryptIndex < uploadIndex, 'encrypt, then upload');
  const encrypt = steps(job)[encryptIndex].join('\n');
  assert.ok(encrypt.includes("        if: steps.plan.outputs.has_changes == 'true'"));
  assert.ok(encrypt.includes('          PLAN_ENCRYPTION_KEY: ${{ secrets.PLAN_ENCRYPTION_KEY }}'));
  assert.match(encrypt, /tar -czf prod-plan\.tar\.gz tfplan build/);
  assert.match(encrypt,
    /openssl enc -aes-256-cbc -pbkdf2 -salt -in prod-plan\.tar\.gz -out prod-plan\.tar\.gz\.enc -pass env:PLAN_ENCRYPTION_KEY/);
  assert.match(encrypt, /rm -f prod-plan\.tar\.gz tfplan/);

  const upload = steps(job)[uploadIndex].join('\n');
  assert.ok(upload.includes("        if: steps.plan.outputs.has_changes == 'true'"));
  assert.ok(upload.includes('          path: envs/prod/prod-plan.tar.gz.enc'));
  assert.ok(upload.includes('          retention-days: 1'));
  assert.ok(upload.includes('          if-no-files-found: error'));

  const all = lines(cdPath);
  assert.equal(all.filter((line) => /upload-artifact@/.test(line)).length, 1, 'only one upload, the encrypted file');
  // The key reaches openssl through the environment only, never as an
  // argument (-pass pass:...) that the process list would show.
  for (const script of runScripts(all)) {
    assert.equal(/-pass pass:|-k |PLAN_ENCRYPTION_KEY=/.test(script.text), false, `cd.yml:${script.line}`);
  }
  assert.equal(all.filter((line) => /secrets\./.test(line)).length, 2, 'the key is read in two steps only');
});

test('deploy-prod waits in the prod environment and runs the approved plan, without a new plan', () => {
  const job = jobLines('deploy-prod');
  assert.ok(job.includes('    needs: plan-prod'));
  assert.ok(job.includes('    environment: prod'));
  assert.equal(condition(job),
    "needs.plan-prod.outputs.has_changes == 'true' && " +
    "github.ref == 'refs/heads/main' && " +
    "vars.TF_STATE_BUCKET != '' && " +
    "vars.AWS_APPLY_PROD_ROLE_ARN != ''");
  const download = stepIndex(job, /uses: actions\/download-artifact@/);
  const decrypt = stepIndex(job, /openssl enc -d -aes-256-cbc -pbkdf2/);
  const init = stepIndex(job, /terraform init /);
  const deploy = stepIndex(job, /terraform apply /);
  assert.ok(download >= 0 && download < decrypt && decrypt < init && init < deploy,
    'download, decrypt and unpack, init, then deploy');
  const decryptText = steps(job)[decrypt].join('\n');
  assert.ok(decryptText.includes('          PLAN_ENCRYPTION_KEY: ${{ secrets.PLAN_ENCRYPTION_KEY }}'));
  assert.match(decryptText,
    /openssl enc -d -aes-256-cbc -pbkdf2 -in prod-plan\.tar\.gz\.enc -out prod-plan\.tar\.gz -pass env:PLAN_ENCRYPTION_KEY/);
  assert.match(decryptText, /tar -xzf prod-plan\.tar\.gz/);
  assert.match(steps(job)[deploy].join('\n'),
    /terraform apply -input=false -no-color -lock-timeout=60s tfplan \| tee apply\.txt/);
  assert.equal(job.some((line) => /terraform plan|-auto-approve|upload-artifact/.test(line)), false,
    'no new plan and no upload in deploy-prod');
  assert.ok(job.join('\n').includes('stale'), 'a comment explains that Terraform refuses a stale plan');
});

// The sed command of a summary script.
function sedPattern(scriptText) {
  const match = /^\s*sed -E 's\/([^/]*)\/([^/]*)\/g' (\S+) > (\S+)$/m.exec(scriptText);
  assert.ok(match, 'one sed -E substitution with the g flag');
  return { pattern: match[1], replacement: match[2], input: match[3], output: match[4] };
}

test('every job summary reads only text in which the account ID is masked as in ci.yml', () => {
  const ciSummary = runScripts(jobLines('plan', ciPath)).find((s) => s.text.includes('GITHUB_STEP_SUMMARY'));
  const ciSed = sedPattern(ciSummary.text);
  const summaries = runScripts(lines(cdPath)).filter((s) => s.text.includes('GITHUB_STEP_SUMMARY'));
  assert.ok(summaries.length >= 5, 'plan and result summaries of the three jobs, and the skip message');
  let masked = 0;
  for (const script of summaries) {
    if (!/plan\.txt|apply\.txt/.test(script.text)) {
      continue;
    }
    masked += 1;
    const sed = sedPattern(script.text);
    assert.equal(sed.pattern, ciSed.pattern, `cd.yml:${script.line} must mask like ci.yml`);
    assert.equal(sed.replacement, ciSed.replacement);
    assert.match(sed.output, /-masked\.txt$/);
    const after = script.text.split('\n').slice(script.text.split('\n').findIndex((l) => l.includes('sed -E')) + 1).join('\n');
    assert.equal(new RegExp(`(^|[^-])${sed.input.replace('.', '\\.')}`).test(after), false,
      `cd.yml:${script.line} must not read ${sed.input} after the sed line`);
  }
  assert.ok(masked >= 4, 'the plan of dev and prod and the results of both deployments are masked');
});
