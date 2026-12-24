'use strict';

// The backend "s3" blocks are not visible to terraform test, so these tests
// read them as text. The state bucket encrypts new objects with SSE-KMS, the
// AWS managed key aws/s3 and S3 Bucket Keys by default (modules/secure-bucket).
// With encrypt = true and no kms_key_id, Terraform 1.17 sends
// x-amz-server-side-encryption: AES256 with every state and lock object
// (internal/backend/remote-state/s3/client.go, put() and lockWithFile()),
// which overrides that default. The blocks therefore set no encryption
// argument at all. They start no program and need no network.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const repoRoot = path.join(__dirname, '..', '..');

function read(file) {
  return fs.readFileSync(path.join(repoRoot, file)).toString('utf8');
}

// The lines of the backend "s3" block, from its header to the first line
// that closes it. prefix is the text in front of every line: "" for a live
// block, "#" for the commented template of bootstrap/terraform.tf.
function backendLines(file, prefix) {
  const lines = read(file).split('\n');
  const header = new RegExp(`^\\s*${prefix}\\s*backend "s3" \\{\\s*$`);
  const start = lines.findIndex((line) => header.test(line));
  assert.notEqual(start, -1, `no backend "s3" block in ${file}`);
  const closing = new RegExp(`^\\s*${prefix}\\s*\\}\\s*$`);
  const end = lines.findIndex((line, i) => i > start && closing.test(line));
  assert.notEqual(end, -1, `the backend "s3" block of ${file} is not closed`);
  return lines.slice(start + 1, end).map((line) => line.replace(new RegExp(`^\\s*${prefix}`), '').trim());
}

// The argument names of the block, without comments and blank lines.
function argumentNames(lines) {
  return lines
    .filter((line) => line !== '' && !line.startsWith('#'))
    .map((line) => line.split('=')[0].trim());
}

for (const [file, prefix, key] of [
  ['envs/dev/terraform.tf', '', 'dev/terraform.tfstate'],
  ['envs/prod/terraform.tf', '', 'prod/terraform.tfstate'],
  ['bootstrap/terraform.tf', '#', 'bootstrap/terraform.tfstate'],
]) {
  test(`${file}: the backend sets no encryption argument, so the bucket default SSE-KMS applies`, () => {
    const names = argumentNames(backendLines(file, prefix));
    for (const name of ['encrypt', 'kms_key_id', 'sse_customer_key']) {
      assert.ok(!names.includes(name), `${file} must not set ${name} in its backend "s3" block; found: ${names.join(', ')}`);
    }
  });

  test(`${file}: the backend keeps its key, Region and lock file, and no bucket`, () => {
    const lines = backendLines(file, prefix);
    assert.ok(lines.includes(`key          = "${key}"`), `${file} must use the key ${key}`);
    assert.ok(lines.includes('region       = "ap-southeast-1"'), `${file} must use ap-southeast-1`);
    assert.ok(lines.includes('use_lockfile = true'), `${file} must lock with use_lockfile`);
    assert.deepEqual(argumentNames(lines).sort(), ['key', 'region', 'use_lockfile'], `${file} must set only key, region and use_lockfile`);
  });
}
