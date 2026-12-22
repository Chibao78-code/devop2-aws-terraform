'use strict';

// QA tests for the documents of Task 16 (tester). They check what the
// markdown links step of scripts/check.ps1 does not: that every anchor of a
// relative link names a heading of its target; that the README links the
// evidence of every problem as the backlog maps it; that docs/architecture.md
// matches the tfvars of envs/dev and envs/prod and avoids Mermaid syntax
// pitfalls; that every ADR has its parts and that the ADR 0007 register and
// the inline checkov:skip comments match in both directions; that every
// runbook section of a task has content, that every AWS CLI command names the
// Region and that every write command is marked; that the arithmetic of
// docs/cost-estimate.md adds up; and that the published documents hold no
// internal reference, account ID, email or non-ASCII text.
//
// The step itself is covered by checks on its source and by a JavaScript copy
// of its parser that must agree with the source and reports the link forms
// that the step cannot check (see docs/qa/review-task-16.md, section 5).
// Every checker also runs on a broken input (positive control).
// The files are read as text; no program is started and no network is used.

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

// Folders and files that .gitignore keeps out of the repository, so they do
// not exist in CI or on GitHub.
const ignoredNames = new Set(['.git', '.terraform', 'build', 'node_modules', '.idea']);
const ignoredFiles = new Set(['docs/plan.md', 'docs/handoff.md']);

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

// The Markdown files that a reader of the repository sees.
function markdownFiles() {
  return [
    'README.md',
    ...walk('docs', (f) => f.endsWith('.md')),
    ...walk('modules', (f) => f.endsWith('/README.md')),
    '.github/pull_request_template.md',
  ];
}

// --- A copy of the parser of Get-BrokenMarkdownLink ---------------------------
// The patterns are the ones in scripts/check.ps1; the first test checks that
// the source still holds them, so this copy cannot drift from the step.
const fencePattern = /^\s*(```|~~~)/;
const inlineCodePattern = /`[^`]*`/g;
const linkPattern = /\]\(([^)\s]+)(\s+"[^"]*")?\)/g;
const schemePattern = /^[a-zA-Z][a-zA-Z0-9+.-]*:/;

// Yields { line, number, target } for every link that the step reads.
function* linksOf(text) {
  let inFence = false;
  let number = 0;
  for (const line of lines(text)) {
    number += 1;
    if (fencePattern.test(line)) {
      inFence = !inFence;
      continue;
    }
    if (inFence) {
      continue;
    }
    const plain = line.replace(inlineCodePattern, '');
    for (const match of plain.matchAll(linkPattern)) {
      yield { line, number, target: match[1] };
    }
  }
}

function isSkippedTarget(target) {
  return schemePattern.test(target) || target.startsWith('#') || target.includes('<');
}

// The lines inside fenced code blocks, by the CommonMark rule: a fence closes
// only with the same character, repeated at least as often as at the opening.
function commonMarkFenceLines(text) {
  const inside = new Set();
  let open = null;
  let number = 0;
  for (const line of lines(text)) {
    number += 1;
    const match = /^\s*(`{3,}|~{3,})(.*)$/.exec(line);
    if (open === null) {
      if (match && !(match[1][0] === '`' && match[2].includes('`'))) {
        open = match[1];
        inside.add(number);
      }
      continue;
    }
    inside.add(number);
    if (match && match[1][0] === open[0] && match[1].length >= open.length && match[2].trim() === '') {
      open = null;
    }
  }
  return inside;
}

// The lines that the step treats as fenced (fence lines included).
function toggleFenceLines(text) {
  const inside = new Set();
  let inFence = false;
  let number = 0;
  for (const line of lines(text)) {
    number += 1;
    if (fencePattern.test(line)) {
      inside.add(number);
      inFence = !inFence;
      continue;
    }
    if (inFence) {
      inside.add(number);
    }
  }
  return inside;
}

function fenceDisagreements(text) {
  const a = commonMarkFenceLines(text);
  const b = toggleFenceLines(text);
  const result = [];
  for (const n of new Set([...a, ...b])) {
    if (a.has(n) !== b.has(n)) {
      result.push(n);
    }
  }
  return result.sort((x, y) => x - y);
}

// Link forms that the step never reads, outside code: reference definitions
// and HTML attributes that point to a local path, and targets with a drive
// letter, which the scheme rule skips.
function uncheckableLinks(text) {
  const found = [];
  const fenced = commonMarkFenceLines(text);
  let number = 0;
  for (const line of lines(text)) {
    number += 1;
    if (fenced.has(number)) {
      continue;
    }
    const plain = line.replace(inlineCodePattern, '');
    const definition = /^\s{0,3}\[[^\]]+\]:\s*(\S+)/.exec(plain);
    if (definition && !/^[a-z][a-z0-9+.-]*:\/\//i.test(definition[1]) && !definition[1].startsWith('#')) {
      found.push(`${number}: reference definition ${definition[1]}`);
    }
    for (const m of plain.matchAll(/\b(?:href|src)\s*=\s*"([^"]+)"/g)) {
      if (!/^[a-z][a-z0-9+.-]*:/i.test(m[1]) && !m[1].startsWith('#')) {
        found.push(`${number}: HTML attribute ${m[1]}`);
      }
    }
    for (const m of plain.matchAll(linkPattern)) {
      if (/^[a-zA-Z]:[\\/]/.test(m[1])) {
        found.push(`${number}: drive letter ${m[1]}`);
      }
    }
  }
  return found;
}

// --- GitHub heading anchors -----------------------------------------------------
// GitHub lowercases the text of a heading, removes punctuation except hyphens
// and underscores, turns spaces into hyphens, and adds -1, -2 to repeats.
function headingText(raw) {
  return raw
    .replace(/!?\[([^\]]*)\]\([^)]*\)/g, '$1')
    .replace(/`/g, '')
    .replace(/\*\*/g, '')
    .trim();
}

function slug(text) {
  return headingText(text).toLowerCase().replace(/[^\p{L}\p{M}\p{N}\p{Pc} -]/gu, '').replace(/ /g, '-');
}

function anchorsOf(text) {
  const anchors = new Set();
  const seen = new Map();
  const fenced = commonMarkFenceLines(text);
  let number = 0;
  for (const line of lines(text)) {
    number += 1;
    if (fenced.has(number)) {
      continue;
    }
    const match = /^#{1,6}\s+(.*?)\s*#*\s*$/.exec(line);
    if (!match) {
      continue;
    }
    const base = slug(match[1]);
    const count = seen.get(base) || 0;
    seen.set(base, count + 1);
    anchors.add(count === 0 ? base : `${base}-${count}`);
  }
  return anchors;
}

function resolveTarget(file, target) {
  const clean = decodeURIComponent(target.split('#')[0].split('?')[0]);
  if (clean === '') {
    return file;
  }
  if (clean.startsWith('/')) {
    return path.posix.normalize(clean.slice(1));
  }
  return path.posix.normalize(path.posix.join(path.posix.dirname(file), clean));
}

// Every link with an anchor, to a Markdown file or within the file, whose
// anchor is not a heading of the target.
function brokenAnchors(file, text, readTarget) {
  const broken = [];
  for (const { number, target } of linksOf(text)) {
    if (schemePattern.test(target) || target.includes('<') || !target.includes('#')) {
      continue;
    }
    const anchor = decodeURIComponent(target.split('#')[1]);
    const targetFile = resolveTarget(file, target);
    if (!targetFile.endsWith('.md')) {
      continue;
    }
    const content = targetFile === file ? text : readTarget(targetFile);
    if (content === null || !anchorsOf(content).has(anchor)) {
      broken.push(`${file}:${number}: ${target}`);
    }
  }
  return broken;
}

function readIfExists(relative) {
  const absolute = path.join(repoRoot, relative);
  return fs.existsSync(absolute) ? read(relative) : null;
}

// --- Markdown sections and tables ------------------------------------------------
function sectionLines(text, heading) {
  const all = lines(text);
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
  return all.slice(start + 1, end);
}

function tableRows(sectionText) {
  return sectionText
    .filter((l) => /^\|/.test(l) && !/^\|\s*-/.test(l))
    .map((l) => l.replace(/^\|/, '').replace(/\|\s*$/, '').split('|').map((c) => c.trim()));
}

function backticked(cell) {
  return [...cell.matchAll(/`([^`]+)`/g)].map((m) => m[1]);
}

// ---------------------------------------------------------------------------------

test('QA: the markdown links step of check.ps1 uses the patterns of this copy and fails with exit code 1', () => {
  const script = read('scripts/check.ps1');
  assert.match(script, /^function Get-BrokenMarkdownLink \{$/m);
  for (const pattern of [
    "$line -match '^\\s*(```|~~~)'",
    "[regex]::Replace($line, '`[^`]*`', '')",
    "[regex]::Matches($text, '\\]\\(([^)\\s]+)(\\s+\"[^\"]*\")?\\)')",
    "$target -match '^[a-zA-Z][a-zA-Z0-9+.-]*:' -or $target.StartsWith('#') -or $target.Contains('<')",
    "$target.Split('#')[0].Split('?')[0]",
    '[System.Uri]::UnescapeDataString($target)',
    "[System.StringComparer]::Ordinal",
    '$trackedFiles = @(git -C $RepoRoot ls-files)',
    "Stop-WithFailure -Name 'markdown links' -ExitCode 1",
    'Write-Host "  $line" -ForegroundColor Red',
  ]) {
    assert.ok(script.includes(pattern), `check.ps1 no longer contains: ${pattern}`);
  }
  // The step runs before the Terraform steps, so a broken link fails fast.
  assert.ok(script.indexOf("'==> markdown links'") < script.indexOf('# 1-2. Terraform formatting'),
    'the markdown links step must run before the Terraform steps');
  assert.equal(/[^\x00-\x7F]/.test(script), false, 'check.ps1 must stay ASCII only');
});

test('QA: the fence rule of the step agrees with CommonMark in every published Markdown file', () => {
  const problems = [];
  for (const file of markdownFiles()) {
    const lineNumbers = fenceDisagreements(read(file));
    if (lineNumbers.length > 0) {
      problems.push(`${file}: lines ${lineNumbers.slice(0, 5).join(', ')}`);
    }
  }
  assert.deepEqual(problems, [], 'a nested fence makes the step skip or read the wrong lines');
});

test('QA: no published Markdown file uses a link form that the step cannot check', () => {
  const problems = [];
  for (const file of markdownFiles()) {
    for (const item of uncheckableLinks(read(file))) {
      problems.push(`${file}:${item}`);
    }
  }
  assert.deepEqual(problems, []);
});

test('QA: every anchor of a relative link names a heading of its target', () => {
  const broken = [];
  for (const file of markdownFiles()) {
    broken.push(...brokenAnchors(file, read(file), readIfExists));
  }
  assert.deepEqual(broken, [], 'the markdown links step does not check anchors');
});

test('QA: every row of the README problem table links the evidence that the backlog maps to it', () => {
  // docs/backlog/task-16.md, Scope, the mapping table.
  const mapping = {
    1: [10], 2: [10], 3: [10], 4: [5, 8, 9], 5: [15], 6: [11], 7: [2], 8: [13, 14], 9: [12], 10: [2, 12],
  };
  const rows = tableRows(sectionLines(read('README.md'), '## Problems this project solves'))
    .filter((cells) => /^\d+$/.test(cells[0]));
  assert.deepEqual(rows.map((cells) => Number(cells[0])), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
  for (const cells of rows) {
    const linked = [...cells[4].matchAll(/\]\(docs\/evidence\/task-(\d{2})\.md(#[^)]*)?\)/g)].map((m) => Number(m[1]));
    for (const task of mapping[cells[0]]) {
      assert.ok(linked.includes(task), `problem ${cells[0]} must link docs/evidence/task-${String(task).padStart(2, '0')}.md`);
    }
  }
});

test('QA: the README status line, roadmap and Documentation section describe the finished state', () => {
  const readme = read('README.md');
  const status = lines(readme).find((l) => l.startsWith('> **Status:**'));
  assert.ok(status, 'status line');
  assert.match(status, /Tasks 1 to 16 are done/);
  assert.match(status, /Task 17 \(HTTPS with ACM and a custom domain\) is optional and not planned/);

  const roadmap = sectionLines(readme, '## Roadmap').filter((l) => /^- \[[ x]\] \d+\./.test(l));
  assert.equal(roadmap.length, 17);
  for (const [index, item] of roadmap.entries()) {
    const done = index < 16;
    assert.equal(item.startsWith(done ? '- [x] ' : '- [ ] '), true, `roadmap item ${index + 1}`);
  }
  assert.match(roadmap[16], /^- \[ \] 17\. Optional, not planned for now/);

  const documentation = sectionLines(readme, '## Documentation').join('\n');
  for (const target of ['docs/architecture.md', 'docs/cost-estimate.md', 'docs/runbook.md', 'docs/adr/', 'docs/evidence/', 'docs/learning/']) {
    assert.ok(documentation.includes(`](${target})`), `Documentation links ${target}`);
  }
});

test('QA: the README claims about versions, pipelines and the schedule match the code', () => {
  const readme = read('README.md');
  const ci = read('.github/workflows/ci.yml');
  const cd = read('.github/workflows/cd.yml');
  const drift = read('.github/workflows/drift.yml');
  assert.match(ci, /terraform_version: 1\.17\.3/);
  assert.match(ci, /tflint_version: v0\.66\.0/);
  assert.match(ci, /checkov==3\.4\.15/);
  assert.match(ci, /node-version: "24"/);
  assert.match(read('.tflint.hcl'), /version = "0\.50\.0"/);
  assert.match(read('envs/dev/.terraform.lock.hcl'), /hashicorp\/aws" \{\n {2}version {5}= "6\.75\.0"/);
  assert.match(read('envs/dev/.terraform.lock.hcl'), /hashicorp\/archive" \{\n {2}version {5}= "2\.8\.1"/);
  assert.match(read('bootstrap/.terraform.lock.hcl'), /hashicorp\/random" \{\n {2}version {5}= "3\.9\.1"/);
  for (const job of ['checks:', 'plan:']) {
    assert.match(ci, new RegExp(`^ {2}${job}$`, 'm'));
  }
  for (const job of ['deploy-dev:', 'plan-prod:', 'deploy-prod:']) {
    assert.match(cd, new RegExp(`^ {2}${job}$`, 'm'));
  }
  assert.match(drift, /^ {2}drift:$/m);
  assert.match(drift, /- cron: "17 1 \* \* \*"/);
  assert.match(readme, /Daily at 01:17 UTC \(`17 1 \* \* \*`\)/);
  assert.match(readme, /Terraform 1\.17\.3; AWS provider `~> 6\.0` \(6\.75\.0 in the lock files\)/);
  assert.match(readme, /TFLint 0\.66\.0 with the AWS ruleset 0\.50\.0; Checkov 3\.4\.15; Node\.js 24/);
});

// Values of a tfvars file: strings, numbers, booleans and lists of strings.
function tfvars(relative) {
  const values = {};
  for (const line of lines(read(relative))) {
    const m = /^([a-z_]+)\s*=\s*(.+)$/.exec(line);
    if (m) {
      values[m[1]] = [...m[2].matchAll(/"([^"]*)"|\b(true|false|\d+)\b/g)].map((x) => x[1] ?? x[2]);
    }
  }
  return values;
}

function architectureCellValues(cell) {
  const ticks = backticked(cell);
  if (ticks.length > 0) {
    return ticks.filter((t) => !/^envs\//.test(t));
  }
  return [...cell.matchAll(/\b\d+\b/g)].map((m) => m[0]);
}

test('QA: the dev and prod table of docs/architecture.md matches envs/*/terraform.tfvars and the backend keys', () => {
  const doc = read('docs/architecture.md');
  const rows = tableRows(sectionLines(doc, '## 7. Differences between dev and prod')).slice(1);
  const env = { dev: tfvars('envs/dev/terraform.tfvars'), prod: tfvars('envs/prod/terraform.tfvars') };
  const checked = [];
  for (const [name, devCell, prodCell] of rows) {
    const keys = backticked(name);
    for (const [envName, cell] of [['dev', devCell], ['prod', prodCell]]) {
      if (name === 'Backend `key`') {
        const tf = read(`envs/${envName}/terraform.tf`);
        assert.ok(tf.includes(`key          = "${backticked(cell)[0]}"`), `backend key of ${envName}`);
        continue;
      }
      const expected = keys.flatMap((k) => {
        assert.ok(env[envName][k], `${k} is set in envs/${envName}/terraform.tfvars`);
        return env[envName][k];
      });
      assert.deepEqual(architectureCellValues(cell), expected, `${name} in ${envName}`);
    }
    checked.push(name);
  }
  assert.equal(checked.length, 10, 'all ten rows were compared');
});

test('QA: docs/architecture.md has the layers, the six flows, the security layers and every ADR link, in ASCII', () => {
  const doc = read('docs/architecture.md');
  assert.equal(/[^\x00-\x7F]/.test(doc), false, 'ASCII only');
  assert.equal(doc.includes('\r'), false, 'LF only');
  for (const heading of ['### 3.1 Account layer: `bootstrap/`', '### 3.2 Environment roots: `envs/dev` and `envs/prod`',
    '### 3.3 Modules: `modules/`', '### 3.4 App: `app/`', '### 3.5 CI/CD and checks: `.github/` and `scripts/`']) {
    assert.ok(lines(doc).includes(heading), heading);
  }
  const flows = ['### 5.1 A customer request', '### 5.2 An instance boot and the artifact download',
    '### 5.3 A deploy through the instance refresh', '### 5.4 A pull request, a merge and a prod approval',
    '### 5.5 An alarm email', '### 5.6 A drift run'];
  for (const heading of flows) {
    assert.ok(sectionLines(doc, heading).includes('```mermaid'), `${heading} has a diagram`);
  }
  const layers = tableRows(sectionLines(doc, '## 6. Security layers')).slice(1).map((cells) => cells[0]);
  assert.deepEqual(layers, ['Account', 'Network', 'Instance', 'Permissions', 'Data', 'Process']);
  for (const adr of walk('docs/adr', (f) => f.endsWith('.md'))) {
    assert.ok(doc.includes(`](${adr.replace('docs/', '')})`), `architecture links ${adr}`);
  }
});

// Mermaid pitfalls that break rendering without an error in this repository:
// an unknown diagram type, the word end as a node ID, an unquoted label with
// brackets or quotes, and ; or # in a sequence message.
function mermaidProblems(text) {
  const problems = [];
  const all = lines(text);
  for (let i = 0; i < all.length; i += 1) {
    if (all[i].trim() !== '```mermaid') {
      continue;
    }
    const block = [];
    let j = i + 1;
    while (j < all.length && all[j].trim() !== '```') {
      block.push({ line: all[j], number: j + 1 });
      j += 1;
    }
    const type = block[0] ? block[0].line.trim().split(/\s+/)[0] : '';
    if (!['flowchart', 'sequenceDiagram'].includes(type)) {
      problems.push(`${i + 1}: unknown diagram type ${type}`);
    }
    for (const { line, number } of block.slice(1)) {
      if (type === 'sequenceDiagram') {
        const message = /^\s*\w+\s*-[->x)]+\s*\w+\s*:(.*)$/.exec(line);
        if (message && /[;#]/.test(message[1])) {
          problems.push(`${number}: ; or # in a sequence message`);
        }
        continue;
      }
      const stripped = line.replace(/"[^"]*"/g, '""').replace(/\|[^|]*\|/g, '||');
      if (/(^|[\s>-])end(\s*[[({]|\s*$|\s*-)/.test(stripped.replace(/^\s*end\s*$/, ''))) {
        problems.push(`${number}: end as a node ID`);
      }
      for (const m of stripped.matchAll(/\w+(\[\(|\(\(|\[|\(|\{)([^"\])}][^\])}]*)(\)\]|\)\)|\]|\)|\})/g)) {
        if (/[()[\]{}"]/.test(m[2])) {
          problems.push(`${number}: unquoted label with brackets: ${m[2]}`);
        }
      }
      for (const m of line.matchAll(/\|([^|"]*)\|/g)) {
        if (/[()[\]{}]/.test(m[1])) {
          problems.push(`${number}: unquoted edge label with brackets: ${m[1]}`);
        }
      }
    }
    i = j;
  }
  return problems;
}

test('QA: the Mermaid diagrams of the README and docs/architecture.md avoid the known syntax pitfalls', () => {
  for (const file of ['README.md', 'docs/architecture.md']) {
    assert.deepEqual(mermaidProblems(read(file)), [], file);
  }
});

test('QA: every ADR has its parts; ADR 0001 and 0007 may leave out Alternatives considered', () => {
  for (const file of walk('docs/adr', (f) => f.endsWith('.md'))) {
    const all = lines(read(file));
    assert.match(all[0], /^# \d+\. /, `${file}: title`);
    assert.ok(all.some((l) => /^- Date: \d{4}-\d{2}-\d{2}$/.test(l)), `${file}: Date`);
    assert.ok(all.some((l) => /^- Status: (Accepted|Proposed|Superseded|Deprecated)/.test(l)), `${file}: Status`);
    const required = ['## Context', '## Decision', '## Consequences'];
    if (!/\/000[17]-/.test(file)) {
      required.push('## Alternatives considered');
    }
    for (const heading of required) {
      assert.ok(all.includes(heading), `${file}: ${heading}`);
      assert.ok(sectionLines(read(file), heading).some((l) => l.trim() !== ''), `${file}: ${heading} has content`);
    }
  }
});

// Every inline skip of the Terraform code as "<check>|<root or module>|<address>".
function inlineSkips() {
  const result = [];
  for (const file of walk('', (f) => f.endsWith('.tf') && /^(bootstrap|modules|envs)\//.test(f) && !/\/tests\//.test(f))) {
    const owner = /^modules\//.test(file) ? file.split('/').slice(0, 2).join('/') : file.split('/').slice(0, file.startsWith('envs/') ? 2 : 1).join('/');
    let address = null;
    for (const line of lines(read(file))) {
      const resource = /^resource "([^"]+)" "([^"]+)"/.exec(line);
      if (resource) {
        address = `${resource[1]}.${resource[2]}`;
      }
      const skip = /#\s*checkov:skip=([A-Z0-9_]+)\s*:\s*(.*)$/.exec(line);
      if (skip) {
        assert.ok(address, `${file}: a skip outside a resource`);
        assert.ok(skip[2].trim().length >= 20, `${file}: ${skip[1]} needs a reason`);
        result.push(`${skip[1]}|${owner}|${address}`);
      }
    }
  }
  return result.sort();
}

function registerEntries(adrText) {
  const result = [];
  for (const cells of tableRows(sectionLines(adrText, '## Register')).slice(1)) {
    const check = backticked(cells[0])[0];
    const [owner, ...addresses] = backticked(cells[1]);
    for (const address of addresses) {
      result.push(`${check}|${owner}|${address}`);
    }
  }
  return result.sort();
}

test('QA: the ADR 0007 register and the inline checkov:skip comments match in both directions', () => {
  const skips = inlineSkips();
  const register = registerEntries(read('docs/adr/0007-checkov-exceptions.md'));
  assert.equal(skips.length, 19, 'inline skips in the code');
  assert.deepEqual(register, skips);
  assert.equal(/skip-check|skip_check/.test(read('.checkov.yaml')), false, 'no global skip in .checkov.yaml');
});

test('QA: every runbook section of a task has content, and the new sections cover their cases', () => {
  const runbook = read('docs/runbook.md');
  const all = lines(runbook);
  const headings = all.filter((l) => /^#{2,4} .*\(Task \d+\)/.test(l));
  assert.ok(headings.length >= 12, 'task sections');
  for (const heading of headings) {
    const body = sectionLines(runbook, heading).filter((l) => l.trim() !== '' && !/^#/.test(l));
    assert.ok(body.length > 0, `${heading} has content`);
  }
  const rollback = sectionLines(runbook, '## Rollback (Task 16)');
  for (const sub of ['### An app release', '### An infrastructure change', '### A failed instance refresh', '### State: restore an earlier version (last resort)']) {
    assert.ok(rollback.includes(sub), sub);
  }
  assert.ok(rollback.some((l) => l.startsWith('**Risk:**')), 'the state case names the risk');
  const key = sectionLines(runbook, '## Delete the alerts key (Task 16)').join('\n');
  for (const part of ['### What stops working', '### Schedule the deletion', '### Cancel during the waiting period',
    '--pending-window-in-days 7', 'aws kms cancel-key-deletion --key-id $keyId', 'aws kms enable-key --key-id $keyId', '1 USD per month']) {
    assert.ok(key.includes(part), part);
  }
});

// The AWS CLI commands of a text, from code lines and inline code, with the
// line number and the text of the lines before them.
function awsCommands(text) {
  const all = lines(text);
  const result = [];
  let inFence = false;
  for (const [index, line] of all.entries()) {
    if (/^\s*```/.test(line)) {
      inFence = !inFence;
      continue;
    }
    const candidates = inFence ? [line] : [...line.matchAll(/`([^`]+)`/g)].map((m) => m[1]);
    for (const candidate of candidates) {
      const m = /(?:^|[=(]\s*|^\s*)aws ([a-z0-9-]+) ([a-z0-9-]+)(.*)$/.exec(candidate.trim());
      if (m && !['login', 'configure'].includes(m[1])) {
        result.push({ number: index + 1, service: m[1], verb: m[2], text: candidate, before: all.slice(Math.max(0, index - 14), index + 1).join('\n') });
      }
    }
  }
  return result;
}

const writeVerb = /^(schedule|cancel|enable|disable|terminate|suspend|resume|put|delete|create|update|set|attach|detach|modify|tag|untag|remove|add|start-instance-refresh|rollback)/;

function runbookCommandProblems(text) {
  const problems = [];
  for (const command of awsCommands(text)) {
    if (!/--region ap-southeast-1\b/.test(command.text) && command.service !== 'iam') {
      problems.push(`${command.number}: no --region: ${command.text}`);
    }
    if (writeVerb.test(command.verb) && !/changes AWS/i.test(command.before)) {
      problems.push(`${command.number}: write command not marked: ${command.text}`);
    }
  }
  return problems;
}

test('QA: every AWS CLI command of the runbook names the Region, and every write command is marked', () => {
  const commands = awsCommands(read('docs/runbook.md'));
  assert.ok(commands.length >= 35, `commands found: ${commands.length}`);
  assert.deepEqual(runbookCommandProblems(read('docs/runbook.md')), []);
});

function round(value, digits) {
  const factor = 10 ** digits;
  return Math.round(value * factor) / factor;
}

function costProblems(text) {
  const problems = [];
  const hourly = {};
  for (const env of ['dev', 'prod']) {
    const rows = tableRows(sectionLines(text, `### ${env}`)).slice(1);
    let sum = 0;
    for (const [item, quantity, value] of rows) {
      if (item.startsWith('**Total')) {
        const total = Number(/\*\*([0-9.]+),/.exec(value)[1]);
        if (round(sum, 4) !== total) {
          problems.push(`${env}: total ${total}, sum ${round(sum, 4)}`);
        }
        hourly[env] = sum;
        continue;
      }
      // eslint-disable-next-line no-new-func
      const computed = Function(`return ${quantity.replace(/ x /g, ' * ')};`)();
      if (round(computed, 4) !== Number(value)) {
        problems.push(`${env}: ${item}: ${quantity} is ${round(computed, 4)}, not ${value}`);
      }
      sum += computed;
    }
  }
  const monthly = tableRows(sectionLines(text, '## 3. Monthly cost if left running 24/7 (730 hours)'));
  const hours = monthly.find((cells) => cells[0].startsWith('Hourly items'));
  if (Number(hours[1]) !== round(hourly.dev * 730, 2) || Number(hours[2]) !== round(hourly.prod * 730, 2)) {
    problems.push(`730 hours: ${hours[1]} and ${hours[2]}, computed ${round(hourly.dev * 730, 2)} and ${round(hourly.prod * 730, 2)}`);
  }
  const session = tableRows(sectionLines(text, '## 7. Comparison with the plan')).slice(1);
  for (const cells of session) {
    const length = /^(\d+) hours$/.exec(cells[3]);
    if (length && Number(cells[4]) !== round(Number(cells[2]) * Number(length[1]), 2)) {
      problems.push(`session ${cells[0]}: ${cells[2]} x ${length[1]} is not ${cells[4]}`);
    }
  }
  const full = session.find((cells) => cells[0].startsWith('Full dev'));
  const prod = session.find((cells) => cells[0].startsWith('Full prod'));
  if (Number(full[2]) !== round(hourly.dev, 4) || Number(prod[2]) !== round(hourly.prod, 4)) {
    problems.push('section 7 hourly values differ from section 2');
  }
  for (const cells of tableRows(sectionLines(text, '## 1. Unit prices')).slice(1)) {
    if (cells[3] === '' || !/^\d{4}-\d{2}-\d{2}$|to verify/.test(cells[4])) {
      problems.push(`unit price without source or date: ${cells[0]}`);
    }
  }
  return problems;
}

test('QA: the sums, the 730-hour totals and the session estimates of docs/cost-estimate.md add up', () => {
  assert.deepEqual(costProblems(read('docs/cost-estimate.md')), []);
});

// The published documents and code. Learning notes are Vietnamese, so they
// are left out of the ASCII check only.
function publishedFiles() {
  return [
    'README.md',
    ...walk('docs', (f) => f.endsWith('.md') && !/^docs\/(team|tasks)\.md$/.test(f) && !f.startsWith('docs/qa/')),
    ...walk('modules', (f) => f.endsWith('.md') || f.endsWith('.tf') || f.endsWith('.tftpl')),
    ...walk('bootstrap', (f) => f.endsWith('.tf')),
    ...walk('envs', (f) => f.endsWith('.tf') || f.endsWith('.tfvars')),
    ...walk('.github', () => true),
    ...walk('scripts', () => true),
    ...walk('app/src', () => true),
  ];
}

function lineOf(text, index) {
  return text.slice(0, index).split('\n').length;
}

function publishedProblems(file, text) {
  const problems = [];
  for (const m of text.matchAll(/docs\/plan\.md|docs\/handoff\.md|\bD-\d{2}\b|quy\u1ebft \u0111\u1ecbnh \d+|\b[Dd]ecision \d+\b/g)) {
    problems.push(`${file}:${lineOf(text, m.index)}: internal reference "${m[0]}"`);
  }
  for (const m of text.matchAll(/(?<![0-9])[0-9]{12}(?![0-9])/g)) {
    if (!['123456789012', '111122223333'].includes(m[0])) {
      problems.push(`${file}:${lineOf(text, m.index)}: 12-digit number ${m[0].slice(0, 4)}********`);
    }
  }
  for (const m of text.matchAll(/[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}/g)) {
    // The documented placeholders: example.com, and the form of a GitHub
    // noreply address with a made-up ID and user name.
    if (!/@example\.com$/.test(m[0]) && m[0] !== '12345678+username@users.noreply.github.com') {
      problems.push(`${file}:${lineOf(text, m.index)}: email address ***@${m[0].split('@')[1]}`);
    }
  }
  if (/AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY|gh[pousr]_[A-Za-z0-9]{30,}/.test(text)) {
    problems.push(`${file}: secret`);
  }
  if (text.includes('\r')) {
    problems.push(`${file}: CRLF`);
  }
  // .editorconfig: insert_final_newline = true.
  if (text.length > 0 && !text.endsWith('\n')) {
    problems.push(`${file}: no final newline`);
  }
  // R15-02: lookup-events documents --max-items, not --max-results. Only a
  // command is checked, not a sentence that names the old option.
  for (const [index, line] of lines(text).entries()) {
    const commands = [...line.matchAll(/`([^`]+)`/g)].map((m) => m[1]);
    if (/^\s*(>\s*)?aws /.test(line)) {
      commands.push(line);
    }
    if (commands.some((c) => /aws cloudtrail lookup-events/.test(c) && /--max-results/.test(c))) {
      problems.push(`${file}:${index + 1}: lookup-events with --max-results`);
    }
  }
  if (!file.startsWith('docs/learning/')) {
    for (const m of text.matchAll(/[^\x00-\x7F]/g)) {
      problems.push(`${file}:${lineOf(text, m.index)}: non-ASCII U+${m[0].codePointAt(0).toString(16).toUpperCase().padStart(4, '0')}`);
    }
  }
  return problems;
}

// Findings of docs/qa/review-task-16.md that wait for a fix: the internal
// references of three learning notes (R16-06), the Vietnamese heading quoted
// in an English evidence file (R16-07) and the missing final newline of the
// runbook (R16-09). Every other problem fails the test, and so does an entry
// here that is fixed: remove the entry together with the fix.
const knownProblems = [
  'docs/evidence/task-04.md: non-ASCII U+00E0',
  'docs/evidence/task-04.md: non-ASCII U+01B0',
  'docs/evidence/task-04.md: non-ASCII U+1EDB',
  'docs/learning/task-01.md: internal reference "docs/plan.md"',
  'docs/learning/task-02.md: internal reference "D-11"',
  'docs/learning/task-02.md: internal reference "D-11"',
  'docs/learning/task-06.md: internal reference "D-06"',
  'docs/learning/task-06.md: internal reference "quy\u1ebft \u0111\u1ecbnh 16"',
  'docs/runbook.md: no final newline',
];

test('QA: the published files hold no internal reference, account ID, email or secret, use LF, and are ASCII outside the learning notes', () => {
  const problems = [];
  for (const file of publishedFiles()) {
    problems.push(...publishedProblems(file, read(file)));
  }
  // Compared without line numbers, so an edit above a known problem does not
  // fail the test.
  const withoutLines = problems.map((p) => p.replace(/^([^:]+):\d+:/, '$1:')).sort();
  assert.deepEqual(withoutLines, [...knownProblems].sort(), problems.join('\n'));
});

test('QA positive control: every checker reports the fault of a broken input', () => {
  // Fences: a four-backtick fence around a three-backtick line.
  // Line 3 is read by the step but fenced; line 5 is skipped but not fenced;
  // the last fence opens a block that CommonMark never closes (line 7).
  assert.deepEqual(fenceDisagreements('````md\n```\n[a](b.md)\n````\n[c](d.md)\n```\n'), [3, 5, 7]);
  assert.deepEqual(fenceDisagreements('```text\n[a](b.md)\n```\n'), []);
  // Link forms the step cannot read.
  assert.equal(uncheckableLinks('[r]: missing.md').length, 1);
  assert.equal(uncheckableLinks('<a href="missing.md">x</a>').length, 1);
  assert.equal(uncheckableLinks('[x](C:/Users/a/x.md)').length, 1);
  assert.deepEqual(uncheckableLinks('[r]: https://example.com\n`[x](C:/a.md)`'), []);
  // The copy of the parser reads the same links as the step.
  assert.deepEqual([...linksOf('[a](b.md "t") `[c](d.md)`\n```\n[e](f.md)\n```\n![g](h.png)')].map((l) => l.target), ['b.md', 'h.png']);
  assert.equal(isSkippedTarget('https://x'), true);
  assert.equal(isSkippedTarget('<link>'), true);
  assert.equal(isSkippedTarget('#top'), true);
  assert.equal(isSkippedTarget('a.md'), false);
  // Anchors.
  const target = '## Owner\'s checklist: main steps in order\n## Approval of `deploy-prod`\n## Same\n## Same\n';
  const reader = () => target;
  assert.deepEqual(brokenAnchors('a.md', '[x](b.md#owners-checklist-main-steps-in-order) [y](b.md#approval-of-deploy-prod) [z](b.md#same-1)', reader), []);
  assert.equal(brokenAnchors('a.md', '[x](b.md#owners-checklist) [y](#nothing)', reader).length, 2);
  assert.equal(brokenAnchors('a.md', '[x](missing.md#a)', () => null).length, 1);
  // Mermaid.
  assert.equal(mermaidProblems('```mermaid\nflowchart TB\n    a[Label (x)] --> end\n```').length, 2);
  assert.equal(mermaidProblems('```mermaid\nsequenceDiagram\n    A->>B: one; two\n```').length, 1);
  assert.equal(mermaidProblems('```mermaid\ngraph LR\n    a --> b\n```').length, 1);
  assert.deepEqual(mermaidProblems('```mermaid\nflowchart TB\n    a["Label (x)"] -->|"edge (y)"| b\n    subgraph s["S"]\n    end\n```'), []);
  // Register: a skip without a row is reported.
  const adr = '## Register\n\n| Check | Resource |\n|---|---|\n| `CKV_AWS_1` (x) | `modules/a`: `aws_x.this`, `aws_x.that` |\n';
  assert.deepEqual(registerEntries(adr), ['CKV_AWS_1|modules/a|aws_x.that', 'CKV_AWS_1|modules/a|aws_x.this']);
  // Runbook commands.
  assert.equal(runbookCommandProblems('```powershell\naws kms describe-key --key-id x\n```').length, 1);
  assert.equal(runbookCommandProblems('Then:\n\n```powershell\naws kms schedule-key-deletion --key-id x --region ap-southeast-1\n```').length, 1);
  assert.deepEqual(runbookCommandProblems('Then (**changes AWS**):\n\n```powershell\naws kms schedule-key-deletion --key-id x --region ap-southeast-1\n```'), []);
  // Cost arithmetic: one wrong total.
  const cost = read('docs/cost-estimate.md');
  assert.equal(costProblems(cost.replace('**0.1277, about 0.128**', '**0.1278, about 0.128**')).length, 1);
  assert.equal(costProblems(cost.replace('| 93.22 |', '| 93.25 |')).length, 1);
  assert.equal(costProblems(cost.replace('| 1.02 |', '| 1.20 |')).length, 1);
  // Published files.
  assert.equal(publishedProblems('docs/x.md', 'see docs/plan.md\n').length, 1);
  assert.equal(publishedProblems('docs/x.md', 'D-21 says\n').length, 1);
  assert.equal(publishedProblems('docs/x.md', 'account 210987654321\n').length, 1);
  assert.equal(publishedProblems('docs/x.md', 'mail me@corp.io\n').length, 1);
  assert.equal(publishedProblems('docs/x.md', 'caf\u00e9\r\n').length, 2);
  assert.equal(publishedProblems('docs/x.md', 'no newline').length, 1);
  assert.equal(publishedProblems('docs/x.md', '`aws cloudtrail lookup-events --max-results 5 --region ap-southeast-1`\n').length, 1);
  assert.deepEqual(publishedProblems('docs/x.md', 'The old option `--max-results` of `lookup-events` is not listed.\n'), []);
  assert.deepEqual(publishedProblems('docs/learning/x.md', 'quy tr\u00ecnh, you@example.com, 123456789012\n'), []);
});
