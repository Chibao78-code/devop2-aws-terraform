'use strict';

// Ordering between resources is not visible to terraform test with mock
// providers: a mocked create never fails because another resource does not
// exist yet. These tests read the outputs of the modules as text and check
// the depends_on lists that keep the order of a first deployment:
//
// - The internet-facing load balancer needs the internet gateway attached
//   to the VPC of its subnets, or CreateLoadBalancer fails. It gets its
//   subnets from public_subnet_ids, so that output waits for the public
//   route (which references the gateway) and the route table associations.
// - The target tracking policy names the target group in its resource
//   label, and the group registers instances in it. Both use the target
//   group outputs of modules/alb, so those wait for the listener that
//   attaches the target group to the load balancer.
//
// They start no program and need no network.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const repoRoot = path.join(__dirname, '..', '..');

function read(file) {
  return fs.readFileSync(path.join(repoRoot, file)).toString('utf8');
}

// The text of the block that starts with header, up to its matching closing
// brace. Braces inside double-quoted strings and # comments are skipped, so a
// template such as "${var.name_prefix}-alb" does not count.
function block(file, header) {
  const text = read(file);
  const start = text.indexOf(header);
  assert.notEqual(start, -1, `${header} not found in ${file}`);
  let depth = 0;
  let inString = false;
  for (let i = text.indexOf('{', start); i < text.length; i += 1) {
    const c = text[i];
    if (inString) {
      if (c === '\\') {
        i += 1;
      } else if (c === '"') {
        inString = false;
      }
      continue;
    }
    if (c === '#') {
      const end = text.indexOf('\n', i);
      i = end === -1 ? text.length : end;
    } else if (c === '"') {
      inString = true;
    } else if (c === '{') {
      depth += 1;
    } else if (c === '}') {
      depth -= 1;
      if (depth === 0) {
        return text.slice(start, i + 1);
      }
    }
  }
  assert.fail(`${header} in ${file} has no closing brace`);
  return '';
}

// The addresses in the depends_on list of a block, without comments.
function dependsOn(text) {
  const match = /^\s*depends_on\s*=\s*\[([^\]]*)\]/m.exec(text);
  if (!match) {
    return [];
  }
  return match[1]
    .split('\n')
    .map((line) => line.replace(/#.*$/, ''))
    .join(' ')
    .split(',')
    .map((s) => s.trim())
    .filter((s) => s !== '');
}

test('the public route references the internet gateway', () => {
  const route = block('modules/network/main.tf', 'resource "aws_route" "public" {');
  assert.match(route, /^\s*gateway_id\s*=\s*aws_internet_gateway\.this\.id\s*$/m);
});

test('public_subnet_ids waits for the public route and the route table associations', () => {
  const output = block('modules/network/outputs.tf', 'output "public_subnet_ids" {');
  const deps = dependsOn(output);
  assert.ok(deps.includes('aws_route.public'), `depends_on must list aws_route.public, found: ${deps.join(', ')}`);
  assert.ok(
    deps.includes('aws_route_table_association.public'),
    `depends_on must list aws_route_table_association.public, found: ${deps.join(', ')}`,
  );
});

test('private_subnet_ids still waits for the private routes, associations and the S3 endpoint', () => {
  const deps = dependsOn(block('modules/network/outputs.tf', 'output "private_subnet_ids" {'));
  for (const address of ['aws_route_table_association.private', 'aws_route.private', 'aws_vpc_endpoint.s3']) {
    assert.ok(deps.includes(address), `depends_on must list ${address}, found: ${deps.join(', ')}`);
  }
});

test('the load balancer gets its subnets from public_subnet_ids in both roots', () => {
  for (const root of ['envs/dev/main.tf', 'envs/prod/main.tf']) {
    const alb = block(root, 'module "alb" {');
    assert.match(alb, /^\s*subnet_ids\s*=\s*module\.network\.public_subnet_ids\s*$/m, root);
  }
});

test('the target group outputs wait for the listener', () => {
  for (const name of ['target_group_arn', 'target_group_arn_suffix']) {
    const deps = dependsOn(block('modules/alb/outputs.tf', `output "${name}" {`));
    assert.ok(deps.includes('aws_lb_listener.http'), `${name} must depend on aws_lb_listener.http, found: ${deps.join(', ')}`);
  }
});

test('the compute module gets the target group from those outputs in both roots', () => {
  for (const root of ['envs/dev/main.tf', 'envs/prod/main.tf']) {
    const compute = block(root, 'module "compute" {');
    assert.match(compute, /^\s*target_group_arn\s*=\s*module\.alb\.target_group_arn\s*$/m, root);
    assert.match(compute, /^\s*target_group_arn_suffix\s*=\s*module\.alb\.target_group_arn_suffix\s*$/m, root);
  }
});
