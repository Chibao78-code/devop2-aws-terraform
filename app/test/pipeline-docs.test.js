'use strict';

// The documents of the pipelines must say what the workflows do: the role
// ARNs are repository secrets, the plans of pull requests and of the drift
// check take no state lock, a skipped job does not block a merge, a running
// deployment must not be cancelled, and the alert subscription can be
// confirmed so that unsubscribing needs AWS credentials. The files are read
// as text; no program is started and no network is used. This file is ASCII
// only, so the Vietnamese learning notes are checked only for ASCII parts.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const repoRoot = path.join(__dirname, '..', '..');

function read(relative) {
  return fs.readFileSync(path.join(repoRoot, relative)).toString('utf8');
}

// The lines of a section, from its heading to the next heading of the same
// or a higher level.
function section(text, heading) {
  const all = text.split('\n');
  const start = all.indexOf(heading);
  assert.notEqual(start, -1, `heading not found: ${heading}`);
  const level = /^#+/.exec(heading)[0].length;
  let end = all.length;
  for (let i = start + 1; i < all.length; i += 1) {
    const m = /^(#+)\s/.exec(all[i]);
    if (m && m[1].length <= level) {
      end = i;
      break;
    }
  }
  return all.slice(start + 1, end).join('\n');
}

// The first Markdown table after each line that matches the pattern, as
// arrays of trimmed lines.
function tablesAfter(text, pattern) {
  const all = text.split('\n');
  const tables = [];
  all.forEach((line, index) => {
    if (!pattern.test(line)) {
      return;
    }
    let i = index + 1;
    while (i < all.length && !/^\s*\|/.test(all[i])) {
      if (/^#/.test(all[i])) {
        return;
      }
      i += 1;
    }
    const rows = [];
    while (i < all.length && /^\s*\|/.test(all[i])) {
      rows.push(all[i].trim());
      i += 1;
    }
    tables.push(rows);
  });
  return tables;
}

const runbook = read('docs/runbook.md');
const roleSecrets = ['AWS_PLAN_ROLE_ARN', 'AWS_APPLY_DEV_ROLE_ARN', 'AWS_APPLY_PROD_ROLE_ARN'];
const skippedJobDoc = 'https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-jobs-with-conditions';

test('the runbook lists the role ARNs under the Secrets tab, never under the Variables tab', () => {
  const variableTables = tablesAfter(runbook, /tab \*\*Variables\*\*/);
  assert.ok(variableTables.length >= 2, 'the setup of Task 13 and Task 14 each have a Variables table');
  for (const rows of variableTables) {
    assert.equal(rows.some((row) => /_ROLE_ARN/.test(row)), false, rows.join('\n'));
  }
  const secretRows = tablesAfter(runbook, /tab \*\*Secrets\*\*/).flat();
  for (const name of roleSecrets) {
    assert.ok(secretRows.some((row) => row.startsWith(`| \`${name}\` |`)), `${name} is in a Secrets table`);
  }
});

test('the runbook section of the pull request plans lists every case in which plan is skipped, and the lock', () => {
  const ci = section(runbook, '## CI plans for pull requests (Task 13)');
  for (const part of ['`TF_STATE_BUCKET`', 'fork', 'Dependabot', '`checks`', 'needs: checks', 'github.actor', '-lock=false']) {
    assert.ok(ci.includes(part), `the section names ${part}`);
  }
  assert.equal(/Error acquiring the state lock/.test(ci), false, 'the plan of a pull request takes no lock');
});

test('the CD section no longer says that a drift run can block deploy-dev on the lock', () => {
  const cd = section(runbook, '## CD deployments (Task 14)');
  assert.equal(/during a drift run/.test(cd), false);
  assert.ok(cd.includes('A deployment job was cancelled or timed out (Task 16)'), 'If a job fails points to the recovery');
  assert.ok(cd.includes('`TF_STATE_BUCKET`'), 'the switch of the jobs');
});

test('the runbook says what to do after a deployment job was cancelled or timed out', () => {
  const recovery = section(runbook, '## A deployment job was cancelled or timed out (Task 16)');
  for (const part of [
    'https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-cancellation',
    '7500 ms',
    'Error acquiring the state lock',
    '"Verify state locking (Task 2)"',
    'terraform plan',
    'line by line',
    'ask the tech lead',
    'timeout-minutes',
  ]) {
    assert.ok(recovery.includes(part), `the recovery names ${part}`);
  }
});

test('the drift section says that the drift plan takes no lock and can show a deployment in progress', () => {
  const drift = section(runbook, '## Handling drift (Task 15)');
  assert.ok(drift.includes('-lock=false'));
  assert.ok(drift.includes('repository secret `AWS_PLAN_ROLE_ARN`'));
  assert.equal(/repository variables `TF_STATE_BUCKET` and `AWS_PLAN_ROLE_ARN`/.test(drift), false);
});

test('the runbook offers a confirmation of the alert subscription that needs AWS credentials to unsubscribe', () => {
  const confirm = section(runbook, '### Confirm the email subscription');
  const command = confirm.split('\n').find((line) => /aws sns confirm-subscription /.test(line));
  assert.ok(command, 'an aws sns confirm-subscription command');
  for (const option of ['--topic-arn', '--token', '--authenticate-on-unsubscribe true', '--region ap-southeast-1']) {
    assert.ok(command.includes(option), option);
  }
  assert.ok(confirm.includes('https://docs.aws.amazon.com/cli/latest/reference/sns/confirm-subscription.html'));
  assert.match(confirm, /\*\*changes AWS\*\*/);
});

test('no document says that a skipped required check blocks a merge, and the ADR cites the GitHub doc', () => {
  for (const file of ['docs/adr/0005-github-oidc-for-ci.md', 'docs/runbook.md', 'README.md', 'docs/architecture.md']) {
    assert.equal(/skipped required check would block|skipped required check blocks/i.test(read(file)), false, file);
  }
  assert.ok(read('docs/adr/0005-github-oidc-for-ci.md').includes(skippedJobDoc));
  assert.ok(read('docs/learning/task-13.md').includes(skippedJobDoc));
});

test('the ADRs, the README and the architecture describe the secrets and the lock as the workflows do', () => {
  const adr5 = read('docs/adr/0005-github-oidc-for-ci.md');
  const adr6 = read('docs/adr/0006-ci-apply-roles-and-plan-encryption.md');
  const adr9 = read('docs/adr/0009-drift-detection.md');
  assert.equal(/The role ARN is a repository variable/.test(adr5), false);
  assert.ok(adr5.includes('-lock=false'));
  for (const name of roleSecrets) {
    assert.ok(adr6.includes(`\`${name}\``), `ADR 0006 names ${name}`);
  }
  assert.equal(/-lock-timeout=5m|waits only 60 seconds/.test(adr9), false, 'ADR 0009 describes the plan without the lock');
  assert.ok(adr9.includes('-lock=false'));
  const pipelines = section(read('README.md'), '## Pipelines');
  assert.ok(pipelines.includes('repository secrets'));
  assert.equal(/sets its repository variables/.test(pipelines), false);
  const architecture = read('docs/architecture.md');
  assert.equal(/`TF_STATE_BUCKET` and `AWS_PLAN_ROLE_ARN` exist/.test(architecture), false);
  assert.ok(architecture.includes('-lock=false'));
});

test('the learning notes describe the secrets, the lock and the download retries', () => {
  const task13 = read('docs/learning/task-13.md');
  const task14 = read('docs/learning/task-14.md');
  const task15 = read('docs/learning/task-15.md');
  for (const [name, text] of [['task-13', task13], ['task-15', task15]]) {
    assert.equal(/vars\.AWS_PLAN_ROLE_ARN|-lock-timeout=5m/.test(text), false, name);
    assert.ok(text.includes('-lock=false'), name);
  }
  assert.ok(task13.includes('secrets.AWS_PLAN_ROLE_ARN'));
  for (const [name, text] of [['task-13', task13], ['task-14', task14]]) {
    assert.ok(text.includes('tab **Secrets**'), `${name} names the Secrets tab`);
    for (const rows of tablesAfter(text, /tab \*\*Variables\*\*/)) {
      assert.equal(rows.some((row) => /_ROLE_ARN/.test(row)), false, `${name}: ${rows.join('\n')}`);
    }
  }
  assert.ok(read('docs/learning/task-09.md').includes('release download failed 5 times, giving up'));
});
