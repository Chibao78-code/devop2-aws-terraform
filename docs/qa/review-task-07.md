# QA review: Task 7 (Node.js app and versioned release) and the R6-01, R6-02, R6-03 and R6-05 fixes

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Date | 2026-12-22 |
| Branch | `task-07-app-release`, compared with `f733d43` |
| Commits reviewed | `git diff f733d43..HEAD`: `88927cc`, `521de26`, `df19df8`, `2bedeea`, `45a9cf3`, `f85a316` (section 1). HEAD was `f85a316`; `git status` listed only `docs/team.md` (a TL change, not reviewed and not committed by QA). |
| Reviewed against | `docs/backlog/task-07.md` (Scope, Acceptance criteria); issue "Task 07" in `scripts/create-task-issues.ps1` (5 criteria); `docs/evidence/task-07.md`; `docs/qa/review-task-06.md`, section 6; ADR 0004 and ADR 0007; `docs/conventions.md` |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked); archive provider 2.8.1 (real); TFLint 0.66.0 with ruleset AWS 0.50.0; Checkov 3.4.15; Node.js v26.15.1 (`node --version`) |

Line numbers refer to the files at `f85a316`, and to the QA test files at the QA commit.

Severity scale, as in `docs/qa/review-task-02.md`:

- **blocker**: wrong or insecure behavior, or a broken quality gate. Fix before the pull request merges or before anything is deployed.
- **major**: a requirement from the backlog, the plan or the conventions is missing or unproven. Fix before Task 7 is marked done.
- **minor**: a gap in code, tests, validation or documentation with low risk. Fix at the start of the next task.
- **info**: an observation or a question. No change required.

## Summary

- No blocker and no major finding. Each of the 5 Task 07 criteria in the issue script and each of the 15 test or reading criteria in the backlog has a passing test or a line that proves it (section 3). The 5 criteria that need AWS are in the PO checklist (section 8).
- `scripts/check.ps1` exits 0 before and after the QA tests: 26 PASS. Checkov at the repository root: 79 passed, 0 failed, 18 skipped (14 before this task, plus `CKV2_AWS_34` and the 3 existing `modules/secure-bucket` skips on the new bucket).
- The plan sizes in the learning note are right: bootstrap `17 to add` from an empty state and `8 to add` on the 9 Task 2 resources; dev `30 to add` from an empty state and `1 to add` on the 29 Task 3 to 6 resources (2.2). The version `6ec71de93b7b`, the zip SHA-256 `5e587f95...` and the 7 zip files in the learning note are reproduced in a separate process (2.2).
- Both dev deviations hold. `nullable = false` cannot be checked with `expect_failures` (2.3). `CKV_AWS_186` applies only to the deprecated `aws_s3_bucket_object`, not `aws_s3_object` (2.4).
- R6-01, R6-02, R6-03 and R6-05 are fixed (4.2).
- QA added 15 app tests (`app/test/qa-edge-cases.test.js`), 5 release runs (`modules/release/tests/release_edge_cases.tftest.hcl` with fixtures `app_d` to `app_g`), and `override_data` in two QA files of `envs/dev/tests/` (5.2).
- Open items: 2 minor and 5 info findings (section 6). R7-01: a metadata answer over the 1024-byte limit gives `""` instead of `"unknown"`. R7-02: the release packs every file in the working copy of `app/`, including Git-ignored ones.

## 1. Commits and files

### 1.1 Commits

From `git log --oneline -12` and `git diff --stat f733d43..HEAD` (49 files, 1993 insertions, 11 deletions):

| Commit | Message | Main files |
|---|---|---|
| `88927cc` | fix(alb): reject null deletion protection, output the VPC ID and correct the CKV2_AWS_5 reason (task 06) | `modules/alb/variables.tf`, `outputs.tf`, `README.md`, `tests/alb.tftest.hcl`; `envs/dev/variables.tf`, `tests/dev.tftest.hcl`; `modules/security/main.tf`, `README.md`; ADR 0007 |
| `521de26` | feat(app): add the Node.js app with health check, IMDSv2 metadata and graceful shutdown (task 07) | `app/*` |
| `df19df8` | feat(release): add the release module with a content-hash version (task 07) | `modules/release/*` |
| `2bedeea` | feat(bootstrap): add the artifacts bucket and its SSM parameter, and wire the release into dev (task 07) | `bootstrap/main.tf`, `outputs.tf`, `tests/artifacts.tftest.hcl`; `envs/dev/*`; ADR 0007 |
| `45a9cf3` | test(app): check the keep-alive header that clients receive (task 07) | `app/test/server.test.js` |
| `f85a316` | docs: add ADR 0004 on packaging and the learning note for the app release (task 07) | `docs/adr/0004-app-packaging-and-deployment.md`, `docs/learning/task-07.md` |

### 1.2 Files

| File | How reviewed |
|---|---|
| `app/server.js`, `app/src/*.js`, `app/package.json` | Line by line; Node.js 24 API check (2.5) |
| `app/test/*.js` | Line by line, run |
| `modules/release/main.tf`, `variables.tf`, `outputs.tf`, `versions.tf`, `README.md`, `tests/` | Line by line, run |
| `bootstrap/main.tf`, `outputs.tf`, `tests/artifacts.tftest.hcl` | Line by line, run; plan size (2.2) |
| `envs/dev/main.tf`, `outputs.tf`, `variables.tf`, `terraform.tf`, `.terraform.lock.hcl`, `tests/*` | Diff line by line, run; plan size (2.2) |
| `modules/alb/*`, `modules/security/*` (R6 fixes) | Diff, run |
| ADR 0004, ADR 0007 | Against the code and the backlog |
| `docs/learning/task-07.md`, `docs/evidence/task-07.md` | Technical claims (5.4); checklist (section 8) |

## 2. Commands and main output

### 2.1 Quality gate

From the repository root at `f85a316`, before any QA change (Summary complete, test lines shortened to counts):

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
==> terraform test (bootstrap)              Success! 21 passed, 0 failed.
==> terraform test (modules/alb)            Success! 35 passed, 0 failed.
==> terraform test (modules/network)        Success! 44 passed, 0 failed.
==> terraform test (modules/release)        Success! 11 passed, 0 failed.
==> terraform test (modules/secure-bucket)  Success! 23 passed, 0 failed.
==> terraform test (modules/security)       Success! 18 passed, 0 failed.
==> terraform test (envs/dev)               Success! 12 passed, 0 failed.
==> checkov
File association not found for extension .py
Passed checks: 79, Failed checks: 0, Skipped checks: 18
==> node --test (app)
ℹ tests 26
ℹ pass 26
ℹ fail 0

================ Summary ================
PASS  terraform fmt -check -recursive
PASS  terraform init (bootstrap)
PASS  terraform validate (bootstrap)
PASS  terraform test (bootstrap)
PASS  terraform init (modules/alb)
PASS  terraform validate (modules/alb)
PASS  terraform test (modules/alb)
PASS  terraform init (modules/network)
PASS  terraform validate (modules/network)
PASS  terraform test (modules/network)
PASS  terraform init (modules/release)
PASS  terraform validate (modules/release)
PASS  terraform test (modules/release)
PASS  terraform init (modules/secure-bucket)
PASS  terraform validate (modules/secure-bucket)
PASS  terraform test (modules/secure-bucket)
PASS  terraform init (modules/security)
PASS  terraform validate (modules/security)
PASS  terraform test (modules/security)
PASS  terraform init (envs/dev)
PASS  terraform validate (envs/dev)
PASS  terraform test (envs/dev)
PASS  tflint --init
PASS  tflint --recursive
PASS  checkov
PASS  node --test (app)

All checks passed.
(exit code 0)
```

With the QA tests in place, the same command printed the same Summary with exit code 0: `modules/release` `16 passed` (11 + 5 QA runs), `node --test` `tests 41, pass 41, fail 0` (26 + 15 QA tests); every other count and Checkov unchanged. One intermediate run failed at `tflint --recursive` because a QA scratch module in a Git-ignored folder lacked `variables.tf` and `outputs.tf` (`terraform_standard_module_structure`); QA added the two empty files and the next run passed (R7-07).

### 2.2 Plan sizes, version and zip

Scratch test files in Git-ignored `build/` folders, run with `terraform test -test-directory=tests/build -verbose -no-color` (mock AWS provider; `override_data` for the SSM parameter in dev).

bootstrap, `bootstrap/tests/build/qa_tmp_task07_plan.tftest.hcl`:

```text
# run 1: command = apply with plan_options { target = [random_id.suffix, module.state_bucket, aws_budgets_budget.monthly] }
  state: aws_budgets_budget.monthly, random_id.suffix, 7 module.state_bucket resources (9)
# run 2: command = plan on that state
  # aws_ssm_parameter.artifacts_bucket_name will be created
      + insecure_value = "devop2-artifacts-f96483"
      + name           = "/devop2/artifacts-bucket-name"
      + tier           = "Standard"
      + type           = "String"
      + value          = (sensitive value)
  # module.artifacts_bucket.aws_s3_bucket.this will be created
      + bucket = "devop2-artifacts-f96483"
  (plus lifecycle, ownership controls, policy, public access block, encryption, versioning)
Plan: 8 to add, 0 to change, 0 to destroy.
Changes to Outputs:
  + artifacts_bucket_name = "devop2-artifacts-f96483"
```

9 + 8 = 17 from an empty state. The hex suffix matches the state bucket (`devop2-tfstate-f96483` in run 1).

dev, `envs/dev/tests/build/qa_tmp_task07_plan.tftest.hcl`:

```text
# run A: command = plan, plan_options { target = [module.network] }
Plan: 20 to add, 0 to change, 0 to destroy.

# run B: command = apply, target = [module.network, module.security, module.alb]
  state: 3 module.alb, 20 module.network, 6 module.security resources (29)
# run C: command = plan on that state
  # module.release.aws_s3_object.app will be created
      + bucket       = "devop2-artifacts-abc123"
      + content_type = "application/zip"
      + key          = "app/dev/app-6ec71de93b7b.zip"
      + source       = "./build/app-6ec71de93b7b.zip"
Plan: 1 to add, 0 to change, 0 to destroy.
Changes to Outputs:
  + app_version             = "6ec71de93b7b"
  + artifact_key            = "app/dev/app-6ec71de93b7b.zip"
```

29 + 1 = 30 from an empty state; no `to change`, so the R6 fixes change no resource. A full plan without targets passed these asserts, in a new `terraform test` process:

```hcl
output.app_version == "6ec71de93b7b"
module.release.artifact_sha256 == "5e587f95f7e7f7f7403f86197569f2c8715f3c0698ea1630889ac6cfa636d8ff"
module.release.artifact_files == ["package.json", "server.js", "src/config.js", "src/handler.js", "src/imds.js", "src/log.js", "src/server.js"]
```

So the version, the zip bytes and the 7 entries in `docs/learning/task-07.md`, steps 1b and 1c, match a second process on this machine. The `source` path is relative (`./build/...`), so it does not differ between machines.

### 2.3 R6-01: can `expect_failures` catch `nullable = false`?

Scratch module `modules/release/tests/build/qa_nullable/` with `variable "flag" { type = bool, nullable = false }`, and a run that sets `flag = null` with `expect_failures = [var.flag]`:

```text
Error: Required variable not set
  The given value is not suitable for var.flag ... required variable may not be set to null.
Error: Missing expected failure
  The checkable object, var.flag, was expected to report an error but did not.
Failure! 0 passed, 1 failed.
```

The dev's statement is right: the null check of `nullable = false` is not a custom condition, so a test cannot expect it. The validation `!= null` stops the plan and is testable (`rejects_null_deletion_protection`, `rejects_null_alb_deletion_protection`).

### 2.4 Checkov, check by check

- `checkov -d . --framework terraform --compact` in `modules/release`: no check ran at all (no output after the banner). No check in Checkov 3.4.15 targets `aws_s3_object`.
- The Checkov policy index lists `CKV_AWS_186` ("S3 bucket Object is encrypted by KMS using a customer managed Key") for resource type `aws_s3_bucket_object` only ([Checkov policy index, Terraform](https://www.checkov.io/5.Policy%20Index/terraform.html), read 2026-12-22). The module uses `aws_s3_object`, so the dev was right not to add a skip, and `modules/release/README.md` ("None") is right.
- New skip `CKV2_AWS_34` on `aws_ssm_parameter.artifacts_bucket_name`: inline at `bootstrap/main.tf:26`, ADR 0007 line 36. Reason (bucket name is not a secret) matches the backlog and the TL approval. The 3 other new skips are the existing `modules/secure-bucket` rows (`CKV_AWS_18`, `CKV_AWS_144`, `CKV2_AWS_62`), now counted twice. 14 + 1 + 3 = 18.

### 2.5 Node.js 24 compatibility of the app

The app runs on Node.js 24 in CI and on the instances; this machine has v26.15.1, so a Node 25 or 26 API would pass here and fail there. Every API in `app/` checked against the [Node.js 24 `http` documentation](https://nodejs.org/docs/latest-v24.x/api/http.html) (read 2026-12-22) or its "Added in" version:

| API | Where | Available since |
|---|---|---|
| `http.createServer({ keepAliveTimeout, headersTimeout }, handler)` | `src/server.js:54-57` | Options documented in v24 (example with `keepAliveTimeout: 60000`); `headersTimeout` v18.0 |
| `server.close()` closes idle connections | `src/server.js:90` | v19.0.0 |
| `server.closeAllConnections()`, `closeIdleConnections()` | `src/server.js:87`, `:98` | v18.2.0 |
| `http.request(url, { signal, agent: false }, cb)`, `AbortController` | `src/imds.js:24-28`, `:53` | v15.3 / v15.0 |
| `Object.hasOwn` (fake IMDS), numeric separators, optional `catch` binding | `test/fake-imds.js`, `src/server.js:16`, `src/config.js` | v16.9 / V8 in Node 12+ |
| `node:test` `t.after`, `node:assert/strict` `rejects` | `test/*.js` | v18.13 / v10 |
| `Array.prototype.at` (QA test only) | `test/qa-edge-cases.test.js` | v16.6 |

No API newer than Node 24 was found. Node 24.6 added `server.keepAliveTimeoutBuffer` (default 1 s, added to the socket timeout); the app does not set it, and the `Keep-Alive: timeout=65` header the load balancer sees is unchanged (test `a keep-alive client is told the 65-second timeout`).

### 2.6 Internal references in public files

`git diff --name-only "-GD-[0-9][0-9]|plan\.md|[Dd]ecision [0-9]+" 089684d HEAD -- app bootstrap modules envs docs/adr README.md .github`, then each file read. Results in R7-03.

## 3. Acceptance criteria

| AC | Source | Criterion | Result | Evidence |
|---|---|---|---|---|
| AC-1 | Backlog AC 1; issue 1 | `GET /health` returns 200 with `{"status":"ok"}` | Pass | `app/test/server.test.js:35`, `GET /health returns 200 with {"status":"ok"} as JSON`. QA: `HEAD /health returns 200, the JSON content type and no body` |
| AC-2 | Backlog AC 2; issue 1 | `GET /` returns instance ID and AZ from the fake metadata server and the version from `APP_VERSION` | Pass | `server.test.js:45`, `GET / returns the instance ID and the AZ ...`; `config.test.js`, `reads PORT, APP_VERSION and IMDS_ENDPOINT`; `app/server.js:13-18` passes `config.version` to `startServer` (by reading; the chain from the variable to the answer is not one test, see section 7) |
| AC-3 | Backlog AC 3; issue 1 | Unknown path returns 404 | Pass | `server.test.js:70`, `an unknown path returns 404 ...` (`/nope`, `/health/extra`, `/healthz`). QA: `an unknown path returns 404 for every method, not 405`, `near misses of the health check path return 404` |
| AC-4 | Backlog AC 4; issue 2 | Token with `PUT /latest/api/token`, sent with every metadata request; the fake answers 401 without it | Pass | `app/test/imds.test.js:22`, `gets a token with PUT and the TTL header first, ...` (TTL `60`, both GETs carry `tok-42`); `imds.test.js:9`; fake 401 branch in `app/test/fake-imds.js` (metadata paths, token mismatch) |
| AC-5 | Backlog AC 5; issue 2 | Metadata service silent: the app starts within the timeout and reports `"unknown"` | Pass, see R7-01 | `server.test.js:105`, `the app starts and reports "unknown" when the metadata service does not answer` (300 ms timeout, start under 1500 ms, `/health` 200); `imds.test.js`, `returns "unknown" within the timeout ...`. QA: 401 with a token, 500 on the token, 500 on one value, token then hang, and the startup log with `metadataError` |
| AC-6 | Backlog AC 6; issue 2 | Shutdown: request in progress gets 200, new connections refused, idle keep-alive closed, closes before the deadline | Pass | `server.test.js:192`, `shutdown: the request in progress completes, ...` (`ECONNREFUSED`, idle socket `close`, 200 with `Connection: close`, `forced: false`, under 5000 ms); `shutdown: after the deadline, ...` (`forced: true`, `ECONNRESET`). QA: `shutdown with no open connection ends at once and is not forced`, `the default shutdown deadline is 10 seconds, ...` |
| AC-7 | Backlog AC 7 | `keepAliveTimeout` is 65000 ms | Pass | `server.test.js:147`, `keepAliveTimeout is 65000 ms and headersTimeout is longer`; `a keep-alive client is told the 65-second timeout` |
| AC-8 | Backlog AC 8; issue 2 | SIGTERM calls the same shutdown function as the tests | Pass, by reading | `app/server.js:20-28`: `stop` calls `app.shutdown()`, the function that `startServer` returns (`app/src/server.js:80-102`) and that every shutdown test calls. The handler is registered only when `main()` runs, which happens only under `require.main === module` (`app/server.js:33`). On an instance: Task 9 |
| AC-9 | Backlog AC 9; issue 3 | `artifact_key` matches `^app/dev/app-[0-9a-f]{12}\.zip$`; the object uses that key and `bucket_name` | Pass | `modules/release/tests/release.tftest.hcl:29`, run `artifact_key_and_object` |
| AC-10 | Backlog AC 10 | Folders that differ only in `test/` give the same version; one byte elsewhere gives another | Pass | Runs `test_folder_changes_nothing` (version and zip SHA-256 equal for `app_a` and `app_b`), `one_byte_changes_the_version`, `version_formula`. QA: `release_edge_cases.tftest.hcl` (5.2) |
| AC-11 | Backlog AC 11 | Object sets neither `etag` nor `source_hash` | Pass | Run `no_etag_and_no_source_hash` (`command = apply`, mock `etag` survives, `source_hash == null`) |
| AC-12 | Backlog AC 12 | In `envs/dev`, with `override_data`, `artifact_key` starts with `app/dev/app-` | Pass | `envs/dev/tests/release_wiring.tftest.hcl:24`, run `dev_release`; `root_passes_environment_to_release_module` shows the value is passed |
| AC-13 | Backlog AC 13 | Lock file of `envs/dev` has `hashicorp/archive` hashes for `windows_amd64` and `linux_amd64` | Pass, see note | `envs/dev/.terraform.lock.hcl:4-24`: version `2.8.1`, 2 `h1:` hashes (the same pattern as the `aws` block, one per platform) and 13 `zh:` hashes. `terraform init` printed `Reusing version 2.8.1 of hashicorp/archive from the dependency lock file`. The `linux_amd64` `h1:` cannot be proven offline (same limit as `docs/qa/review-task-02.md`); CI on Linux checks it |
| AC-14 | Backlog AC 14; issue 4 | Artifacts bucket starts with `devop2-artifacts-` and ends with the state bucket suffix | Pass | `bootstrap/tests/artifacts.tftest.hcl:13`, run `artifacts_bucket_and_parameter`, asserts at 16-19 and 21-24; module `modules/secure-bucket` at `bootstrap/main.tf:17-21` |
| AC-15 | Backlog AC 15 | Parameter `/devop2/artifacts-bucket-name` has type `String` and holds the bucket name | Pass | Same run, asserts at 31-34, 36-39, 45-48 (`insecure_value`) |
| AC-16 | Backlog AC 16 | After deployment: artifacts bucket settings and the parameter | Manual, for the PO | Section 8; evidence "Artifacts bucket and parameter" |
| AC-17 | Backlog AC 17 | The bucket has `app/dev/app-<version>.zip` equal to the output; a second plan reports no changes | Manual, for the PO | Section 8. Supporting: zip stable across plans (`zip_is_stable_across_plans`) and across processes (2.2) |
| AC-18 | Backlog AC 18 | The zip has no entry under `test/` | Pass by test; manual for the PO | `test_folder_changes_nothing` (same zip bytes with different `test/` files); 7 files in 2.2; PO lists the zip (section 8) |
| AC-19 | Backlog AC 19; issue 5 | ADR 0004 records packaging, deployment, AMI and alternatives | Pass | `docs/adr/0004-app-packaging-and-deployment.md`: Decision paragraphs Packaging (line 20), Version (22), Storage (24), Deployment (26), AMI (28); Alternatives: Packer, CodeDeploy, ECS |
| AC-20 | Backlog AC 20 | Checkov reports no failed check | Pass | 2.1, 2.4 |

## 4. Scope, decisions and conventions

### 4.1 Task 7 scope

| # | Requirement | Source | Result | Evidence |
|---|---|---|---|---|
| S-01 | Node.js 24, no dependencies, entry `app/server.js`, Node 24 APIs only | Backlog | Pass | `app/package.json` (no `dependencies`, `engines.node >=24`); 2.5 |
| S-02 | `package.json`: `private: true`, `"test": "node --test"` | Backlog | Pass | `app/package.json:5`, `:9` |
| S-03 | JSON answers with `Content-Type: application/json`; `/health`, `/`, 404 | Backlog | Pass | `app/src/handler.js:16-46`; extra: 405 with `Allow` for other methods, `HEAD`, `Cache-Control: no-store` |
| S-04 | `PORT`, `APP_VERSION`, `IMDS_ENDPOINT` with defaults | Backlog | Pass | `app/src/config.js`; QA PORT and endpoint edge cases |
| S-05 | IMDSv2 once at startup, TTL 60, timeout, `"unknown"` on failure | Backlog | Pass, see R7-01 | `app/src/imds.js:52-81`; one deadline for the whole read (`AbortController`) |
| S-06 | `keepAliveTimeout` 65 s; relation to `headersTimeout` checked | Backlog | Pass | `app/src/server.js:16`, `:20` (66 s, below `requestTimeout` 300 s) |
| S-07 | SIGTERM: `server.close()`, finish requests, exit 0; deadline 10 s then `closeAllConnections()` | Backlog | Pass, see R7-06 | `app/src/server.js:23`, `:80-102`; `app/server.js:20-28` |
| S-08 | Code layout: factory function, listen and SIGTERM only as main program; tests in process | Backlog; `docs/team.md` 5.2 | Pass | `app/src/server.js:36`; `app/server.js:33-38`; no test starts a child process |
| S-09 | One log line at startup and at shutdown | Backlog | Pass | `app/src/server.js:62-72`, `:92`; `app/server.js:21`; tests on the log lines |
| S-10 | Fake IMDS on `127.0.0.1`, random port, 401 without token | Backlog | Pass | `app/test/fake-imds.js`. Every test server, QA ones included, listens on `127.0.0.1` port 0; no test uses the default `169.254.169.254` (`startServer` gets `imdsEndpoint` in every test; `config.test.js` only parses) |
| S-11 | `modules/release`: providers, inputs, version formula, `archive_file`, `aws_s3_object`, no `etag`/`source_hash` | Backlog; D-05 | Pass | `modules/release/main.tf:12`, `:16`, `:25-31`, `:33-53`; `versions.tf` |
| S-12 | Outputs `version` and `artifact_key` | Backlog | Pass, see R7-04 | Output named `artifact_version`; `artifact_key` read from the object |
| S-13 | `create_before_destroy` on `aws_s3_object.app` | D-15 | Pass, by reading | `modules/release/main.tf:47-52`. `terraform test` cannot read `lifecycle`, so no run checks it |
| S-14 | Module README with "why the version is not the hash of the zip" | Backlog | Pass, see R7-05 | `modules/release/README.md` |
| S-15 | `bootstrap/`: `module "artifacts_bucket"`, SSM parameter `String`, output | Backlog | Pass | `bootstrap/main.tf:17-35`, `outputs.tf:6-9` |
| S-16 | `envs/dev`: data source with `insecure_value`, `module "release"`, outputs, `archive ~> 2.0` | Backlog | Pass | `envs/dev/main.tf:43-54`, `outputs.tf:51-59`, `terraform.tf:9-12` |
| S-17 | Learning note topics | Backlog | Pass, see R7-05 | `docs/learning/task-07.md`, "Khái niệm chính" |
| S-18 | Module files, constraints, documented variables and outputs | Conventions | Pass | `versions.tf:2`, `:7`, `:11`; TFLint passes |

### 4.2 R6 findings from the Task 6 review

| ID | Status | Evidence |
|---|---|---|
| R6-01 | Fixed | Validation `!= null` in `modules/alb/variables.tf` (`deletion_protection`) and `envs/dev/variables.tf` (`alb_deletion_protection`); runs `rejects_null_deletion_protection` (`modules/alb/tests/alb.tftest.hcl`) and `rejects_null_alb_deletion_protection` (`envs/dev/tests/dev.tftest.hcl`). Validation instead of `nullable = false` is justified (2.3) |
| R6-02 | Fixed | `modules/alb/outputs.tf`, output `vpc_id` from `aws_lb_target_group.app.vpc_id`; run `vpc_id_output`; `dev.tftest.hcl`, run `security_groups_use_the_dev_vpc` (`command = apply`) asserts `module.alb.vpc_id == module.network.vpc_id` |
| R6-03 | Fixed | `modules/security/main.tf:11`, `:22`, `modules/security/README.md` and ADR 0007 line 28 now say "from one module's output into another module's input", matching the QA reproduction |
| R6-05 | Fixed | `modules/alb/README.md`, "Tests": a line for `alb_edge_cases.tftest.hcl` |
| R6-04, R6-06 | Still open (info, not in this task's scope) | PO checklist of Task 6 |

## 5. Test design and edge cases

### 5.1 Gaps in the dev's tests, closed by QA

| Gap | Why the dev's tests miss it | QA test |
|---|---|---|
| `HEAD` | No test sends `HEAD`, though the handler supports it | `HEAD /health returns 200, the JSON content type and no body` |
| Methods on `/` and on unknown paths | Only `POST /health` is tested | `a method other than GET or HEAD on / returns 405 ...` (5 methods), `an unknown path returns 404 for every method, not 405` |
| Query string on `/` | Only `/health?probe=1` | `a query string on / keeps the metadata answer` |
| Near misses of `/health` | The load balancer checks the exact path | `near misses of the health check path return 404` (`/health/`, `/HEALTH`, `//health`, `/health%20`, `/health.json`) |
| Metadata 401 with a token, 500 on the token, 500 on one value | Only a hang, a closed port and a 404 on the token | three `QA: metadata ...` / `token request ...` / `one metadata value ...` tests |
| Token then hang | The hang test hangs on the token, so it does not show that one deadline covers the second step | `the token arrives but the metadata requests hang: "unknown" within the one deadline` |
| Startup log on metadata failure | The log test uses a working fake | `when the metadata read fails, the app still serves /health and logs the reason` |
| PORT ends and odd forms | Tested `0`, `65536`, `-1`, `3000.5`, `abc`, `30 00` | `PORT accepts the ends of the range 1 and 65535`; `PORT rejects signs, spaces, hex, exponents ...` (`+3000`, leading and trailing space, `0x10`, `1e3`, trailing newline, Arabic-Indic digits) |
| Trailing slash in `IMDS_ENDPOINT` | Not tested | `IMDS_ENDPOINT loses its trailing slashes, ...` |
| Shutdown with no connection; default deadline | Shutdown tests always have open connections and pass a custom deadline | `shutdown with no open connection ends at once and is not forced`; `the default shutdown deadline is 10 seconds, ...` |
| The two file filters of the release | `fileset` decides the version and `archive_file` `excludes` decides the zip. If they disagreed on a file, a change to it would change the zip but not the key, and S3 would keep the old object (no `etag`, no `source_hash`) | `release_edge_cases.tftest.hcl` (5.2) |

### 5.2 Committed QA tests

`app/test/qa-edge-cases.test.js` (new, 15 tests, all against servers on `127.0.0.1` port 0): the tests in 5.1.

`modules/release/tests/release_edge_cases.tftest.hcl` (new, 5 runs, `command = plan`, `mock_provider "aws" {}`), fixtures in `modules/release/tests/fixtures/`:

| Run | Fixture | Checks |
|---|---|---|
| `dotfile_and_nested_test_folder_are_released` | `app_d`: `server.js`, `.hidden`, `src/test/keep.js`, `test/a.test.js` | File list `[".hidden", "server.js", "src/test/keep.js"]`: dotfiles and a nested `test/` count, only the top-level `test/` is left out |
| `dotfile_reaches_version_and_zip` | `app_e` = `app_d` without `.hidden` | Version and zip SHA-256 both differ from `app_d` |
| `nested_test_folder_reaches_version_and_zip` | `app_f` = `app_d` without `src/test/keep.js` | Version and zip SHA-256 both differ |
| `rejects_source_dir_with_only_tests` | `app_g`: only `test/only.test.js` | Rejected by `var.source_dir` |
| `prod_and_dev_share_the_version_of_app_d` | `app_d`, `environment = "prod"` | `app/prod/app-<same version>.zip` |

So both filters agree on dotfiles and on nested `test/` folders, on Windows. CI runs the same runs on Linux.

`envs/dev/tests/nat_layout_wiring.tftest.hcl` and `security_wiring.tftest.hcl` (QA files of Tasks 4 and 5): an `override_data` block for `data.aws_ssm_parameter.artifacts_bucket` with `insecure_value = "devop2-artifacts-abc123"`. Without it both files passed, because the mock fills `insecure_value` with a random 8-character lowercase string that happens to satisfy the bucket name rule of `modules/release`; the fixed value removes that dependence on how the mock builds strings. The runs and asserts are unchanged.

`bootstrap/tests/budget_amount_edge_cases.tftest.hcl` (QA file of Task 5): the comment at line 30-33 no longer names an internal decision ID (R7-03).

### 5.3 Edge cases tried and not committed

| Case | Observed | Kept? |
|---|---|---|
| Metadata answer of 4096 bytes after a valid token | `instanceId` is `""`, not `"unknown"`, and `error` is unset | No: the test fails on the current code; R7-01 |
| `nullable = false` with `expect_failures` | Missing expected failure (2.3) | No: scratch only |

Test for R7-01, for the dev to add with the fix (it fails today with `'' !== 'unknown'`):

```js
test('a metadata answer longer than 1024 bytes is refused', async (t) => {
  const server = http.createServer((req, res) => {
    if (req.url === '/latest/api/token') res.writeHead(200).end('token-ok');
    else res.writeHead(200).end('x'.repeat(4096));
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise((resolve) => { server.closeAllConnections(); server.close(resolve); }));

  const metadata = await readInstanceMetadata({ endpoint: `http://127.0.0.1:${server.address().port}`, timeoutMs: 2000 });

  assert.equal(metadata.instanceId, 'unknown');
  assert.match(metadata.error, /longer than 1024 bytes/);
});
```

### 5.4 Claims checked in the learning note, ADR and README

| Claim | Where | Result | Evidence |
|---|---|---|---|
| Bootstrap `Plan: 17 to add` (empty) and `8 to add` (Task 2 state) | `task-07.md`, step 1a | Confirmed | 2.2 |
| Dev `Plan: 30 to add` (empty) and `1 to add` (Task 6 state); `20 to add` for `module.network` | `task-07.md`, step 1b | Confirmed | 2.2 |
| Version `6ec71de93b7b`, key and `source` in the plan; both outputs known at plan time | step 1b | Confirmed | 2.2 |
| Zip SHA-256 `5e587f95...` stable across processes | step 1b | Confirmed in a third process | 2.2 |
| 7 zip entries, none under `test/` | step 1c | Confirmed for the version file list; the zip listing is for the PO | 2.2, section 8 |
| `Destroy complete! Resources: 30 destroyed.` | step 1d | Consistent with 30 resources | 2.2 (not run against AWS) |
| `node --test`: `pass 26` | step 2; file table | True at `f85a316`; 41 with the QA tests | R7-05 |
| `nullable = false` cannot be tested with `expect_failures` | "nullable = false và R6-01" | Confirmed | 2.3 |
| `CKV_AWS_186` does not fire on `aws_s3_object` | Checkov paragraph; `modules/release/main.tf:34-37` | Confirmed; it targets `aws_s3_bucket_object` | 2.4 |
| Checkov 79 / 0 / 18, before 63 / 0 / 14 | Checkov paragraph | Confirmed (the 63 / 14 figure is from `docs/qa/review-task-06.md`) | 2.1 |
| `server.close()` closes idle connections since Node 19; `closeIdleConnections()` after `close()` is harmless | `app/src/server.js:95-97` | Matches the Node 24 docs | 2.5 |
| Archive provider sets modification times to zero | `modules/release/main.tf:21-24`; ADR 0004 | Consistent with the test (same zip SHA-256 across processes); provider source not read | 2.2 |
| The dev's mutations each fail a test | "Thử phá" | Not re-run (needs edits outside `tests/`). By reading: a wrong token header gives 401 from the fake and fails `imds.test.js:9`, `:22` and the two `GET /` tests; removing `Connection: close` fails the assert on `slowRes.headers.connection`; `excludes = []` makes `app_b` zip differ in `test_folder_changes_nothing` | |

## 6. Findings

No blocker or major finding.

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R7-01 | minor | `app/src/imds.js:33-46` | When an answer exceeds `MAX_BODY_BYTES` (1024), the `data` handler calls `req.destroy(err)` and returns, but the response `end` event still fires with status 200 and no chunks, so the promise resolves with `""`. Observed with a 4096-byte answer after a valid token: `instanceId` and `availabilityZone` are `""`, and `error` is unset (5.3). The comment at `imds.js:8-9` and the learning note ("Câu trả lời dài quá 1024 byte bị bỏ") promise `"unknown"`. A real IMDS never sends 1 KB for these paths, so the risk is low; the size guard just does not work. An empty 200 answer would also give `""`. | Remember the overflow in a flag and reject in the `end` handler when it is set; also reject an empty value. Add the test in 5.3. |
| R7-02 | minor | `modules/release/main.tf:12`, `:25-31`; `envs/dev/main.tf:52` | The version and the zip cover every file in the working copy of `app/` outside `test/`, also files that Git ignores or does not track: `node_modules/`, a `package-lock.json` written by `npm install`, `.env`, `Thumbs.db`, editor backups. QA run `dotfile_and_nested_test_folder_are_released` shows that hidden files count. On the PO's machine such a file changes the version (the plan would not show `6ec71de93b7b`) and ships the file to S3; in CI the checkout is clean, so CI and the PO's machine can disagree. "Same commit, same version" holds only for a clean working copy. | Use an explicit list for both the hash and the zip (for example `server.js`, `package.json`, `src/**`), or one shared exclude list (`test/**`, `node_modules/**`, `.env*`, ...) for `fileset` and `excludes`. Until then, the learning note can say to run the plan from a clean `app/` (`git status app` empty). |
| R7-03 | info | `app/src/server.js:17` (D-06); `bootstrap/main.tf:23` (D-02), `:39` (D-11); `bootstrap/tests/artifacts.tftest.hcl:2` (D-02); `envs/dev/main.tf:41` (D-02); `envs/dev/tests/release_wiring.tftest.hcl:2` (D-02); `modules/release/main.tf:50` (D-15); `docs/adr/0004-app-packaging-and-deployment.md:22` (D-05), `:24` (D-02), `:26` (D-07, D-06), `:28` (D-04), `:35` (D-10); `docs/adr/0007-checkov-exceptions.md:28` ("decision 16 (c)"), `:36` (D-15) | Code, tests and ADRs name internal decision IDs that live only in the Git-ignored plan, which readers of the public repository cannot see (`docs/team.md`, 5.2). No file in the scanned paths names `docs/plan.md`. `docs/learning/task-07.md` also names D-06 (not in the list of the rule). QA removed the one in its own file `bootstrap/tests/budget_amount_edge_cases.tftest.hcl:31`. | Dev, at Task 8: replace each ID with the reason itself or with an ADR link. |
| R7-04 | info | `modules/release/outputs.tf:1`; `docs/backlog/task-07.md` (Scope, Outputs) | The backlog names the output `version`; the module calls it `artifact_version` (the root output is `app_version`). The README documents the real name, and no acceptance criterion depends on it. | No change needed; keep `artifact_version`, as it is clearer next to `artifact_key`. |
| R7-05 | info | `docs/learning/task-07.md` (file table "26 test", step 2 "pass 26"); `modules/release/README.md`, "Tests" | With the QA tests, `node --test` prints `pass 41`, and `modules/release` has the QA file `release_edge_cases.tftest.hcl`, which the README does not list (as R6-05). The tester may not edit these files. | Dev: change "26" to the current count (or to "`fail 0`"), and add one line for the QA file in the release README. |
| R7-06 | info | `app/server.js:25`; `app/src/server.js:85-94` | After the 10-second deadline the app relies on `server.close()` calling back once `closeAllConnections()` has destroyed every socket. That holds for HTTP connections (tested by `shutdown: after the deadline, ...`), but there is no outer guard that exits if the callback never comes. systemd kills the service after its stop timeout (90 s by default), so the process cannot hang for ever. | Optional: in `app/server.js`, a second timer (`unref()`) a little after the deadline that calls `process.exit(0)`. |
| R7-07 | info | Git-ignored, untracked scratch files | `bootstrap/tests/build/qa_tmp_task07_plan.tftest.hcl`, `envs/dev/tests/build/qa_tmp_task07_plan.tftest.hcl`, `modules/release/tests/build/qa_tmp_nullable.tftest.hcl`, `modules/release/tests/build/qa_nullable/main.tf`, `variables.tf`, `outputs.tf`. The tester has no delete command. They now hold only comments and a `terraform` block with `required_version`, so TFLint, Checkov and `terraform test` pass with them. The Task 6 scratch files of R6-07 are still there too. | TL: delete the `build/` folders under `bootstrap/tests/`, `envs/dev/tests/`, `modules/alb/tests/` and `modules/release/tests/`. |

## 7. Not checked, and why

- Anything that needs AWS: no credentials, and the tester may not call AWS. The bucket settings, the parameter in Parameter Store, the object and its encryption, the second plan with `No changes.`, and the teardown are in the PO checklist.
- The `linux_amd64` `h1:` hash of `hashicorp/archive`: needs the Linux package; CI checks it when it runs `terraform init` on Ubuntu.
- The whole chain `APP_VERSION` environment variable, `main()`, `GET /` in one test: `main()` listens on every interface and registers process signal handlers, and `PORT=0` is rejected by the config rule, so a test would need a fixed port and would change the test process. Each link is tested or read (AC-2).
- `node server.js` with `curl.exe` (learning note, step 2): `curl.exe` and long-running programs are not in the tester's command list. The tests cover the same answers.
- The app on Node.js 24 itself: only Node 26 is installed. API check by reading (2.5); CI runs Node 24.
- The dev's code mutations: they need edits outside `tests/`. Checked by reading (5.4).
- The archive provider source (`zip_archiver.go`): not read; the zip stability is shown by the tests and by the cross-process SHA-256 (2.2).

## 8. Manual checks for the PO after the deployment

These follow `docs/evidence/task-07.md` and `docs/learning/task-07.md`, steps 1 to 3. Every `aws` command here only reads. Do not paste the account ID: `aws sts get-caller-identity` prints it, and the ARN of the parameter and the `SSEKMSKeyId` of an object contain it. Never paste the value of `TF_VAR_budget_email`.

Local checks:

- [ ] `scripts/check.ps1` (no `-Skip*`): the Summary has `PASS  node --test (app)` and PASS lines for `terraform test (bootstrap)`, `terraform test (modules/release)` and `terraform test (envs/dev)`.
- [ ] `node --test` in `app/`: `fail 0` (the count is 41 with the QA tests, R7-05).
- [ ] `git status app` prints nothing before the dev plan, so no untracked file changes the version (R7-02).

Bootstrap, in `bootstrap/`:

- [ ] `bootstrap/backend.hcl` exists with one line, `bucket = "<state bucket name>"`; `git status` does not list it.
- [ ] `aws sts get-caller-identity`: `Arn` ends with `user/devop2-admin`.
- [ ] `terraform init -backend-config=backend.hcl` prints `Terraform has been successfully initialized!`.
- [ ] `terraform plan -out=tfplan` prints `Plan: 8 to add, 0 to change, 0 to destroy.` (Task 2 state) or `Plan: 17 to add, 0 to change, 0 to destroy.` (empty state). Any change or destroy: stop and send the plan to the team.
- [ ] In the plan: `module.artifacts_bucket.aws_s3_bucket.this` with `bucket = "devop2-artifacts-<hex>"`, the same `<hex>` as the state bucket; `aws_ssm_parameter.artifacts_bucket_name` with `name = "/devop2/artifacts-bucket-name"`, `type = "String"`, `tier = "Standard"` and a readable `insecure_value` (only `value` shows `(sensitive value)`).
- [ ] After the deployment from `tfplan`: `terraform output artifacts_bucket_name` prints the bucket name.

Artifacts bucket and parameter (console or CLI), the same list as the evidence file:

- [ ] S3: bucket `devop2-artifacts-<hex>`; Versioning Enabled; default encryption SSE-KMS with Bucket Key enabled; Block all public access On; Object Ownership Bucket owner enforced; bucket policy has `DenyInsecureTransport`.
- [ ] Parameter Store: `/devop2/artifacts-bucket-name`, type String, value equal to the bucket name. CLI: `aws ssm get-parameter --region ap-southeast-1 --name /devop2/artifacts-bucket-name --query "Parameter.[Name,Type,Value]" --output table` (keep `--query`; the full output has the ARN).

dev, in `envs/dev`:

- [ ] `terraform init -backend-config=backend.hcl` (needed again: new module and new provider) prints `Reusing version 2.8.1 of hashicorp/archive from the dependency lock file`.
- [ ] `terraform plan -out=tfplan` prints `Plan: 30 to add, 0 to change, 0 to destroy.` (empty state) or `Plan: 1 to add, 0 to change, 0 to destroy.` (the 29 Task 3 to 6 resources exist). The plan fails if bootstrap has not created the parameter yet.
- [ ] In the plan: `module.release.aws_s3_object.app` with `bucket = "devop2-artifacts-<hex>"`, `key = "app/dev/app-<12 hex>.zip"`, `source = "./build/app-<12 hex>.zip"`, `content_type = "application/zip"`; `Changes to Outputs` shows `app_version` and `artifact_key` with known values. On this branch with a clean `app/` the version is `6ec71de93b7b`.
- [ ] After the deployment: `terraform output app_version` and `terraform output artifact_key`; the 12 characters in the key equal `app_version`.
- [ ] A second `terraform plan` prints `No changes.`

Artifact checks:

- [ ] `aws s3api head-object --region ap-southeast-1 --bucket $bucket --key $key --query "[ContentLength,ServerSideEncryption]" --output text` prints a size of a few KB and `aws:kms`.
- [ ] S3 console: the object is under `app/dev/` in the artifacts bucket.
- [ ] The local zip in `envs/dev/build/` lists exactly `package.json`, `server.js`, `src/config.js`, `src/handler.js`, `src/imds.js`, `src/log.js`, `src/server.js`; nothing under `test/`.

Teardown at the end of the session (the same list as the evidence file):

- [ ] The teardown command in `envs/dev` prints `Destroy complete! Resources: 30 destroyed.`
- [ ] EC2 console: no `devop2-dev-alb`. VPC console: no NAT gateway in the Available state; no Elastic IP with the tag `Project = devop2`.
- [ ] S3 console: the state bucket and the artifacts bucket still exist; the artifacts bucket shows the zip as a noncurrent version with a delete marker under "Show versions".

Pull request:

- [ ] Job `checks` is green on Ubuntu (this also proves the `linux_amd64` hash of `hashicorp/archive` and runs the app tests on Node.js 24); the description has `Closes #<issue of Task 7>`.
