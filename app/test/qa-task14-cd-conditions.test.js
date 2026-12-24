'use strict';

// QA round 2 for Task 14 (R14-01, tester). The job conditions of
// .github/workflows/cd.yml are evaluated with an evaluator written apart from
// the one in cd-workflow.test.js, so the two can disagree, and the results
// are compared with docs/backlog/task-14.md, not with cd.yml.
//
// GitHub rules used (GitHub docs, read 2026-12-22):
// - Expressions, "Status check functions": a default status check of
//   success() is applied unless the if includes one of success(), always(),
//   cancelled(), failure(); cancelled() returns true if the workflow was
//   cancelled; failure() returns true if any ancestor job fails.
// - Workflow syntax, jobs.<job_id>.needs: "a failure or skip applies to all
//   jobs in the dependency chain from the point of failure or skip onwards",
//   unless a job's condition makes it continue. Modelled as: success() is
//   true only when every ancestor job, direct or not, succeeded.
// - Contexts, needs: only direct needs; needs.<job_id>.result is success,
//   failure, cancelled or skipped; needs.<job_id>.outputs.<name> is a string.
// - Expressions, "Operators" and "Functions": strings compare without case;
//   operands of different types are turned into numbers (null 0, true 1,
//   false 0, a string parsed as a JSON number, '' 0, otherwise NaN); falsy
//   values are false, 0, -0, '' and null; a Boolean cast to a string is
//   'true' or 'false'.
//
// Two ways a job ends "cancelled" are kept apart: the whole run was
// cancelled (cancelled() is true for later jobs), and only the job was
// cancelled while the run goes on, for example a pending job that a newer
// job of the same concurrency group replaces (GitHub docs, "Control the
// concurrency of workflows and jobs"). Whether cancelled() is true in the
// second case is not documented; a correct condition must not depend on it.
//
// The bash logic of the step "Check whether prod is deployed" is modelled by
// hand (it plans when prod has resources or the run was started by hand,
// as the backlog says); the step condition of the plan step and the job
// output expression are read from cd.yml. The file is read as text; no
// program is started and no network is used.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const cdPath = path.join(__dirname, '..', '..', '.github', 'workflows', 'cd.yml');
const all = fs.readFileSync(cdPath).toString('utf8').split('\n').map((l) => l.replace(/\r$/, ''));

// --- Expression evaluator ----------------------------------------------------

const STATUS_FUNCTIONS = ['success', 'always', 'cancelled', 'failure'];

function tokenize(text) {
  const tokens = [];
  let i = 0;
  while (i < text.length) {
    const c = text[i];
    if (/\s/.test(c)) {
      i += 1;
      continue;
    }
    const two = text.slice(i, i + 2);
    if (['&&', '||', '==', '!='].includes(two)) {
      tokens.push({ kind: 'op', text: two });
      i += 2;
      continue;
    }
    if ('()!'.includes(c)) {
      tokens.push({ kind: 'op', text: c });
      i += 1;
      continue;
    }
    if (c === "'") {
      // A string literal; '' inside it is one quote.
      let value = '';
      i += 1;
      for (;;) {
        assert.ok(i < text.length, `unterminated string in: ${text}`);
        if (text[i] === "'" && text[i + 1] === "'") {
          value += "'";
          i += 2;
        } else if (text[i] === "'") {
          i += 1;
          break;
        } else {
          value += text[i];
          i += 1;
        }
      }
      tokens.push({ kind: 'literal', value });
      continue;
    }
    const number = /^-?\d+(\.\d+)?/.exec(text.slice(i));
    if (number) {
      tokens.push({ kind: 'literal', value: Number(number[0]) });
      i += number[0].length;
      continue;
    }
    const word = /^[A-Za-z_][A-Za-z0-9_-]*(\.[A-Za-z_][A-Za-z0-9_-]*)*/.exec(text.slice(i));
    assert.ok(word, `cannot read the expression at: ${text.slice(i)}`);
    i += word[0].length;
    if (text.slice(i, i + 2) === '()') {
      tokens.push({ kind: 'call', name: word[0] });
      i += 2;
    } else if (word[0] === 'true' || word[0] === 'false') {
      tokens.push({ kind: 'literal', value: word[0] === 'true' });
    } else if (word[0] === 'null') {
      tokens.push({ kind: 'literal', value: null });
    } else {
      tokens.push({ kind: 'path', parts: word[0].split('.') });
    }
  }
  return tokens;
}

function typeOf(value) {
  return value === null ? 'null' : typeof value;
}

function toNumber(value) {
  switch (typeOf(value)) {
    case 'null':
      return 0;
    case 'boolean':
      return value ? 1 : 0;
    case 'number':
      return value;
    case 'string':
      if (value === '') {
        return 0;
      }
      return /^-?(0|[1-9]\d*)(\.\d+)?([eE][+-]?\d+)?$/.test(value) ? Number(value) : NaN;
    default:
      return NaN;
  }
}

function looseEqual(a, b) {
  if (typeOf(a) === typeOf(b)) {
    return typeof a === 'string' ? a.toLowerCase() === b.toLowerCase() : a === b;
  }
  return toNumber(a) === toNumber(b);
}

function isTruthy(value) {
  return !(value === false || value === 0 || value === '' || value === null);
}

function castToString(value) {
  if (value === null) {
    return '';
  }
  if (typeof value === 'boolean') {
    return value ? 'true' : 'false';
  }
  return String(value);
}

function hasStatusCheck(expression) {
  return tokenize(expression).some((t) => t.kind === 'call' && STATUS_FUNCTIONS.includes(t.name));
}

// Returns the value of the expression, not only its truth.
function evaluate(expression, context, functions) {
  const tokens = tokenize(expression);
  let at = 0;
  const isOp = (text) => at < tokens.length && tokens[at].kind === 'op' && tokens[at].text === text;

  function primary() {
    const token = tokens[at];
    assert.ok(token, `unexpected end of: ${expression}`);
    at += 1;
    if (token.kind === 'op' && token.text === '(') {
      const value = orExpr();
      assert.ok(isOp(')'), `missing ) in: ${expression}`);
      at += 1;
      return value;
    }
    if (token.kind === 'literal') {
      return token.value;
    }
    if (token.kind === 'call') {
      assert.ok(Object.hasOwn(functions, token.name), `unknown function ${token.name}()`);
      return functions[token.name]();
    }
    assert.equal(token.kind, 'path', `unexpected token in: ${expression}`);
    let value = context;
    for (const part of token.parts) {
      value = value !== null && typeof value === 'object' && Object.hasOwn(value, part) ? value[part] : null;
    }
    return value === undefined ? null : value;
  }
  function notExpr() {
    if (isOp('!')) {
      at += 1;
      return !isTruthy(notExpr());
    }
    return primary();
  }
  function equalityExpr() {
    let value = notExpr();
    while (isOp('==') || isOp('!=')) {
      const negate = tokens[at].text === '!=';
      at += 1;
      const equal = looseEqual(value, notExpr());
      value = negate ? !equal : equal;
    }
    return value;
  }
  function andExpr() {
    let value = equalityExpr();
    while (isOp('&&')) {
      at += 1;
      const right = equalityExpr();
      value = isTruthy(value) ? right : value;
    }
    return value;
  }
  function orExpr() {
    let value = andExpr();
    while (isOp('||')) {
      at += 1;
      const right = andExpr();
      value = isTruthy(value) ? value : right;
    }
    return value;
  }

  const value = orExpr();
  assert.equal(at, tokens.length, `tokens left over in: ${expression}`);
  return value;
}

// --- Reading cd.yml ----------------------------------------------------------

function indentOf(line) {
  return line.length - line.trimStart().length;
}

const jobsIndex = all.indexOf('jobs:');
const jobOrder = all.slice(jobsIndex + 1)
  .filter((l) => /^ {2}[A-Za-z0-9_-]+:\s*$/.test(l))
  .map((l) => l.trim().replace(/:$/, ''));

function jobBlock(name) {
  const start = all.findIndex((l, i) => i > jobsIndex && l === `  ${name}:`);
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

// The value of "<key>:" at the given indent; a folded block (">-") is joined
// with spaces, as YAML folds it.
function keyValue(block, indent, key) {
  const prefix = `${' '.repeat(indent)}${key}:`;
  const index = block.findIndex((l) => l === prefix || l.startsWith(`${prefix} `));
  if (index === -1) {
    return undefined;
  }
  const rest = block[index].slice(prefix.length).trim();
  if (rest !== '>-') {
    return rest;
  }
  const parts = [];
  for (let i = index + 1; i < block.length && (block[i].trim() === '' || indentOf(block[i]) > indent); i += 1) {
    parts.push(block[i].trim());
  }
  return parts.filter(Boolean).join(' ');
}

function stripBraces(value) {
  const match = /^\$\{\{\s*(.*?)\s*\}\}$/.exec(value);
  return match ? match[1] : value;
}

function needsOf(name) {
  const value = keyValue(jobBlock(name), 4, 'needs');
  return value === undefined ? [] : value.replace(/[[\]]/g, '').split(',').map((n) => n.trim()).filter(Boolean);
}

function ancestorsOf(name) {
  const seen = new Set();
  const stack = [...needsOf(name)];
  while (stack.length > 0) {
    const job = stack.pop();
    if (!seen.has(job)) {
      seen.add(job);
      stack.push(...needsOf(job));
    }
  }
  return [...seen];
}

// The step whose "id:" is the given id, as its lines.
function stepById(name, id) {
  const block = jobBlock(name);
  const idIndex = block.indexOf(`        id: ${id}`);
  assert.notEqual(idIndex, -1, `step ${id} not found in ${name}`);
  let start = idIndex;
  while (!/^ {6}- /.test(block[start])) {
    start -= 1;
  }
  let end = start + 1;
  while (end < block.length && !/^ {6}- /.test(block[end]) && (block[end].trim() === '' || indentOf(block[end]) > 6)) {
    end += 1;
  }
  return block.slice(start, end);
}

// Read once; the simulation runs thousands of times.
const NEEDS = Object.fromEntries(jobOrder.map((n) => [n, needsOf(n)]));
const ANCESTORS = Object.fromEntries(jobOrder.map((n) => [n, ancestorsOf(n)]));
const currentConditions = Object.fromEntries(jobOrder.map((n) => [n, keyValue(jobBlock(n), 4, 'if') || '']));
const planStepCondition = keyValue(stepById('plan-prod', 'plan'), 8, 'if');
const hasChangesOutput = (() => {
  const block = jobBlock('plan-prod');
  const start = block.indexOf('    outputs:');
  assert.notEqual(start, -1, 'plan-prod has outputs');
  return stripBraces(keyValue(block.slice(start), 6, 'has_changes'));
})();

// The conditions of plan-prod and deploy-prod at 79535ce, before the fix of
// R14-01 (git show 79535ce:.github/workflows/cd.yml).
const round1Conditions = {
  ...currentConditions,
  'plan-prod': "!failure() && !cancelled() && github.ref == 'refs/heads/main' && vars.TF_STATE_BUCKET != '' && " +
    "vars.AWS_PLAN_ROLE_ARN != '' && vars.AWS_APPLY_PROD_ROLE_ARN != ''",
  'deploy-prod': "needs.plan-prod.outputs.has_changes == 'true' && github.ref == 'refs/heads/main' && " +
    "vars.TF_STATE_BUCKET != '' && vars.AWS_APPLY_PROD_ROLE_ARN != ''",
};

// --- Simulation with the GitHub rules ----------------------------------------

// The outputs of plan-prod: the state step (modelled), then the plan step
// condition and the job output expression from cd.yml.
function planProdOutputs(s) {
  const stateOutputs = { plan: s.prod !== 'empty' || s.event === 'workflow_dispatch' ? 'true' : 'false' };
  const stepFunctions = { success: () => true, always: () => true, cancelled: () => false, failure: () => false };
  const stepExpression = hasStatusCheck(planStepCondition) ? planStepCondition : `success() && (${planStepCondition})`;
  const planRuns = isTruthy(evaluate(stepExpression, { steps: { state: { outputs: stateOutputs } } }, stepFunctions));
  // Exit code 2 (changes) for a full create of an empty prod or a changed
  // prod, 0 for no change.
  const planOutputs = planRuns ? { has_changes: s.prod === 'no-change' ? 'false' : 'true' } : {};
  return { has_changes: castToString(evaluate(hasChangesOutput, { steps: { plan: { outputs: planOutputs } } }, {})) };
}

// Runs the jobs in file order. s.outcomes gives how a job that starts ends:
// success (the default; for deploy-prod: it waits for the reviewer),
// failure, cancelled-run (the run is cancelled during the job) or
// cancelled-job (only this job is cancelled).
function simulate(s, conditions = currentConditions) {
  let runCancelled = false;
  const result = {};
  const outputs = {};
  for (const name of jobOrder) {
    const ancestors = ANCESTORS[name];
    const functions = {
      success: () => ancestors.every((a) => result[a] === 'success'),
      failure: () => ancestors.some((a) => result[a] === 'failure'),
      cancelled: () => runCancelled || (s.cancelledMeansRun === true && ancestors.some((a) => result[a] === 'cancelled')),
      always: () => true,
    };
    const condition = conditions[name];
    let expression = condition === '' ? 'success()' : condition;
    if (!hasStatusCheck(expression)) {
      expression = `success() && (${expression})`;
    }
    const context = {
      github: { ref: s.ref, event_name: s.event },
      vars: s.vars,
      needs: Object.fromEntries(NEEDS[name].map((n) => [n, { result: result[n], outputs: outputs[n] }])),
    };
    if (!isTruthy(evaluate(expression, context, functions))) {
      result[name] = 'skipped';
      outputs[name] = {};
      continue;
    }
    outputs[name] = name === 'plan-prod' ? planProdOutputs(s) : {};
    const outcome = s.outcomes[name] || 'success';
    if (outcome === 'cancelled-run') {
      result[name] = 'cancelled';
      runCancelled = true;
    } else {
      result[name] = outcome === 'cancelled-job' ? 'cancelled' : outcome;
    }
  }
  return result;
}

// --- Expected results from docs/backlog/task-14.md ---------------------------

function expected(s) {
  const onMain = s.ref === 'refs/heads/main';
  const set = (key) => s.vars[key] !== '';
  const ended = (name, started) => {
    if (!started) {
      return 'skipped';
    }
    const outcome = s.outcomes[name] || 'success';
    return outcome.startsWith('cancelled') ? 'cancelled' : outcome;
  };
  const cancelsRun = (name, started) => started && s.outcomes[name] === 'cancelled-run';

  // deploy-dev: only when DEV_AUTO_APPLY is true and the state bucket
  // variable is set, on main. The role ARNs are repository secrets, which a
  // job condition cannot read, so they do not gate the jobs.
  const devStarted = onMain && s.vars.DEV_AUTO_APPLY.toLowerCase() === 'true' &&
    set('TF_STATE_BUCKET');
  const dev = ended('deploy-dev', devStarted);
  // plan-prod: after deploy-dev succeeded or was skipped, when the state
  // bucket variable is set, on main, in a run that goes on.
  const planStarted = !cancelsRun('deploy-dev', devStarted) && (dev === 'success' || dev === 'skipped') &&
    onMain && set('TF_STATE_BUCKET');
  const plan = ended('plan-prod', planStarted);
  // Changes: a deployed prod whose plan differs, or a manual run on an empty
  // state (a full create). A push on an empty state makes no plan.
  const changes = s.prod === 'changes' || (s.prod === 'empty' && s.event === 'workflow_dispatch');
  // deploy-prod: only after a successful plan with changes, on main, with
  // the state bucket variable, in a run that goes on; deploy-dev may be
  // skipped.
  const prodStarted = !cancelsRun('deploy-dev', devStarted) && !cancelsRun('plan-prod', planStarted) &&
    plan === 'success' && changes && onMain && set('TF_STATE_BUCKET');
  return { 'deploy-dev': dev, 'plan-prod': plan, 'deploy-prod': ended('deploy-prod', prodStarted) };
}

// The repository variables that the job conditions read.
const FULL_VARS = {
  DEV_AUTO_APPLY: 'true',
  TF_STATE_BUCKET: 'devop2-tfstate-a1b2c3',
};

// Before the role ARNs moved to repository secrets they were variables, and
// round1Conditions read them. The positive control adds them, set, so the old
// conditions see the variables they were written for.
const ROUND1_ROLE_VARS = {
  AWS_PLAN_ROLE_ARN: 'plan-role',
  AWS_APPLY_DEV_ROLE_ARN: 'dev-role',
  AWS_APPLY_PROD_ROLE_ARN: 'prod-role',
};

function scenarios() {
  const list = [];
  const varSets = [
    {},
    { TF_STATE_BUCKET: '' },
  ];
  for (const event of ['push', 'workflow_dispatch']) {
    for (const ref of ['refs/heads/main', 'refs/heads/task-14-cd']) {
      for (const devSwitch of ['true', 'TRUE', 'false', '']) {
        for (const prod of ['empty', 'no-change', 'changes']) {
          for (const devOutcome of ['success', 'failure', 'cancelled-run', 'cancelled-job']) {
            for (const planOutcome of ['success', 'failure', 'cancelled-run', 'cancelled-job']) {
              for (const varSet of varSets) {
                for (const cancelledMeansRun of [false, true]) {
                  list.push({
                    event,
                    ref,
                    prod,
                    vars: { ...FULL_VARS, DEV_AUTO_APPLY: devSwitch, ...varSet },
                    outcomes: { 'deploy-dev': devOutcome, 'plan-prod': planOutcome },
                    cancelledMeansRun,
                  });
                }
              }
            }
          }
        }
      }
    }
  }
  return list;
}

function describe(s) {
  const unset = Object.keys(s.vars).filter((k) => k !== 'DEV_AUTO_APPLY' && s.vars[k] === '');
  return `${s.event} on ${s.ref}, DEV_AUTO_APPLY='${s.vars.DEV_AUTO_APPLY}', prod ${s.prod}, ` +
    `deploy-dev ${s.outcomes['deploy-dev']}, plan-prod ${s.outcomes['plan-prod']}, unset [${unset.join(', ')}], ` +
    `cancelled() also after a job-only cancel: ${s.cancelledMeansRun}`;
}

// --- Tests -------------------------------------------------------------------

test('QA evaluator: the documented operators, coercions and the default success()', () => {
  const none = { success: () => true, always: () => true, cancelled: () => false, failure: () => false };
  const ctx = { vars: { A: 'True', EMPTY: '' }, needs: { x: { result: 'skipped', outputs: {} } } };
  assert.equal(evaluate("vars.A == 'true'", ctx, none), true, 'strings compare without case');
  assert.equal(evaluate("true == 'true'", ctx, none), false, 'a Boolean and a string become 1 and NaN');
  assert.equal(evaluate("'' == 0", ctx, none), true, "'' becomes 0");
  assert.equal(evaluate("needs.x.outputs.missing == 'true'", ctx, none), false, 'a missing output is null, not true');
  assert.equal(isTruthy(evaluate("!'false'", ctx, none)), false, "a non-empty string such as 'false' is truthy");
  assert.equal(evaluate("vars.EMPTY != ''", ctx, none), false);
  assert.equal(evaluate("'a' == 'a' || 'b' == 'c' && 'x' == 'y'", ctx, none), true, '&& binds tighter than ||');
  assert.equal(evaluate("false || 'x'", ctx, none), 'x', '|| returns the operand');
  assert.equal(evaluate("'It''s' == 'IT''S'", ctx, none), true, "'' inside a literal is one quote");
  assert.equal(castToString(evaluate("'a' == 'a'", ctx, none)), 'true', 'a Boolean output becomes the string true');
  assert.equal(hasStatusCheck("!cancelled() && vars.A == 'x'"), true);
  assert.equal(hasStatusCheck("needs.x.result == 'success'"), false, 'a result check is not a status check function');
  assert.throws(() => evaluate("vars.A == 'x' &&", ctx, none));
  assert.throws(() => evaluate('hashFiles()', ctx, none), /unknown function/);
});

test('QA: cd.yml is read as the job chain deploy-dev, plan-prod, deploy-prod', () => {
  assert.deepEqual(jobOrder, ['deploy-dev', 'plan-prod', 'deploy-prod']);
  assert.deepEqual(needsOf('plan-prod'), ['deploy-dev']);
  assert.deepEqual(needsOf('deploy-prod'), ['plan-prod']);
  assert.deepEqual(ancestorsOf('deploy-prod').sort(), ['deploy-dev', 'plan-prod']);
  assert.equal(planStepCondition, "steps.state.outputs.plan == 'true'");
  assert.equal(hasChangesOutput, "steps.plan.outputs.has_changes == 'true'");
  for (const name of jobOrder) {
    assert.notEqual(currentConditions[name], '', `${name} has an if`);
  }
});

test('QA: every combination of trigger, branch, switch, prod state, job outcome and variables matches the backlog', () => {
  let count = 0;
  for (const s of scenarios()) {
    assert.deepEqual(simulate(s), expected(s), describe(s));
    count += 1;
  }
  assert.equal(count, 2 * 2 * 4 * 3 * 4 * 4 * 2 * 2);
});

test('QA: no job condition reads a role ARN or a secret', () => {
  for (const name of jobOrder) {
    assert.equal(/_ARN\b|secrets\./.test(currentConditions[name]), false, `${name}: ${currentConditions[name]}`);
  }
});

test('QA: the cases of R14-01, one by one', () => {
  const base = { ref: 'refs/heads/main', vars: { ...FULL_VARS, DEV_AUTO_APPLY: 'false' }, outcomes: {} };
  const cases = [
    ['push, prod changes, switch off', { event: 'push', prod: 'changes' }, ['skipped', 'success', 'success']],
    ['manual build of an empty prod, switch off', { event: 'workflow_dispatch', prod: 'empty' }, ['skipped', 'success', 'success']],
    ['push, empty prod, switch off', { event: 'push', prod: 'empty' }, ['skipped', 'success', 'skipped']],
    ['push, no prod change, switch off', { event: 'push', prod: 'no-change' }, ['skipped', 'success', 'skipped']],
    ['manual run, no prod change, switch off', { event: 'workflow_dispatch', prod: 'no-change' }, ['skipped', 'success', 'skipped']],
    ['push, prod changes, switch on', { event: 'push', prod: 'changes', vars: FULL_VARS }, ['success', 'success', 'success']],
    ['push, deploy-dev fails', { event: 'push', prod: 'changes', vars: FULL_VARS, outcomes: { 'deploy-dev': 'failure' } },
      ['failure', 'skipped', 'skipped']],
    ['run cancelled during deploy-dev', { event: 'push', prod: 'changes', vars: FULL_VARS, outcomes: { 'deploy-dev': 'cancelled-run' } },
      ['cancelled', 'skipped', 'skipped']],
    ['run cancelled during plan-prod', { event: 'push', prod: 'changes', outcomes: { 'plan-prod': 'cancelled-run' } },
      ['skipped', 'cancelled', 'skipped']],
    ['plan-prod fails after it wrote has_changes', { event: 'push', prod: 'changes', outcomes: { 'plan-prod': 'failure' } },
      ['skipped', 'failure', 'skipped']],
  ];
  for (const [name, overrides, [dev, plan, prod]] of cases) {
    const s = { ...base, ...overrides };
    assert.deepEqual(simulate(s), { 'deploy-dev': dev, 'plan-prod': plan, 'deploy-prod': prod }, name);
    assert.deepEqual(expected(s), { 'deploy-dev': dev, 'plan-prod': plan, 'deploy-prod': prod }, `backlog: ${name}`);
  }
});

test('QA: a job cancelled alone (for example by the concurrency group) starts no later job, whatever cancelled() returns', () => {
  for (const cancelledMeansRun of [false, true]) {
    const s = { event: 'push', ref: 'refs/heads/main', prod: 'changes', vars: FULL_VARS, cancelledMeansRun };
    assert.deepEqual(simulate({ ...s, outcomes: { 'deploy-dev': 'cancelled-job' } }),
      { 'deploy-dev': 'cancelled', 'plan-prod': 'skipped', 'deploy-prod': 'skipped' }, `deploy-dev, ${cancelledMeansRun}`);
    assert.deepEqual(simulate({ ...s, outcomes: { 'plan-prod': 'cancelled-job' } }),
      { 'deploy-dev': 'success', 'plan-prod': 'cancelled', 'deploy-prod': 'skipped' }, `plan-prod, ${cancelledMeansRun}`);
  }
});

test('QA: has_changes is the string true only when the plan step ran and found changes', () => {
  const table = [
    ['push', 'empty', 'false'],
    ['push', 'no-change', 'false'],
    ['push', 'changes', 'true'],
    ['workflow_dispatch', 'empty', 'true'],
    ['workflow_dispatch', 'no-change', 'false'],
    ['workflow_dispatch', 'changes', 'true'],
  ];
  for (const [event, prod, value] of table) {
    assert.deepEqual(planProdOutputs({ event, prod }), { has_changes: value }, `${event}, prod ${prod}`);
  }
});

test('QA positive control: the conditions before the fix break the backlog in the R14-01 cases', () => {
  const groups = { skippedThroughTheChain: 0, planAfterCancelledDev: 0 };
  for (const s of scenarios()) {
    const got = simulate({ ...s, vars: { ...s.vars, ...ROUND1_ROLE_VARS } }, round1Conditions);
    const want = expected(s);
    if (JSON.stringify(got) === JSON.stringify(want)) {
      continue;
    }
    if (got['deploy-dev'] === 'skipped' && want['deploy-prod'] === 'success' && got['deploy-prod'] === 'skipped') {
      // R14-01: deploy-dev skipped, plan-prod found changes, deploy-prod
      // skipped through the chain.
      groups.skippedThroughTheChain += 1;
    } else if (s.outcomes['deploy-dev'] === 'cancelled-job' && !s.cancelledMeansRun &&
      got['plan-prod'] !== 'skipped' && want['plan-prod'] === 'skipped') {
      // !failure() && !cancelled() also planned prod after a deploy-dev that
      // was cancelled alone, if cancelled() stays false then.
      groups.planAfterCancelledDev += 1;
    } else {
      assert.fail(`unexpected difference: ${describe(s)}: ${JSON.stringify(got)} instead of ${JSON.stringify(want)}`);
    }
  }
  assert.ok(groups.skippedThroughTheChain > 0, 'the old deploy-prod condition shows R14-01');
  assert.ok(groups.planAfterCancelledDev > 0, 'the old plan-prod condition ignores a job-only cancel of deploy-dev');
});
