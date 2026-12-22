# QA review: Task 8 (IAM role for the app instances) and the R7-01 to R7-06 fixes

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Date | 2026-12-22 |
| Branch | `task-08-app-iam`, compared with `ce9d197` |
| Commits reviewed | `git diff ce9d197..HEAD`: `8631ffb` (TL, `docs/team.md`), `e133b6f`, `6a1592d`, `d04b33c` (Task 7 fixes), `85640ae`, `5c70cfd`, `827b4d5` (Task 8). HEAD was `827b4d5`; `git status --short` was empty before QA started. |
| Reviewed against | `docs/backlog/task-08.md` (Scope, Acceptance criteria); issue "Task 08" in `scripts/create-task-issues.ps1` (4 criteria); `docs/evidence/task-08.md`; `docs/qa/review-task-07.md`, sections 5.3 and 6; `docs/team.md`, section 5.2; `docs/conventions.md` |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked); archive provider 2.8.1 (real); TFLint 0.66.0 with ruleset AWS 0.50.0; Checkov 3.4.15; Node.js v26.15.1 |

Line numbers refer to the files at `827b4d5`, and to the QA test files at the QA commit.

Severity scale, as in `docs/qa/review-task-02.md`:

- **blocker**: wrong or insecure behavior, or a broken quality gate. Fix before the pull request merges or before anything is deployed.
- **major**: a requirement from the backlog, the plan or the conventions is missing or unproven. Fix before Task 8 is marked done.
- **minor**: a gap in code, tests, validation or documentation with low risk. Fix at the start of the next task.
- **info**: an observation or a question. No change required.

## Summary

- No blocker, no major and no minor finding. Each of the 4 Task 08 criteria in the issue script and each of the 7 test criteria in the backlog has a passing test (section 3). The 4 criteria that need AWS are in the PO checklist (section 8).
- `scripts/check.ps1` exits 0 with the QA tests: 29 PASS. Checkov at the repository root: 94 passed, 0 failed, 18 skipped (no new skip).
- No action or resource has a `*` except the trailing one after `app/<env>/`. With `environment = "prod"` the resource is exactly `arn:aws:s3:::<bucket>/app/prod/*`. Role and instance profile names stay within the IAM limits (64 and 128 characters).
- The "no `kms:Decrypt`" reasoning matches the AWS KMS Developer Guide, but only a real download proves it (2.4, R8-01).
- R7-01 to R7-06 are fixed (4.2). The R7-02 change to the QA file `modules/release/tests/release_edge_cases.tftest.hcl` is correct: `.hidden` is now left out, and the runs assert that.
- No tracked file outside `docs/learning/`, `docs/qa/`, `docs/team.md` and `AGENTS.md` names an internal decision ID (2.5).
- Plan sizes measured: `Plan: 34 to add, 0 to change, 0 to destroy.` from an empty state; `4 to add` for `module.app_iam` alone. On a state with the Task 7 artifact key, the real provider replaces the S3 object, which gives `5 to add, 0 to change, 1 to destroy`; the mock cannot show a replacement (2.3, R8-02).
- QA added 11 runs (`modules/app-iam/tests/app_iam_edge_cases.tftest.hcl`) and 6 app tests (`app/test/qa-task08-edge-cases.test.js`), all passing on the current code (5.2).

## 1. Commits and files

### 1.1 Commits

From `git log --oneline ce9d197~1..HEAD` and `git diff --stat ce9d197..HEAD` (46 files, 1498 insertions, 68 deletions):

| Commit | Message | Main files |
|---|---|---|
| `8631ffb` | docs(team): keep internal decision IDs out of committed code and docs (task 07) | `docs/team.md` (TL) |
| `e133b6f` | fix(app): reject oversized or empty metadata answers and add a fallback exit after the shutdown deadline (task 07) | `app/src/imds.js`, `app/src/stop.js`, `app/server.js`, `app/test/imds.test.js`, `app/test/stop.test.js` |
| `6a1592d` | fix(release): filter the version and the zip with one shared exclude list (task 07) | `modules/release/main.tf`, `variables.tf`, `outputs.tf`, `README.md`, `tests/release_excludes.tftest.hcl`, `tests/release_edge_cases.tftest.hcl`, fixtures `app_h`, `app_i`, `tests/fixtures/.gitignore` |
| `d04b33c` | docs: state reasons instead of internal decision IDs and update the Task 7 test counts (task 07) | `app/src/server.js`, `bootstrap/main.tf`, `bootstrap/tests/artifacts.tftest.hcl`, `envs/dev/main.tf`, `envs/dev/tests/release_wiring.tftest.hcl`, ADR 0004, ADR 0007, `docs/learning/task-07.md` |
| `85640ae` | feat(app-iam): add the instance role with Session Manager and read access to its own releases (task 08) | `modules/app-iam/*` |
| `5c70cfd` | feat(dev): wire the app instance role into the dev root (task 08) | `envs/dev/main.tf`, `outputs.tf`, `tests/app_iam_wiring.tftest.hcl`, `mock_data "aws_partition"` in 4 existing test files |
| `827b4d5` | docs: add the learning note for the app instance role (task 08) | `docs/learning/task-08.md` |

### 1.2 Files

| File | How reviewed |
|---|---|
| `modules/app-iam/main.tf`, `variables.tf`, `outputs.tf`, `versions.tf`, `README.md`, `tests/` | Line by line, run |
| `envs/dev/main.tf`, `outputs.tf`, `tests/*` | Diff line by line, run; plan size (2.3) |
| `app/src/imds.js`, `app/src/stop.js`, `app/server.js`, `app/test/*.js` | Line by line, run; Node.js 24 API check (2.6) |
| `modules/release/*` | Diff line by line, run |
| ADR 0004, ADR 0007, `bootstrap/*`, `docs/learning/task-07.md` | Diff (R7-03) |
| `docs/learning/task-08.md`, `docs/evidence/task-08.md` | Technical claims (5.3); checklist (section 8) |

## 2. Commands and main output

### 2.1 Quality gate

From the repository root, with the QA tests in place (Summary complete, test lines shortened to counts):

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
==> terraform test (bootstrap)              Success! 21 passed, 0 failed.
==> terraform test (modules/alb)            Success! 35 passed, 0 failed.
==> terraform test (modules/app-iam)        Success! 30 passed, 0 failed.   (19 dev + 11 QA)
==> terraform test (modules/network)        Success! 44 passed, 0 failed.
==> terraform test (modules/release)        Success! 24 passed, 0 failed.   (11 + 5 QA + 8 R7-02)
==> terraform test (modules/secure-bucket)  Success! 23 passed, 0 failed.
==> terraform test (modules/security)       Success! 18 passed, 0 failed.
==> terraform test (envs/dev)               Success! 14 passed, 0 failed.
==> checkov
File association not found for extension .py
Passed checks: 94, Failed checks: 0, Skipped checks: 18
==> node --test (app)
ℹ tests 55
ℹ pass 55
ℹ fail 0

================ Summary ================
PASS  terraform fmt -check -recursive
PASS  terraform init (bootstrap)
PASS  terraform validate (bootstrap)
PASS  terraform test (bootstrap)
PASS  terraform init (modules/alb)
PASS  terraform validate (modules/alb)
PASS  terraform test (modules/alb)
PASS  terraform init (modules/app-iam)
PASS  terraform validate (modules/app-iam)
PASS  terraform test (modules/app-iam)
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

A run on the dev's commit alone, before the QA files, was started in the background; its output was not captured, so only the run above is evidence. The QA files add tests only, so the dev's counts are the ones above minus the QA tests: `modules/app-iam` 19, `node --test` 49, everything else unchanged.

### 2.2 Policy checks

From the plan of `module.app_iam` (2.3, run `qa_plan_app_iam_only`):

```text
+ assume_role_policy = jsonencode({ Statement = [{ Action = "sts:AssumeRole", Effect = "Allow",
      Principal = { Service = "ec2.amazonaws.com" }, Sid = "AllowEc2ToAssumeRole" }], Version = "2012-10-17" })
+ name = "devop2-dev-app"
+ policy = jsonencode({ Statement = [{ Action = "s3:GetObject", Effect = "Allow",
      Resource = "arn:aws:s3:::devop2-artifacts-abc123/app/dev/*", Sid = "ReadAppReleasesOfThisEnvironment" }], Version = "2012-10-17" })
+ policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
# aws_iam_instance_profile.this: name = "devop2-dev-app", role = "devop2-dev-app"
Plan: 4 to add, 0 to change, 0 to destroy.
```

- Wildcards: the trust action, the principal and the inline action hold no `*`; the resource holds one, as its last character (runs `no_wildcards`, QA `dev_prefix_ends_with_a_slash`, `prod_resource_has_one_trailing_wildcard`). The managed policy `AmazonSSMManagedInstanceCore` itself uses `Resource = "*"`; that is AWS's policy and the backlog's choice.
- dev and prod: with `environment = "prod"` the resource is `arn:aws:s3:::devop2-artifacts-abc123/app/prod/*` (run `prod_prefix`). The dev resource without its `*` is `.../app/dev/`, ending with a slash, so it cannot match `app/devx/` or `app/prod/` (QA run `dev_prefix_ends_with_a_slash`).
- Name limits: IAM role names have at most 64 characters ([IAM API, CreateRole, RoleName](https://docs.aws.amazon.com/IAM/latest/APIReference/API_CreateRole.html)); instance profile names at most 128 ([IAM API, CreateInstanceProfile](https://docs.aws.amazon.com/IAM/latest/APIReference/API_CreateInstanceProfile.html)). `name_prefix` is limited to 60 characters, so both names are at most 64 (runs `accepts_name_prefix_of_60_characters`, `rejects_name_prefix_of_61_characters`, QA `longest_prefix_fits_the_instance_profile`). `devop2-dev-app` and `devop2-prod-app` are 14 and 15 characters.

### 2.3 Plan sizes

Scratch test files in Git-ignored `build/` folders, run with `terraform test -test-directory=tests/build -verbose -no-color` (mock AWS provider; `override_data` for the SSM parameter):

`envs/dev/tests/build/qa_tmp_task08_plan.tftest.hcl`:

```text
run "qa_full_plan_from_empty_state" (command = plan, no target)
Plan: 34 to add, 0 to change, 0 to destroy.
Changes to Outputs:
  + app_instance_profile_name = "devop2-dev-app"
  + app_role_name             = "devop2-dev-app"
  + app_version               = "1e359c14033f"
  + artifact_key              = "app/dev/app-1e359c14033f.zip"

run "qa_plan_app_iam_only" (target = [module.app_iam])
Plan: 4 to add, 0 to change, 0 to destroy.
```

`envs/dev/tests/build/qa_tmp_task08_state.tftest.hcl`:

```text
run "qa_task7_resources" (command = apply, target = [module.network, module.security, module.alb, module.release])
run "qa_plan_on_task7_resources" (command = plan)
  4 resources of module.app_iam will be created
Plan: 4 to add, 0 to change, 0 to destroy.
```

That state holds the Task 7 resources with the new key `app/dev/app-1e359c14033f.zip`. The PO's state from the Task 7 branch holds the old key `app/dev/app-6ec71de93b7b.zip`. The mock cannot show what happens to that object: `modules/release/tests/build/qa_tmp_task08_key_change.tftest.hcl` (apply `app_a`, then plan `app_c`) printed `~ update in-place`, `Plan: 0 to add, 1 to change, 0 to destroy.`, because a mock provider does not know which attributes force a new resource. In the real provider, `key` of `aws_s3_object` has `ForceNew: true` ([`internal/service/s3/object.go` at v6.75.0](https://github.com/hashicorp/terraform-provider-aws/blob/v6.75.0/internal/service/s3/object.go)), so a key change is a replacement, and `create_before_destroy` makes it "create then destroy". So on the Task 7 state the real plan is `Plan: 5 to add, 0 to change, 1 to destroy.`, as the learning note says. This second line is derived from the provider source, not measured (R8-02).

### 2.4 KMS: is `kms:Decrypt` needed with `aws/s3`?

Sources read on 2026-12-22:

- [AWS KMS Developer Guide, AWS KMS condition keys](https://docs.aws.amazon.com/kms/latest/developerguide/conditions-kms.html): section `kms:CallerAccount` shows the statement of the AWS managed key for EBS: `Principal {"AWS": "*"}`, `Action` including `kms:Decrypt`, conditions `kms:CallerAccount = <account>` and `kms:ViaService = ec2.<region>.amazonaws.com`. Section `kms:ViaService`: "All AWS managed keys use a `kms:ViaService` condition key in their key policy document", which allows the key only for requests from the service that created it.
- [AWS KMS Developer Guide, AWS KMS keys](https://docs.aws.amazon.com/kms/latest/developerguide/concepts.html): an AWS managed key "can only be used in the context of the AWS service you're operating in and it can only be used by principals within the account that the key exists"; its key policy is controlled by the service and viewable, not changeable.
- [Amazon S3 User Guide, UsingKMSEncryption](https://docs.aws.amazon.com/AmazonS3/latest/userguide/UsingKMSEncryption.html), "Permissions": "To download an object encrypted with an AWS KMS key, you need `kms:Decrypt` permissions for the key."

Conclusion: the dev's reasoning is consistent with the docs. In KMS a key policy that allows a principal is enough on its own, and the `aws/s3` statement allows every principal of the account through S3, so the role has `kms:Decrypt` through the key policy, which also satisfies the S3 sentence. The KMS guide shows the EBS key policy, not the `aws/s3` one; the `aws/s3` policy can be read with `aws kms get-key-policy` (read-only, needs credentials). The comment at `modules/app-iam/main.tf:63-68` and the README say this is unproven until the Task 9 download; that is the right status (R8-01).

### 2.5 Internal references in tracked files

`git diff --name-only "-GD-[0-9][0-9]" 4b825dc642cb6eb9a060e54bf8d69288fbee4904 HEAD` (every tracked file at HEAD against the empty tree):

```text
docs/learning/task-02.md
docs/learning/task-06.md
docs/qa/review-task-04.md
docs/qa/review-task-05.md
docs/qa/review-task-06.md
docs/qa/review-task-07.md
docs/team.md
```

All in the allowed folders. A second search for `[Dd]ecision [0-9]+|plan\.md|handoff\.md` lists only files under `.kiro/`, `agent-kit/`, `AGENTS.md`, `.gitignore`, `docs/learning/task-01.md`, `docs/qa/`, `docs/tasks.md` and `docs/team.md`, none of them changed in this diff. R7-03 is closed.

### 2.6 Node.js 24 APIs in the fixes

| API | Where | Available since |
|---|---|---|
| `server.closeAllConnections()` | `app/src/stop.js:38` | v18.2.0 ([Node.js 24 `http` docs](https://nodejs.org/docs/latest-v24.x/api/http.html#servercloseallconnections), read 2026-12-22) |
| `Timeout.unref()`, `Timeout.hasRef()` | `app/src/stop.js:43`; `app/test/stop.test.js` | v0.9.1 / v11.0.0 |
| `req.destroy(err)` | `app/src/imds.js:44` | v0.x (unchanged from Task 7) |

## 3. Acceptance criteria

| AC | Source | Criterion | Result | Evidence |
|---|---|---|---|---|
| AC-1 | Backlog AC 1; issue 1 | Trust policy: one statement, Allow, `sts:AssumeRole`, principal `{"Service": "ec2.amazonaws.com"}`, no other principal | Pass | `modules/app-iam/tests/app_iam.tftest.hcl:18`, run `role_name_and_trust_policy` (also the exact key list, so no `Condition`, `NotPrincipal`); `no_wildcards`. QA: `prod_resource_has_one_trailing_wildcard` checks the principal for prod |
| AC-2 | Backlog AC 2; issue 2 | Exactly one managed policy, `arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore` | Pass | Run `ssm_managed_policy` (ARN and role). "Exactly one" by reading: `main.tf` has one `aws_iam_role_policy_attachment` and no `managed_policy_arns`; the console check covers policies attached by hand |
| AC-3 | Backlog AC 3; issue 3 | Inline policy: one statement, Allow, single action `s3:GetObject`, single resource `.../app/dev/*`; `prod` gives `app/prod/*` | Pass | Runs `artifacts_inline_policy_dev`, `prod_prefix`, `no_wildcards`. QA: `dev_prefix_ends_with_a_slash`, `prod_resource_has_one_trailing_wildcard` |
| AC-4 | Backlog AC 4 | No boundary by default; the given ARN when set | Pass | Runs `no_permissions_boundary_by_default`, `permissions_boundary_when_set`. QA: `accepts_boundary_in_another_partition`, `rejects_boundary_with_short_account_id` |
| AC-5 | Backlog AC 5 | Role and instance profile `devop2-dev-app`; the profile uses the role | Pass | Runs `role_name_and_trust_policy`, `instance_profile`, `outputs` (`command = apply`) |
| AC-6 | Backlog AC 6 | An environment other than `dev` or `prod` fails validation | Pass | Run `rejects_unknown_environment` (`staging`). QA: `rejects_environment_with_capital_letter`, `rejects_empty_environment` |
| AC-7 | Backlog AC 7 | `envs/dev`: outputs `app_role_name`, `app_instance_profile_name` are `devop2-dev-app` | Pass | `envs/dev/tests/app_iam_wiring.tftest.hcl:29`, run `dev_app_iam`; `root_passes_environment_to_app_iam_module` shows the root passes `environment` and the prefix |
| AC-8 | Backlog AC 8; issue 4 | Simulation: `allowed` for `app/dev/`, `implicitDeny` for `app/prod/`, read from `ResourceSpecificResults` | Manual, for the PO | Section 8. Supporting: the resource string (AC-3) |
| AC-9 | Backlog AC 9 | Simulation: `implicitDeny` for `s3:PutObject` under `app/dev/` | Manual, for the PO | Section 8. Supporting: the single action (AC-3) |
| AC-10 | Backlog AC 10 | IAM console: trusted entity, managed policy, inline policy, no boundary | Manual, for the PO | Section 8 |
| AC-11 | Backlog AC 11 | Checkov reports no failed check | Pass | 2.1: 94 passed, 0 failed, 18 skipped |

## 4. Scope and the Task 7 fixes

### 4.1 Task 8 scope

| # | Requirement | Source | Result | Evidence |
|---|---|---|---|---|
| S-01 | Inputs `name_prefix`, `environment` (validated), `artifacts_bucket_name`, `permissions_boundary_arn` (default `null`) | Backlog | Pass | `modules/app-iam/variables.tf:1-49`; every variable validated |
| S-02 | Role name `<name_prefix>-app`, trust policy with `jsonencode()`, `permissions_boundary = var.permissions_boundary_arn` | Backlog | Pass | `main.tf:21-46` |
| S-03 | `aws_iam_role_policy_attachment.ssm` with the AWS managed policy | Backlog | Pass | `main.tf:51-54`; ARN built from `data.aws_partition` (run `arns_follow_the_partition`) |
| S-04 | Inline `aws_iam_role_policy.artifacts`, no `s3:ListBucket` | Backlog | Pass | `main.tf:69-84` |
| S-05 | `aws_iam_instance_profile.this` | Backlog | Pass | `main.tf:86-93` |
| S-06 | Outputs `role_name`, `role_arn`, `instance_profile_name`, `instance_profile_arn` | Backlog | Pass | `outputs.tf`; extra `artifacts_read_arn` for root tests |
| S-07 | `envs/dev`: `module "app_iam"` with the SSM parameter's `insecure_value`; outputs; no ARN output | Backlog | Pass | `envs/dev/main.tf:57-66`, `outputs.tf:61-69` |
| S-08 | Module files and README | Conventions | Pass, see R8-04 | `versions.tf` (`>= 1.11`, `>= 6.0, < 7.0`); README with inputs, outputs, example, cost, Checkov |
| S-09 | Learning note topics | Backlog | Pass | `docs/learning/task-08.md`, "Khái niệm chính" (role, trust and permissions policy, instance profile, IMDS credentials, least privilege, simulator) |

### 4.2 R7 findings

| ID | Status | Evidence |
|---|---|---|
| R7-01 | Fixed | `app/src/imds.js:34-61`: a `tooLong` flag makes `end` return without resolving, and an empty body rejects. Tests `a metadata answer longer than 1024 bytes is refused`, `an answer of exactly 1024 bytes is accepted`, `an empty metadata answer gives "unknown"` (`app/test/imds.test.js`), the test QA proposed in `docs/qa/review-task-07.md` 5.3. QA: 1025 bytes, two chunks of 600 bytes, an oversized token and an empty token (5.2) |
| R7-02 | Fixed | `modules/release/variables.tf` (`excludes`, default `test/**`, `node_modules/**`, `**/.*`, `**/.*/**`, `**/*.log`), `main.tf:10-19`, `:39-55`: one list of excluded files from `fileset()`, passed as exact paths to `archive_file`, with a precondition against glob characters. `release_excludes.tftest.hcl`, run `default_excludes_leave_out_local_files`: `app_h` (with `node_modules/`, `.npmrc`, `.cache/`, `src/.eslintrc.json`, `src/.tmp/`, `debug.log`, `src/logs/app.log`) gives the version and the zip SHA-256 of `app_a`; `zip_excludes_are_the_excluded_files` shows the zip filter is the excluded file list. The QA file `release_edge_cases.tftest.hcl` now asserts `["server.js", "src/test/keep.js"]` for `app_d` and equal version and zip for `app_e`; that matches the new rule. See R8-03 |
| R7-03 | Fixed | 2.5 |
| R7-04 | Closed | `modules/release/README.md`, Outputs: reason for the name `artifact_version` |
| R7-05 | Fixed | Release README lists `release_edge_cases.tftest.hcl`; `docs/learning/task-07.md` counts updated |
| R7-06 | Fixed | `app/src/stop.js`: fallback timer at `SHUTDOWN_TIMEOUT_MS + 5000` (15 s), `unref()`, `closeAllConnections()`, one exit through `exitOnce`. `app/server.js:23-24` uses it for SIGTERM and SIGINT. Tests in `app/test/stop.test.js` (5), including a real server with a request that never ends. QA: fallback first then shutdown, and a forced shutdown (5.2) |
| R7-07 | Open (TL) | Scratch files from earlier reviews are still in the `build/` folders; see R8-05 |

## 5. Test design and edge cases

### 5.1 Gaps in the dev's tests, closed by QA

| Gap | Why the dev's tests miss it | QA test |
|---|---|---|
| prod resource shape | `prod_prefix` compares the resource string only; `no_wildcards` runs for dev | `prod_resource_has_one_trailing_wildcard` |
| Trailing slash of the prefix | An `app/dev*` resource would match `app/devx/`; only the full string comparison catches it | `dev_prefix_ends_with_a_slash` |
| Instance profile name limit | Only the role name length is tested | `longest_prefix_fits_the_instance_profile` |
| Case and empty environment; bucket name forms | Only `staging`, `*` and a path | `rejects_environment_with_capital_letter`, `rejects_empty_environment`, `rejects_bucket_name_with_capital_letters`, `rejects_bucket_arn_instead_of_name`, `rejects_bucket_name_of_two_characters`, `rejects_bucket_name_ending_with_hyphen` |
| Boundary in another partition; malformed account ID | Only the commercial partition and a role ARN | `accepts_boundary_in_another_partition`, `rejects_boundary_with_short_account_id` |
| Size limit across chunks and at 1025 bytes | The dev's test sends 4096 bytes in one write | `an answer of 1025 bytes ...`, `an answer that goes over the limit only across two chunks ...` |
| Limit and empty check on the token | Only metadata values are tested | `a token longer than the limit ...`, `an empty token ...` (both check that no metadata request is sent) |
| Fallback fires, then the shutdown ends | The dev's tests have a shutdown that ends first or never | `stop exits once when the shutdown ends after the fallback has fired` |
| Shutdown resolves with `forced: true` | Not tested with `stopApp` | `stop exits with code 0 when the shutdown itself was forced, and the fallback stays off` |

### 5.2 Committed QA tests

- `modules/app-iam/tests/app_iam_edge_cases.tftest.hcl` (new, 11 runs, `command = plan`, `mock_provider "aws"` with `partition = "aws"`): the runs in 5.1.
- `app/test/qa-task08-edge-cases.test.js` (new, 6 tests; servers on `127.0.0.1` port 0; `stopApp` gets a fake `exit`, so the test process never exits): the tests in 5.1.

All 17 pass on the current code; none needed a code change.

### 5.3 Claims checked in the learning note, README and evidence

| Claim | Where | Result | Evidence |
|---|---|---|---|
| `Plan: 34 to add` from an empty state | `task-08.md`, step 1 | Confirmed | 2.3 |
| `4 to add` for `module.app_iam`; data source not counted | step 1 | Confirmed | 2.3 |
| `Plan: 5 to add, 0 to change, 1 to destroy.` on the Task 7 state | step 1 | Confirmed by the provider source, not measurable with the mock | 2.3, R8-02 |
| Version `1e359c14033f`, key `app/dev/app-1e359c14033f.zip` | Task 7 fixes paragraph; step 1 | Confirmed | 2.3 (assert `output.app_version == "1e359c14033f"`) |
| `Destroy complete! Resources: 34 destroyed.` | step 4 | Consistent with 34 resources | 2.3 (not run against AWS) |
| 19 runs in `app_iam.tftest.hcl`; 8 new release runs; 3 new IMDS tests; 5 new stop tests | file table, fixes list | Confirmed | 2.1 |
| Checkov 94 / 0 / 18 at the root, no new skip | "Checkov" paragraph | Confirmed | 2.1 |
| Without `s3:ListBucket`, a missing key gives 403 | README; learning note | Matches the S3 GetObject reference (cited by the dev; QA did not reread it) | |
| No `kms:Decrypt` needed | README; `main.tf:63-68`; learning note | Consistent with the KMS guide; unproven until Task 9 | 2.4, R8-01 |
| Simulator top-level `EvalDecision` is the most restrictive; per-resource result in `ResourceSpecificResults` | learning note step 3; evidence | Matches the backlog and the CLI reference link | |
| "Thử phá" mutations each fail a test | learning note | Not re-run (needs edits outside `tests/`). By reading: `.../app/*` fails the resource equality in `artifacts_inline_policy_dev` and the `endswith` in `no_wildcards`; a list principal fails the map equality; a fixed `null` boundary fails `permissions_boundary_when_set` | |

## 6. Findings

No blocker, major or minor finding.

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R8-01 | info | `modules/app-iam/main.tf:63-68`; `modules/app-iam/README.md` ("No `kms:Decrypt`") | The reasoning matches the AWS KMS Developer Guide (2.4), but the guide shows the EBS key policy, not the `aws/s3` one, and the S3 guide says a download needs `kms:Decrypt` on the key. The code and the docs already call it unproven. | Task 9: after the first download, record the result. Optional for the PO: `aws kms get-key-policy --key-id alias/aws/s3 --policy-name default --region ap-southeast-1` (read-only) shows the statement with `kms:ViaService = s3.ap-southeast-1.amazonaws.com`; do not paste the account ID it contains. |
| R8-02 | info | `docs/learning/task-08.md`, step 1, second table row | `5 to add, 0 to change, 1 to destroy` cannot be measured with the mock: a mock plan shows a key change as `update in-place` (2.3). The provider source gives `ForceNew: true` for `key`, so the real plan replaces the object. The note says the number is derived; that is accurate. | No change. If the PO sees `1 to change` instead, that is a sign of a different provider version. |
| R8-03 | info | `modules/release/variables.tf` (`excludes` default); `modules/release/README.md`, "Which files are released" | Files that the default list does not match still count: a `package-lock.json` written by `npm install`, a nested `src/node_modules/`, `Thumbs.db`, editor backups such as `server.js~`. The README and the learning note say to check `git status app` before the plan, so the risk is documented. | No change now. If a lock file ever appears, add `package-lock.json` to the defaults or commit it. |
| R8-04 | info | `modules/app-iam/README.md`, "Tests"; `docs/learning/task-08.md` (test counts) | The README lists only `app_iam.tftest.hcl`, not the QA file `app_iam_edge_cases.tftest.hcl`, and the counts in the learning note do not include the QA tests (`modules/app-iam` 30, `node --test` 55). The tester may not edit these files. | Dev, at Task 9: one README line for the QA file, and the new counts (or "`fail 0`") where the note quotes them. |
| R8-05 | info | Git-ignored, untracked scratch files | `envs/dev/tests/build/qa_tmp_task08_plan.tftest.hcl`, `qa_tmp_task08_state.tftest.hcl`, `qa_tmp_task08_plan.out.txt`, `qa_tmp_task08_state.out.txt`; `modules/release/tests/build/qa_tmp_task08_key_change.tftest.hcl`; plus the scratch files of R6-07 and R7-07 and the zips the tests write. `terraform test` in the root folders does not read `tests/build/`, so `check.ps1` passes with them. The tester has no delete command. | TL: delete the `build/` folders under `bootstrap/tests/`, `envs/dev/tests/`, `modules/alb/tests/` and `modules/release/tests/`. |
| R8-06 | info | `modules/app-iam/variables.tf:45-48` | The boundary ARN rule accepts any characters after `policy/`, so `arn:aws:iam::111122223333:policy/*` passes validation. IAM rejects such an ARN when the role is created, so nothing insecure reaches AWS. | No change needed. |
| R8-07 | info | `app/server.js:23-24` | `process.once` means a second SIGTERM or SIGINT during the stop gets the default Node.js handler and ends the process at once (for example Ctrl+C twice). systemd sends one SIGTERM per stop, so the fallback path is what matters on an instance. | No change needed. |

## 7. Not checked, and why

- Anything that needs AWS: the apply, the IAM console, the policy simulation, the `aws/s3` key policy and the teardown. No credentials, and the tester may not call AWS. They are in the PO checklist.
- The plan on a state from the Task 7 branch: the mock cannot reproduce a forced replacement (2.3).
- The dev's code mutations: they need edits outside `tests/`. Checked by reading (5.3).
- The app on Node.js 24 itself: only Node 26 is installed. API check by reading (2.6); CI runs Node 24.
- The pre-QA run of `check.ps1` on the dev's commit alone: started in the background, output not captured (2.1).

## 8. Manual checks for the PO after the deployment

These follow `docs/evidence/task-08.md` and `docs/learning/task-08.md`, steps 1 to 5. Every `aws` command here only reads. Do not paste the account ID: `aws sts get-caller-identity`, `$roleArn`, the instance profile ARN and the key policy of `aws/s3` contain it.

Local checks:

- [ ] `scripts/check.ps1` (no `-Skip*`): the Summary has PASS lines for `terraform test (modules/app-iam)`, `terraform test (envs/dev)`, `checkov` and `node --test (app)`.
- [ ] `git status app` prints nothing before the plan (R8-03).

dev, in `envs/dev`:

- [ ] `aws sts get-caller-identity`: `Arn` ends with `user/devop2-admin`.
- [ ] `terraform init -backend-config=backend.hcl` prints `Terraform has been successfully initialized!` (needed: new module).
- [ ] `terraform plan -out=tfplan` prints `Plan: 34 to add, 0 to change, 0 to destroy.` (empty state) or `Plan: 5 to add, 0 to change, 1 to destroy.` (the 30 Task 7 resources exist; the 1 destroy is the old zip `app/dev/app-6ec71de93b7b.zip`, replaced by `app/dev/app-1e359c14033f.zip`). Any other number: stop and send the plan to the team.
- [ ] In the plan: `module.app_iam.aws_iam_role.this` with `name = "devop2-dev-app"`, one trust statement (`Allow`, `sts:AssumeRole`, `Service = "ec2.amazonaws.com"`), no `permissions_boundary` line; `aws_iam_role_policy_attachment.ssm` with `policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"`; `aws_iam_role_policy.artifacts` with `name = "read-app-releases"`, `Action = "s3:GetObject"`, `Resource = "arn:aws:s3:::devop2-artifacts-<hex>/app/dev/*"`; `aws_iam_instance_profile.this` with `name` and `role` `devop2-dev-app`.
- [ ] After the deployment from `tfplan`: `terraform output app_role_name` and `terraform output app_instance_profile_name` both print `"devop2-dev-app"`.
- [ ] A second `terraform plan` prints `No changes.`

IAM console, **Roles**, `devop2-dev-app` (the same list as the evidence file):

- [ ] **Trust relationships**: one statement, principal `ec2.amazonaws.com`, action `sts:AssumeRole`, no condition.
- [ ] **Permissions**: `AmazonSSMManagedInstanceCore` (AWS managed) and the inline policy `read-app-releases`, nothing else.
- [ ] The inline policy allows only `s3:GetObject` on `arn:aws:s3:::devop2-artifacts-<hex>/app/dev/*`.
- [ ] **Permissions boundary**: not set.
- [ ] The summary shows the instance profile `devop2-dev-app` (mask the account ID in a screenshot).
- [ ] **Tags**: `Project = devop2`, `Environment = dev`, `ManagedBy = terraform`, `Name = devop2-dev-app`.

Policy simulation (read-only, no charge). Run the commands from `docs/evidence/task-08.md`; they set `$roleArn` and `$bucket`, then:

```powershell
aws iam simulate-principal-policy --policy-source-arn $roleArn --action-names s3:GetObject --resource-arns "arn:aws:s3:::$bucket/app/dev/app-test.zip" "arn:aws:s3:::$bucket/app/prod/app-test.zip" --query "EvaluationResults[].ResourceSpecificResults[].[EvalResourceName,EvalResourceDecision]" --output table
aws iam simulate-principal-policy --policy-source-arn $roleArn --action-names s3:PutObject --resource-arns "arn:aws:s3:::$bucket/app/dev/app-test.zip" --query "EvaluationResults[].ResourceSpecificResults[].[EvalResourceName,EvalResourceDecision]" --output table
```

- [ ] `s3:GetObject`, `.../app/dev/app-test.zip`: `allowed` (from `ResourceSpecificResults`).
- [ ] `s3:GetObject`, `.../app/prod/app-test.zip`: `implicitDeny`.
- [ ] `s3:PutObject`, `.../app/dev/app-test.zip`: `implicitDeny`.
- [ ] Do not read the result from the top-level `EvalDecision`: for the first command it is `implicitDeny`, the most restrictive result over both resources.
- [ ] Optional, from the learning note exercise: `s3:GetObject` on `.../app/devx/app-test.zip` gives `implicitDeny`.
- [ ] Paste only the two tables, not `$roleArn` or the full command line.

Optional (R8-01): `aws kms get-key-policy --key-id alias/aws/s3 --policy-name default --region ap-southeast-1 --output text` shows a statement with `kms:Decrypt`, `kms:CallerAccount` and `kms:ViaService = s3.ap-southeast-1.amazonaws.com`. The output contains the account ID; do not paste it unmasked. If the key does not exist yet, S3 creates it with the first SSE-KMS object.

Teardown at the end of the session:

- [ ] The teardown command in `envs/dev` prints `Destroy complete! Resources: 34 destroyed.`
- [ ] IAM console: no role `devop2-dev-app`. EC2 console: no `devop2-dev-alb`. VPC console: no NAT gateway in the Available state; no Elastic IP with the tag `Project = devop2`.

Pull request:

- [ ] Job `checks` is green on Ubuntu (runs the app tests on Node.js 24); the description has `Closes #<issue of Task 8>`.
