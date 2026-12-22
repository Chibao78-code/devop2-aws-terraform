'use strict';

// QA tests for .github/workflows/drift.yml and the runbook section "Handling
// drift (Task 15)" (Task 15, tester). They add checks that
// drift-workflow.test.js does not make: the job token reaches only the issue
// step; the state step fails on every error except a missing state object;
// the environment name is checked before it reaches the title and jq; the
// issue body stays below the GitHub limit even in the worst case; the run
// scripts are balanced for bash quotes and blocks; the runbook commands are
// read-only or marked as changes; and the messages that the PO looks for in
// the evidence match the workflow. Every checker also runs on a broken copy
// of the text (positive control), so a check that cannot fail is caught.
// The files are read as text; no program is started and no network is used.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const repoRoot = path.join(__dirname, '..', '..');
const driftPath = path.join(repoRoot, '.github', 'workflows', 'drift.yml');
const runbookPath = path.join(repoRoot, 'docs', 'runbook.md');
const learningPath = path.join(repoRoot, 'docs', 'learning', 'task-15.md');
const evidencePath = path.join(repoRoot, 'docs', 'evidence', 'task-15.md');

// GitHub refuses a longer issue body or comment ("Body is too long (maximum
// is 65536 characters)", the error of the REST API).
const issueBodyLimitCharacters = 65536;

// A generous upper bound for one %s value in the issue body: the environment
// name, the run URL, the date, the Plan: line or a byte count.
const worstCaseArgumentCharacters = 256;

// Terraform v1.17.3, internal/command/state_list.go, errStateNotFound: the
// error of "terraform state list" when the backend holds no state object.
const terraformNoStateMessage = 'No state file was found!';

// The lookup attribute keys of "aws cloudtrail lookup-events" (AWS CLI
// command reference, --lookup-attributes).
const lookupAttributeKeys = [
  'EventId', 'EventName', 'ReadOnly', 'Username',
  'ResourceType', 'ResourceName', 'EventSource', 'AccessKeyId',
];

function read(file) {
  return fs.readFileSync(file).toString('utf8');
}

function indentOf(line) {
  return line.length - line.trimStart().length;
}

// The lines of the job drift, to the end of the file (it is the only job).
function jobBody(lines) {
  const jobsIndex = lines.indexOf('jobs:');
  assert.notEqual(jobsIndex, -1, 'the workflow must have a top-level jobs: key');
  const start = lines.indexOf('  drift:', jobsIndex);
  assert.notEqual(start, -1, 'job drift not found');
  return lines.slice(start + 1);
}

// The steps of a job, as arrays of lines, each starting at "      - ".
function stepsOf(job) {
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

// The lines of the run script of a step (block or inline).
function scriptOf(step) {
  const index = step.findIndex((line) => /^ {8}run: /.test(line));
  if (index === -1) {
    return [];
  }
  const value = step[index].replace(/^ {8}run: /, '');
  if (value !== '|') {
    return [value];
  }
  const body = [];
  for (let i = index + 1; i < step.length; i += 1) {
    if (step[i].trim() !== '' && indentOf(step[i]) <= 8) {
      break;
    }
    body.push(step[i]);
  }
  return body;
}

// Script lines without indentation, blank lines and comments.
function codeLines(script) {
  return script.map((line) => line.trim()).filter((line) => line !== '' && !line.startsWith('#'));
}

function stepMatching(text, pattern) {
  const found = stepsOf(jobBody(text.split('\n'))).filter((step) => codeLines(scriptOf(step)).some((l) => pattern.test(l)));
  assert.equal(found.length, 1, `exactly one step runs a line that matches ${pattern}`);
  return found[0];
}

function section(text, heading) {
  const lines = text.split('\n');
  const start = lines.indexOf(heading);
  assert.notEqual(start, -1, `heading not found: ${heading}`);
  let end = lines.length;
  for (let i = start + 1; i < lines.length; i += 1) {
    if (/^## /.test(lines[i])) {
      end = i;
      break;
    }
  }
  return lines.slice(start + 1, end);
}

// --- Checkers. Each returns a list of problems; an empty list is a pass. ---

// GH_TOKEN and github.token: only in the env of the one step that runs gh.
function tokenScopeProblems(text) {
  const problems = [];
  const lines = text.split('\n');
  const job = jobBody(lines);
  const steps = stepsOf(job);
  const inSteps = new Set(steps.flat());
  const tokenPattern = /GH_TOKEN|github\.token|GITHUB_TOKEN/;
  lines.forEach((line, i) => {
    if (tokenPattern.test(line) && !line.trim().startsWith('#') && !inSteps.has(line)) {
      problems.push(`drift.yml:${i + 1}: token outside a step`);
    }
  });
  for (const step of steps) {
    const usesGh = codeLines(scriptOf(step)).some((l) => /(^|\s|\()gh\s/.test(l));
    const hasToken = step.some((l) => tokenPattern.test(l) && !l.trim().startsWith('#'));
    if (hasToken && !usesGh) {
      problems.push(`step "${step[0].trim()}" holds the token but runs no gh command`);
    }
    if (usesGh && !step.some((l) => /^ {10}GH_TOKEN: \$\{\{ github\.token \}\}$/.test(l))) {
      problems.push(`step "${step[0].trim()}" runs gh without GH_TOKEN in its own env`);
    }
  }
  if (steps.filter((step) => step.some((l) => tokenPattern.test(l) && !l.trim().startsWith('#'))).length !== 1) {
    problems.push('exactly one step must hold the token');
  }
  return problems;
}

// The state step: a missing state object and an empty list mean "not
// deployed"; every other error of terraform state list fails the step.
function stateStepProblems(text) {
  const problems = [];
  const code = codeLines(scriptOf(stepMatching(text, /terraform state list/)));
  const expectHead = [
    'if resources="$(terraform state list 2> state-list.err)"; then',
    ':',
  ];
  expectHead.forEach((line, i) => {
    if (code[i] !== line) {
      problems.push(`line ${i + 1} of the state script must be: ${line}`);
    }
  });
  const grep = /^elif grep -q '([^']+)' state-list\.err; then$/.exec(code[2] || '');
  if (!grep) {
    problems.push('the second branch must grep the captured error output');
  } else if (grep[1].length < 10 || !terraformNoStateMessage.includes(grep[1])) {
    problems.push(`the grep text "${grep[1]}" is not part of the Terraform message "${terraformNoStateMessage}"`);
  }
  if (code[3] !== 'resources=""') {
    problems.push('a missing state object must count as an empty list');
  }
  if (code[4] !== 'else') {
    problems.push('the third branch must be the else of the first if');
  }
  const fi = code.indexOf('fi', 5);
  const otherwise = code.slice(5, fi === -1 ? code.length : fi);
  if (!otherwise.some((l) => /^exit [1-9][0-9]*$/.test(l))) {
    problems.push('any other error of terraform state list must fail the step');
  }
  if (otherwise.some((l) => /deployed=/.test(l))) {
    problems.push('the error branch must not write the deployed output');
  }
  if (code.some((l) => /2>&1|\|\|\s*true|set \+e/.test(l))) {
    problems.push('the state script must not merge stderr into the list or hide a failure');
  }
  return problems;
}

// The environment name: checked against dev and prod before the title and
// the jq string are built, and only issue_title reaches jq.
function environmentGuardProblems(text) {
  const problems = [];
  const code = codeLines(scriptOf(stepMatching(text, /gh issue /)));
  const caseIndex = code.indexOf('case "${ENVIRONMENT}" in');
  const esacIndex = code.indexOf('esac', caseIndex);
  const titleIndex = code.indexOf('issue_title="Drift detected: ${ENVIRONMENT}"');
  const firstGh = code.findIndex((l) => /\bgh issue /.test(l));
  if (caseIndex === -1 || esacIndex === -1) {
    problems.push('no case statement on ENVIRONMENT');
    return problems;
  }
  const branches = code.slice(caseIndex + 1, esacIndex);
  if (branches[0] !== 'dev|prod) ;;') {
    problems.push('the first branch must accept exactly dev and prod');
  }
  const star = branches.indexOf('*)');
  if (star === -1 || !branches.slice(star).some((l) => /^exit [1-9][0-9]*$/.test(l))) {
    problems.push('any other name must stop the step with a non-zero exit code');
  }
  if (!(titleIndex > esacIndex)) {
    problems.push('the title must be built after the check');
  }
  if (!(firstGh > titleIndex)) {
    problems.push('no gh command may run before the title is built');
  }
  const list = code.find((l) => /\bgh issue list\b/.test(l)) || '';
  const variables = [...list.matchAll(/\$\{([A-Za-z_][A-Za-z0-9_]*)\}/g)].map((m) => m[1]);
  if (variables.length !== 1 || variables[0] !== 'issue_title') {
    problems.push(`the gh issue list line must use only \${issue_title}, found: ${variables.join(', ')}`);
  }
  return problems;
}

// The issue body: every line of the block that writes issue-body.md is a
// printf, the cut of the plan or the if around the cut note, and the
// worst-case size stays below the GitHub limit.
function bodySize(text) {
  const problems = [];
  const code = codeLines(scriptOf(stepMatching(text, /gh issue /)));
  const limitLine = code.find((l) => /^limit_bytes=[0-9]+$/.test(l));
  const limit = limitLine ? Number(limitLine.split('=')[1]) : NaN;
  const start = code.indexOf('{');
  const end = code.indexOf('} > issue-body.md');
  if (Number.isNaN(limit) || start === -1 || end === -1 || end < start) {
    return { total: Infinity, problems: ['no limit_bytes or no block that writes issue-body.md'] };
  }
  let total = 0;
  for (const line of code.slice(start + 1, end)) {
    const printf = /^printf (?:-- )?'([^']*)'/.exec(line);
    if (printf) {
      const format = printf[1];
      const escapes = (format.match(/\\n/g) || []).length;
      const placeholders = (format.match(/%s/g) || []).length;
      total += format.length - escapes - (2 * placeholders) + (placeholders * worstCaseArgumentCharacters);
    } else if (line === 'head -c "${limit_bytes}" plan-masked.txt') {
      // A cut by bytes gives at most limit characters.
      total += limit;
    } else if (line === 'if [ "${size_bytes}" -gt "${limit_bytes}" ]; then' || line === 'fi') {
      // Control lines write nothing.
    } else {
      problems.push(`unexpected line in the body block: ${line}`);
    }
  }
  if (!(total < issueBodyLimitCharacters)) {
    problems.push(`the worst-case body has ${total} characters, not below ${issueBodyLimitCharacters}`);
  }
  return { total, problems };
}

// Bash syntax that no tool of this repository checks: each code line has an
// even number of unescaped single and double quotes, and if/fi, case/esac
// and { } are balanced in every script.
function shellBalanceProblems(text) {
  const problems = [];
  for (const step of stepsOf(jobBody(text.split('\n')))) {
    const code = codeLines(scriptOf(step));
    for (const line of code) {
      const unescaped = line.replace(/\\["'\\]/g, '');
      if ((unescaped.match(/'/g) || []).length % 2 !== 0) {
        problems.push(`odd number of single quotes: ${line}`);
      }
      if ((unescaped.match(/"/g) || []).length % 2 !== 0) {
        problems.push(`odd number of double quotes: ${line}`);
      }
    }
    const count = (pattern) => code.filter((l) => pattern.test(l)).length;
    if (count(/^if\s/) !== count(/^fi$/)) {
      problems.push(`if and fi do not match in "${step[0].trim()}"`);
    }
    if (count(/^case\s.*\sin$/) !== count(/^esac$/)) {
      problems.push(`case and esac do not match in "${step[0].trim()}"`);
    }
    if (count(/^\{$/) !== count(/^\}( [>|].*)?$/)) {
      problems.push(`{ and } do not match in "${step[0].trim()}"`);
    }
  }
  return problems;
}

// The runbook section: the five steps and the limits, read-only CloudTrail
// commands with the Region, and every command that changes AWS marked.
function runbookProblems(text) {
  const problems = [];
  const lines = section(text, '## Handling drift (Task 15)');
  for (const heading of [
    '### 1. Read the issue',
    '### 2. Find who made the change',
    '### 3. Tell a console change from code that is not deployed',
    '### 4. Decide: revert or adopt',
    '### 5. Close the issue',
    '### Limits',
  ]) {
    if (!lines.includes(heading)) {
      problems.push(`missing heading: ${heading}`);
    }
  }
  const lookups = lines.filter((l) => /aws cloudtrail lookup-events/.test(l));
  if (lookups.length === 0) {
    problems.push('no aws cloudtrail lookup-events command');
  }
  for (const line of lookups) {
    if (!/--region ap-southeast-1(\s|$)/.test(line)) {
      problems.push(`lookup-events without --region ap-southeast-1: ${line.trim()}`);
    }
    const attributes = [...line.matchAll(/AttributeKey=([A-Za-z]+),AttributeValue=/g)].map((m) => m[1]);
    if ((line.match(/--lookup-attributes/g) || []).length !== 1 || attributes.length !== 1 ||
      !lookupAttributeKeys.includes(attributes[0])) {
      problems.push(`lookup-events needs exactly one documented lookup attribute: ${line.trim()}`);
    }
  }
  const awsCommands = lines.filter((l) => /^\s*aws\s/.test(l));
  for (const line of awsCommands) {
    if (!/^\s*aws cloudtrail lookup-events\s/.test(line)) {
      problems.push(`an AWS CLI command other than lookup-events: ${line.trim()}`);
    }
  }
  for (const line of lines.filter((l) => /terraform (apply|destroy)/.test(l))) {
    if (!/changes AWS/.test(line)) {
      problems.push(`a command that changes AWS without the mark: ${line.trim()}`);
    }
  }
  const joined = lines.join('\n');
  if (!/gh issue close /.test(joined) || !/close the issue by hand/.test(joined)) {
    problems.push('closing the issue must be a manual step');
  }
  if (!/not drift/.test(joined) || !/`bootstrap\/` is not checked/.test(joined)) {
    problems.push('the limits must name resources outside the state and bootstrap/');
  }
  return problems;
}

// --- Tests on the committed files. ---

const drift = read(driftPath);
const runbook = read(runbookPath);

test('QA: the job token reaches only the step that runs gh, through its own env', () => {
  assert.deepEqual(tokenScopeProblems(drift), []);
});

test('QA: the state step treats an empty list and a missing state object as not deployed, and fails on any other error', () => {
  assert.deepEqual(stateStepProblems(drift), []);
});

test('QA: the environment name is checked before the title and the jq string are built', () => {
  assert.deepEqual(environmentGuardProblems(drift), []);
});

test('QA: the worst-case issue body stays below 65536 characters', () => {
  const { total, problems } = bodySize(drift);
  assert.deepEqual(problems, []);
  // 60000 for the plan, plus the text around it with 256 characters for
  // every %s; the real text around the plan is far shorter.
  assert.ok(total > 60000 && total < issueBodyLimitCharacters, `worst case ${total}`);
});

test('QA: every run script has balanced quotes, if/fi, case/esac and braces', () => {
  assert.deepEqual(shellBalanceProblems(drift), []);
});

test('QA: the runbook section has the steps and limits, read-only CloudTrail commands with the Region, and marks changes', () => {
  assert.deepEqual(runbookProblems(runbook), []);
});

test('QA: the CloudTrail commands of the learning note and the evidence name the Region', () => {
  for (const file of [learningPath, evidencePath]) {
    const lookups = read(file).split('\n').filter((l) => /aws cloudtrail lookup-events/.test(l));
    assert.ok(lookups.length >= 1, `${path.basename(file)} has a lookup-events command`);
    for (const line of lookups) {
      assert.match(line, /--region ap-southeast-1(\s|$)/, `${path.basename(file)}: ${line.trim()}`);
      assert.match(line, /--lookup-attributes AttributeKey=EventName,AttributeValue=CreateTags /);
    }
  }
});

test('QA: the messages the PO looks for match drift.yml', () => {
  const learning = read(learningPath);
  const evidence = read(evidencePath);
  const skip = /'## Drift detection: %s\\n\\n(skipped: [^']*?)\\n'/.exec(drift);
  assert.ok(skip, 'the skip message of the state step');
  assert.ok(learning.includes(skip[1].replace(/%s/g, 'dev')), 'the learning note quotes the skip message for dev');
  const short = skip[1].slice(0, skip[1].indexOf(')') + 1).replace('%s', '<env>');
  assert.ok(runbook.includes(short), `the runbook table quotes "${short}"`);
  // The evidence asks for "skipped: state is empty"; the summary has the
  // words "skipped:" and "state is empty", not that exact phrase (R15-04).
  assert.ok(evidence.includes('state is empty') && skip[1].includes('state is empty'));
  assert.ok(skip[1].startsWith('skipped: '));

  const noDrift = 'No drift: the resources match the code on main.';
  assert.ok(drift.includes(noDrift));
  assert.ok(runbook.includes(noDrift));
  assert.ok(learning.includes(noDrift));

  assert.ok(drift.includes('issue_title="Drift detected: ${ENVIRONMENT}"'));
  for (const doc of [runbook, learning, evidence]) {
    assert.ok(doc.includes('Drift detected: dev') || doc.includes('Drift detected: <env>'));
  }
  assert.ok(drift.split('\n').includes('name: Drift detection'));
  assert.ok(runbook.includes('**Drift detection**') && learning.includes('**Drift detection**'));
});

// --- Positive controls: each checker finds a fault in a broken copy. ---

function broken(text, pattern, replacement) {
  const result = text.replace(pattern, replacement);
  assert.notEqual(result, text, `the mutation ${pattern} must change the text`);
  return result;
}

test('QA positive control: every checker reports the fault of a broken copy', () => {
  const cases = [
    ['token in the job env', tokenScopeProblems,
      broken(drift, '      TF_IN_AUTOMATION: "true"', '      TF_IN_AUTOMATION: "true"\n      GH_TOKEN: ${{ github.token }}')],
    ['token in the plan step', tokenScopeProblems,
      broken(drift, /(        if: steps\.state\.outputs\.deployed == 'true'\n        env:\n)/, '$1          GH_TOKEN: ${{ github.token }}\n')],
    ['state error ignored', stateStepProblems,
      broken(drift, /(cat state-list\.err >&2\n\s*)exit 1/, '$1exit 0')],
    ['stderr merged into the list', stateStepProblems,
      broken(drift, '2> state-list.err)', '2>&1)')],
    ['grep text not from Terraform', stateStepProblems,
      broken(drift, "grep -q 'No state file was found'", "grep -q 'No state was found here'")],
    ['other names accepted', environmentGuardProblems,
      broken(drift, /(Unexpected environment name\."\n\s*)exit 1/, '$1exit 0')],
    ['environment name in jq', environmentGuardProblems,
      broken(drift, '\\"${issue_title}\\"', '\\"Drift detected: ${ENVIRONMENT}\\"')],
    ['plan cut too late', (t) => bodySize(t).problems,
      broken(drift, 'limit_bytes=60000', 'limit_bytes=65000')],
    ['unknown command in the body', (t) => bodySize(t).problems,
      broken(drift, "            printf '</details>\\n\\n'", "            cat plan.txt\n            printf '</details>\\n\\n'")],
    ['apostrophe inside single quotes', shellBalanceProblems,
      broken(drift, 'so there is nothing to compare', "so there's nothing to compare")],
    ['missing fi', shellBalanceProblems,
      broken(drift, /(echo "deployed=false" >> "\$\{GITHUB_OUTPUT\}"\n[^\n]*\n)\s*fi\n/, '$1')],
    ['lookup without the Region', runbookProblems,
      broken(runbook, 'aws cloudtrail lookup-events --region ap-southeast-1 --lookup-attributes AttributeKey=ResourceName',
        'aws cloudtrail lookup-events --lookup-attributes AttributeKey=ResourceName')],
    ['two lookup attributes', runbookProblems,
      broken(runbook, 'AttributeKey=EventName,AttributeValue=CreateTags',
        'AttributeKey=EventName,AttributeValue=CreateTags AttributeKey=Username,AttributeValue=x')],
    ['unmarked change', runbookProblems,
      broken(runbook, /(only the drift, then `terraform apply tfplan`) \(\*\*changes AWS\*\*\)/, '$1')],
  ];
  for (const [name, checker, text] of cases) {
    assert.ok(checker(text).length > 0, `the checker must report: ${name}`);
  }
});
