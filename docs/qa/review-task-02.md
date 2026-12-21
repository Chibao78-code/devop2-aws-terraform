# QA review: Task 2 snapshot (modules/secure-bucket and bootstrap)

| Item | Value |
|---|---|
| Reviewer | QA engineer (Tester 1) |
| Review window | 2026-12-17, from 14:48 (local machine time, UTC+07:00) |
| Scope | `modules/secure-bucket/` and `bootstrap/` |
| Reviewed against | `docs/plan.md` Task 2, including every "[Bản 2]" item; plan section 2 (constraints); `docs/conventions.md` |
| Code status | Work in progress. When the review started, no item in `docs/tasks.md` was ticked, so the dev team had not declared Task 2 done. |

The dev team kept editing files during this review. Section 1 lists the version of each file that the findings refer to. If a file's last-modified time is newer than the one listed, re-check the finding before acting on it.

Severity scale:

- **blocker**: wrong or insecure behavior, or a broken quality gate. Fix before the Task 2 pull request merges or before anything is applied.
- **major**: a requirement from the plan or the conventions is missing or unproven. Fix before Task 2 is marked done.
- **minor**: a gap in tests or documentation with low risk. Fix in Task 2 if it is cheap.
- **info**: an observation or a question for the user. No change required.

## Summary

- No blocker found. The code matches plan Task 2 on every functional point: versioning, SSE-KMS with the AWS managed key and S3 Bucket Keys, all four public access block flags, `BucketOwnerEnforced`, a TLS-only bucket policy written with `jsonencode`, lifecycle rules, `prevent_destroy`, a random suffix, and a monthly 20 USD cost budget with ACTUAL 80% and FORECASTED 100% notifications, credits excluded, and the email taken only from `TF_VAR_budget_email`.
- `terraform fmt -check` passes in both folders. Checkov reports 0 failed checks and 3 skipped checks, and the 3 skips match the inline comments and ADR 0007.
- The `windows_amd64` hashes in `bootstrap/.terraform.lock.hcl` match the provider packages on disk. The second hash per provider is consistent with `linux_amd64`, but I cannot prove that offline.
- Open items: the `prevent_destroy` cleanup risk in `terraform test` is unverified (R2-01); the tests miss several mutations (R2-03 to R2-07); the budget name breaks the naming convention (R2-02); the backend's `encrypt = true` may store state with SSE-S3 instead of the bucket's SSE-KMS default (R2-08, verify after migration).

## 1. Files reviewed

All reviewed files are UTF-8 without BOM, use LF only (no CR byte), end with a newline and contain only ASCII characters. I checked this by reading the bytes of each file.

| File | Lines | Last modified when reviewed |
|---|---|---|
| `modules/secure-bucket/main.tf` | 97 | 2026-12-17 14:34:43 |
| `modules/secure-bucket/variables.tf` | 25 | 2026-12-17 14:34:10 |
| `modules/secure-bucket/outputs.tf` | 11 | 2026-12-17 14:34:43 |
| `modules/secure-bucket/versions.tf` | 10 | 2026-12-17 13:51:19 |
| `modules/secure-bucket/README.md` | 58 | 2026-12-17 14:35:12 |
| `modules/secure-bucket/tests/secure_bucket.tftest.hcl` | 89 | 2026-12-17 14:34:19 |
| `modules/secure-bucket/.terraform.lock.hcl` (local only, ignored by `.gitignore` line 19) | 26 | 2026-12-17 14:26:10 |
| `bootstrap/terraform.tf` | 27 | 2026-12-17 14:36:55, re-read at 14:55:56 version |
| `bootstrap/providers.tf` | 13 | 2026-12-17 14:36:57 |
| `bootstrap/main.tf` | 43 | 2026-12-17 14:44:03 |
| `bootstrap/variables.tf` | 32 | 2026-12-17 14:36:59 |
| `bootstrap/outputs.tf` | 4 | 2026-12-17 14:44:03 |
| `bootstrap/terraform.tfvars` | 7 | 2026-12-17 14:37:00 |
| `bootstrap/tests/bootstrap.tftest.hcl` | 80 | 2026-12-17 14:35:18 |
| `bootstrap/.terraform.lock.hcl` | 49 | 2026-12-17 14:41:21 |

Related Task 2 files read for cross-checks (not reviewed line by line):

| File | Last modified when read |
|---|---|
| `.checkov.yaml` | 2026-12-16 16:55:39, re-read at 2026-12-17 14:52:39 version |
| `.gitignore` | 2026-12-17 13:14:43 |
| `docs/adr/0002-s3-state-backend-with-native-locking.md` | 2026-12-17 14:52:24 |
| `docs/adr/0007-checkov-exceptions.md` | 2026-12-17 14:52:31 |
| `docs/runbook.md` | 2026-12-16 16:56:32, re-read at 2026-12-17 14:52:49 version |

## 2. Read-only checks

### terraform fmt

```text
PS C:\Devops\Devop2> terraform version
Terraform v1.17.3
on windows_amd64

PS C:\Devops\Devop2> terraform fmt -check -diff -recursive C:\Devops\Devop2\modules\secure-bucket
(no output, exit code 0)

PS C:\Devops\Devop2> terraform fmt -check -diff -recursive C:\Devops\Devop2\bootstrap
(no output, exit code 0)
```

### Checkov 3.4.15

```text
PS C:\Devops\Devop2> checkov -d modules/secure-bucket --framework terraform --compact --quiet
File association not found for extension .py
terraform scan results:

Passed checks: 15, Failed checks: 0, Skipped checks: 3

(exit code 0)

PS C:\Devops\Devop2> checkov -d bootstrap --framework terraform --compact --quiet
File association not found for extension .py
terraform scan results:

Passed checks: 16, Failed checks: 0, Skipped checks: 3

(exit code 0)
```

- The "File association not found for extension .py" line is the known harmless message from the Windows launcher.
- `--quiet` prints only failed checks, so the output does not name the skipped checks. Bootstrap has no skip comment of its own, so its 3 skips come from the local module call: Checkov follows `source = "../modules/secure-bucket"`. The inline comments name them as `CKV_AWS_18`, `CKV_AWS_144` and `CKV2_AWS_62`.
- Bootstrap passes one check more than the module (16 against 15). The quiet output does not show which one.

### Lock file hashes

I recomputed the `h1:` hash of the provider packages that `terraform init` had already unpacked under `bootstrap/.terraform/providers/`. The method only reads files: SHA-256 of each file in the package directory, then the Go `dirhash` "h1" summary that Terraform uses.

| Provider | Platform | Computed hash | In `bootstrap/.terraform.lock.hcl` |
|---|---|---|---|
| `hashicorp/aws` 6.75.0 | windows_amd64 | `h1:7+ATPslDokcZiYHJo2aRjb0y3TVIU0isGXuPGhIEUXg=` | Yes, line 9 |
| `hashicorp/random` 3.9.1 | windows_amd64 | `h1:7uiStw0Rl9KOdX5UNMG/sp9nyadoD4LZekQTiYlYPhE=` | Yes, line 33 |

Each provider block has exactly one more `h1:` entry (lines 8 and 34). That fits a lock made with `terraform providers lock -platform=windows_amd64 -platform=linux_amd64`. Proving that the second entry is `linux_amd64` needs the Linux package, which I could not download in this round.

## 3. Checklist: modules/secure-bucket

| # | Requirement | Source | Result | Evidence |
|---|---|---|---|---|
| M-01 | Files: `main.tf`, `variables.tf`, `outputs.tf`, `versions.tf`, `README.md`, `tests/*.tftest.hcl` | conventions, "Module layout" | Pass | all present |
| M-02 | `required_version = ">= 1.11"`; `aws = ">= 6.0, < 7.0"` | plan section 2 | Pass | `versions.tf:2`, `versions.tf:7` |
| M-03 | Every variable has `type` and `description` | conventions | Pass | `variables.tf:2-3`, `variables.tf:17-18` |
| M-04 | `name` is validated against the S3 naming rules | plan Task 2 | Pass, see R2-06 and R2-09 | `variables.tf:5-13`: 3-63 characters, lowercase letters, digits and hyphens, letter or digit at both ends, reserved prefixes and suffixes rejected. Periods are rejected on purpose (described in `variables.tf:3`). |
| M-05 | `noncurrent_version_expiration_days`: number, default 90 | plan Task 2 | Pass | `variables.tf:16-25`, plus a validation `>= 1` |
| M-06 | Outputs `id` and `arn`, each with a description | plan Task 2; conventions | Pass | `outputs.tf:1-11`. `id` returns `aws_s3_bucket.this.bucket`, which equals the ID in AWS and stays known under the mock provider. |
| M-07 | Resource labels are `this` | conventions, "Naming" | Pass | `main.tf:1, 12, 20, 32, 41, 49, 76` |
| M-08 | `lifecycle { prevent_destroy = true }` on the bucket | plan Task 2 | Pass | `main.tf:7-9` |
| M-09 | Versioning `Enabled` | plan Task 2 | Pass | `main.tf:15-17` |
| M-10 | `sse_algorithm = "aws:kms"`, no `kms_master_key_id`, `bucket_key_enabled = true` | plan Task 2 | Pass | `main.tf:23-29`; `bucket_key_enabled` sits in `rule`, which is where the provider expects it |
| M-11 | Public access block: all four flags true | plan Task 2 | Pass | `main.tf:35-38` |
| M-12 | Ownership controls `BucketOwnerEnforced` | plan Task 2 | Pass | `main.tf:45` |
| M-13 | Policy denies `s3:*` when `aws:SecureTransport = "false"`, written with `jsonencode` | plan Task 2; conventions, "Terraform rules" | Pass | `main.tf:51-70`: `Principal = "*"`, both the bucket ARN and `<arn>/*`. `depends_on` the public access block (`main.tf:73`). |
| M-14 | Lifecycle: expire noncurrent versions; abort incomplete multipart uploads after 7 days | plan Task 2 | Pass | `main.tf:79-93`; `filter {}` applies the rule to the whole bucket; `depends_on` versioning (`main.tf:96`) |
| M-15 | Checkov skips for access logging, cross-region replication and event notifications, each with an inline reason | plan Task 2; conventions | Pass | `main.tf:2-4`: `CKV_AWS_18`, `CKV_AWS_144`, `CKV2_AWS_62`, format `# checkov:skip=<ID>: <reason>` |
| M-16 | The same skips are listed in ADR 0007 | plan Task 2 "[Bản 2]" | Pass since 14:52 | ADR 0007 register lists all three with reason, compensating control and removal condition. It did not exist when the review started (see section 7). |
| M-17 | README: purpose, inputs, outputs, example | conventions | Pass | `README.md:1-45`; also documents deletion (`README.md:47-49`) and how to run the tests |
| M-18 | Tests use `mock_provider "aws"` and need no credentials | plan section 2; conventions | Pass (by reading) | `tests/secure_bucket.tftest.hcl:3`. Not executed in this round. |
| M-19 | Module lock file is not committed | conventions, "Terraform rules" | Pass | `.gitignore:19` ignores `modules/**/.terraform.lock.hcl` |

## 4. Checklist: bootstrap/

| # | Requirement | Source | Result | Evidence |
|---|---|---|---|---|
| B-01 | `required_version = "~> 1.17"` | plan section 2 | Pass | `terraform.tf:2` |
| B-02 | `aws ~> 6.0`, `random ~> 3.0` | plan section 2 | Pass | `terraform.tf:5-12` |
| B-03 | No backend for the first apply; backend `s3` ready with key `bootstrap/terraform.tfstate`, `use_lockfile = true`, `encrypt = true` | plan Task 2 | Pass, see R2-08 | `terraform.tf:15-26`, commented template with a placeholder bucket name |
| B-04 | `default_tags`: `Project`, `Environment = "bootstrap"`, `Owner`, `ManagedBy`, `Repository` | conventions, "Tags" | Pass | `providers.tf:4-12` |
| B-05 | `random_id.suffix` with `byte_length = 3` | plan Task 2 | Pass | `main.tf:5-7` |
| B-06 | `module "state_bucket"` named `devop2-tfstate-${random_id.suffix.hex}` | plan Task 2 | Pass | `main.tf:9-13` |
| B-07 | Budget: `COST`, `MONTHLY`, `limit_amount = var.monthly_budget_usd` (default `"20"`) | plan Task 2 | Pass | `main.tf:15-20`; `variables.tf:17-26` with a validation that the amount is a positive number |
| B-08 | Notifications ACTUAL 80% and FORECASTED 100% | plan Task 2 | Pass | `main.tf:28-42`, both `GREATER_THAN` and `PERCENTAGE` |
| B-09 | Email only from `TF_VAR_budget_email` | plan Task 2; conventions | Pass | `variables.tf:28-32`: no default, `sensitive = true`; no email in `terraform.tfvars` |
| B-10 | Credits excluded: `cost_types { include_credit = false }` | plan Task 2 "[Bản 2]" | Pass | `main.tf:24-26` |
| B-11 | `terraform.tfvars` has `owner` and `repository_url`, no email, no account ID | plan Task 2; conventions | Pass, see R2-10 and R2-11 | `terraform.tfvars:4`, `terraform.tfvars:7` |
| B-12 | Output `state_bucket_name` with a description | plan Task 2 | Pass | `outputs.tf:1-4` |
| B-13 | Lock file with hashes for `windows_amd64` and `linux_amd64` | plan Task 2; conventions | Pass for `windows_amd64` (verified); `linux_amd64` likely | section 2, "Lock file hashes" |
| B-14 | Tests: bucket prefix, limit 20, `MONTHLY`, exactly 2 notifications, `include_credit` false, fake email | plan Task 2 | Pass (by reading), see R2-07 | `tests/bootstrap.tftest.hcl:12-70`. Not executed in this round. |
| B-15 | AWS resource names follow `devop2-<env>-<component>` | conventions, "Naming" | Gap, R2-02 | `main.tf:16` |
| B-16 | Labels are snake_case nouns; variable names carry units | conventions | Pass | `suffix`, `state_bucket`, `monthly`, `monthly_budget_usd` |

## 5. Test coverage against the plan's acceptance criteria

| Plan criterion (Task 2, "Test") | Covered by | Result |
|---|---|---|
| Bucket name equals the input | `secure_bucket.tftest.hcl:12-15` | Covered |
| Versioning status `Enabled` | `secure_bucket.tftest.hcl:22-25` | Covered |
| All four public access block flags true | `secure_bucket.tftest.hcl:27-35` | Covered |
| `sse_algorithm == "aws:kms"` | `secure_bucket.tftest.hcl:37-40` | Covered; bucket key also covered (lines 42-45); key choice not covered (R2-05) |
| Policy has a Deny with `aws:SecureTransport = "false"` | `secure_bucket.tftest.hcl:52-58` | Covered; action, principal and resources not covered (R2-03) |
| `expect_failures` for a wrong bucket name | `secure_bucket.tftest.hcl:71-89` | Covered for 2 rules (R2-06) |
| Bucket name starts with `devop2-tfstate-` | `bootstrap.tftest.hcl:15-23` | Covered, also checks 6 hex characters |
| Budget `limit_amount` 20, `time_unit` MONTHLY | `bootstrap.tftest.hcl:30-43` | Covered |
| Exactly 2 notifications | `bootstrap.tftest.hcl:45-48` | Covered; thresholds and types covered (lines 50-64); operator and subscribers not covered (R2-07) |
| `include_credit` is false | `bootstrap.tftest.hcl:66-69` | Covered |
| `budget_email` set to a fake value in the test | `bootstrap.tftest.hcl:9` | Covered (reserved example domain) |
| Not in the plan's list, covered anyway | ownership controls, lifecycle days, `id` output, non-numeric budget rejected | Covered |
| Not testable with `terraform test` | `prevent_destroy`, `default_tags` (the mock provider does not merge them into `tags_all`) | Static review only; manual checks in `docs/qa/test-plan.md` |

## 6. Findings

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R2-01 | major (unverified risk) | `modules/secure-bucket/main.tf:7-9`; `modules/secure-bucket/tests/secure_bucket.tftest.hcl:10`; `bootstrap/tests/bootstrap.tftest.hcl:13` | Both test files create the bucket with `command = apply`, and the bucket has `prevent_destroy = true`. The plan ("[Bản 2]" risk in Task 2) warns that the destroy step that `terraform test` runs at the end may then fail. I could not run `terraform test` in this round, so this is unproven either way. If cleanup fails, `scripts/check.ps1` and the CI `checks` job fail on every run. | In the next QA round, run `terraform test` in both folders and read the exit code and the end of the output for a cleanup or "cannot be destroyed" error. If it fails, use the plan's fallback: `command = plan` with `override_during = plan` on the mock provider, and keep `prevent_destroy` in the module. |
| R2-02 | minor | `bootstrap/main.tf:16` | The budget name `devop2-monthly-cost` does not follow `devop2-<env>-<component>`. The conventions say account-level resources use `bootstrap` as `<env>`. | Rename before the first apply, for example `devop2-bootstrap-monthly-budget`. AWS Budgets cannot rename a budget in place, so a later rename would replace the budget. |
| R2-03 | minor | `modules/secure-bucket/tests/secure_bucket.tftest.hcl:52-58` | The TLS assertion checks only `Effect = "Deny"` and the `aws:SecureTransport = "false"` condition. It does not check `Action = "s3:*"`, `Principal = "*"`, or that `Resource` lists both the bucket ARN and `<arn>/*`. A policy that denies only `s3:GetObject`, or covers only the bucket ARN, still passes. | Extend the condition: `statement.Action == "s3:*" && statement.Principal == "*" && contains(statement.Resource, aws_s3_bucket.this.arn) && contains(statement.Resource, "${aws_s3_bucket.this.arn}/*")`. |
| R2-04 | minor | `modules/secure-bucket/tests/secure_bucket.tftest.hcl:60-68` | The lifecycle assertions check day counts only. `rule[0].status == "Enabled"` is not asserted, so `status = "Disabled"` passes. No run passes a custom `noncurrent_version_expiration_days`, so a hard-coded `noncurrent_days = 90` also passes. | Assert `status == "Enabled"`. Add a run with `noncurrent_version_expiration_days = 30` that asserts 30. |
| R2-05 | info | `modules/secure-bucket/tests/secure_bucket.tftest.hcl:37-45`; `modules/secure-bucket/main.tf:24-27` | The plan requires the AWS managed key (`kms_master_key_id` not set). No test checks this, so a switch to a customer managed key (a monthly key fee plus requests) passes. A simple assertion does not work under the mock provider: the schema marks `kms_master_key_id` as optional and computed, so the mock fills the unset attribute with a generated string. | Cover it with the manual check T2-M04 after the first apply (`get-bucket-encryption` shows `aws:kms` and no customer managed key) and keep it on the review checklist. Optional: a static check in `scripts/check.ps1` that fails if `kms_master_key_id` appears in `modules/secure-bucket/main.tf`. |
| R2-06 | minor | `modules/secure-bucket/tests/secure_bucket.tftest.hcl:71-89` | Negative tests cover two naming rules: invalid characters and the reserved suffix `--x-s3`. Not covered: fewer than 3 or more than 63 characters, a leading or trailing hyphen, a period, the reserved prefixes `xn--`, `sthree-` and `amzn-s3-demo-`, and `noncurrent_version_expiration_days = 0`. No test proves that a valid 3-character or 63-character name is accepted. | Add one `command = plan` run with `expect_failures = [var.name]` per rule, and one positive run at each length limit. See T2-N01 to T2-N12 in `docs/qa/test-plan.md`. |
| R2-07 | minor | `bootstrap/tests/bootstrap.tftest.hcl:50-64`, `72-80` | The notification assertions do not check `comparison_operator = "GREATER_THAN"` or the subscriber list. A notification with `LESS_THAN` or without the budget email passes. No negative test for `"0"` or a negative amount, although the validation (`variables.tf:23`) rejects them. | Add `n.comparison_operator == "GREATER_THAN"` and `length(n.subscriber_email_addresses) == 1` to both conditions. Add runs with `monthly_budget_usd = "0"` and `"-5"` that expect a failure. |
| R2-08 | minor (verify after apply) | `bootstrap/terraform.tf:20-26`; ADR 0002, "Decision" | The backend template sets `encrypt = true` without `kms_key_id`. As far as I know, the S3 backend then requests SSE-S3 (AES256) for the state and lock objects, which overrides the bucket's SSE-KMS default encryption. The state would still be encrypted at rest, but not the way ADR 0002 describes. I could not confirm this behavior in this round. | After the migration, the engineer runs the read-only `aws s3api head-object` on `bootstrap/terraform.tfstate` and reads `ServerSideEncryption` (test T2-M08). If it is `AES256`, record the choice in ADR 0002: accept SSE-S3 for state objects, set `kms_key_id` in every backend block, or remove `encrypt` and rely on the bucket default. |
| R2-09 | info | `modules/secure-bucket/variables.tf:11` | The reserved-suffix list includes `-an`. I could not confirm from memory that S3 reserves this suffix. It cannot reject a generated name, because the hex suffix never contains `n`. | Add a comment that cites the AWS "General purpose bucket naming rules" page, or remove `-an` if the page does not list it. |
| R2-10 | info | `bootstrap/terraform.tfvars:7`; `bootstrap/variables.tf:12-15` | `repository_url` still contains the placeholder `YOUR-GITHUB-USER`. The runbook (step 1 of "Bootstrap and state migration") says to replace it, but nothing enforces it. If someone forgets, every resource gets a wrong `Repository` tag. | Add a validation that rejects the placeholder, for example `!strcontains(var.repository_url, "YOUR-GITHUB-USER")`, and requires the `https://github.com/` prefix. |
| R2-11 | info | `bootstrap/terraform.tfvars:4` | `owner` holds a real person's full name. The repository will be public, and `.gitignore:33` keeps `docs/plan.md` private because it contains personal details. | Ask the user to confirm that the name may appear in the public repository and in resource tags. Otherwise use a GitHub handle or a team name. |
| R2-12 | info | `bootstrap/variables.tf:28-32` | `budget_email` has no format check. An empty or mistyped `TF_VAR_budget_email` is caught only by the AWS API at apply time. | Optional: add a validation such as `can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.budget_email))`. |

## 7. Changes observed during the review

These changes landed while the review was running. They close gaps that existed at 14:48.

| Time | File | Change | Effect on this review |
|---|---|---|---|
| 14:52:24 | `docs/adr/0002-s3-state-backend-with-native-locking.md` | Created | ADR 0002 exists (plan Task 2) |
| 14:52:31 | `docs/adr/0007-checkov-exceptions.md` | Created with the three `secure-bucket` skips | Closes the broken link in `modules/secure-bucket/README.md:41` and the "See ADR 0007" references in `main.tf:2-4` |
| 14:52:39 | `.checkov.yaml` | Comment now points to `docs/adr/0007-checkov-exceptions.md` instead of "ADR 0007, Task 6"; adds "Never skip a check globally" | Matches plan Task 2 "[Bản 2]" |
| 14:52:49 | `docs/runbook.md` | Adds "Bootstrap and state migration (Task 2)" and "Verify state locking (Task 2)" | The reference in `bootstrap/terraform.tf:18` now resolves |
| 14:55:56 | `bootstrap/terraform.tf` | Placeholder bucket name in the commented backend changed to `REPLACE-WITH-STATE-BUCKET-NAME` | No effect on findings |

## 8. Not checked in this round, and why

- `terraform init`, `terraform validate`, `terraform test`, `tflint` and `scripts/check.ps1`: not allowed while the dev team is working, because they write `.terraform` folders, lock files or plugin caches. They belong to the next QA round. Until then, the tests are reviewed by reading only, and R2-01 stays open.
- Full Checkov output with the names of passed and skipped checks: the allowed command uses `--quiet`, which prints failed checks only.
- The `linux_amd64` hashes in the lock file: proving them needs the Linux provider packages, which are not on this machine.
- Anything that needs AWS: there are no credentials. Real behavior (bucket settings, budget emails, locking, state encryption) is covered by the manual tests in `docs/qa/test-plan.md`.
- Other Task 2 deliverables outside the two folders (`.github/workflows/ci.yml`, `.github/pull_request_template.md`, the issue script, the learning note and the evidence template) appeared during the review. They are not part of this snapshot review. The test plan covers them.

## 9. Round 2 (2026-12-21): test gaps R2-06 and R2-07

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`), QA round 2 |
| Date | 2026-12-21 |
| Branch | `task-02-test-gaps`, compared with `chore/agent-team` at `3e449c9` |
| Reviewed against | Section 6 of this file (R2-06, R2-07); `docs/plan.md` section 5.4; acceptance criteria AC-1 to AC-5 in the tech lead's assignment |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked) and random 3.9.1 from the lock file; TFLint and Checkov as called by `scripts/check.ps1` |

Sections 1 to 8 record round 1 and are unchanged. Line numbers in this section refer to the files at commit `864015c`.

### 9.1 Commits and scope

| Commit | Message | File changed |
|---|---|---|
| `9931192` | test(secure-bucket): cover remaining bucket naming rules (task 02) | `modules/secure-bucket/tests/secure_bucket.tftest.hcl` (+117) |
| `4402837` | test(bootstrap): check budget operator, subscribers and invalid amounts (task 02) | `bootstrap/tests/bootstrap.tftest.hcl` (+34, -4) |
| `864015c` | docs(learning): explain the task 02 test additions (task 02) | `docs/learning/task-02.md` (+22) |

`git diff --stat chore/agent-team..HEAD` lists the same three files (173 insertions, 4 deletions). No `.tf` file outside a `tests/` folder changed. The working tree was clean when this round started, so the dev's temporary code edits (`docs/learning/task-02.md:134-137`) were reverted.

### 9.2 Commands and main output

Full quality gate at `864015c`, before any QA change, from the repository root:

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
==> terraform test (bootstrap)
Success! 4 passed, 0 failed.
==> terraform test (modules/secure-bucket)
Success! 19 passed, 0 failed.
==> checkov
Passed checks: 24, Failed checks: 0, Skipped checks: 4

================ Summary ================
PASS  terraform fmt -check -recursive
PASS  terraform init (bootstrap)
PASS  terraform validate (bootstrap)
PASS  terraform test (bootstrap)
PASS  terraform init (modules/network)
PASS  terraform validate (modules/network)
PASS  terraform test (modules/network)
PASS  terraform init (modules/secure-bucket)
PASS  terraform validate (modules/secure-bucket)
PASS  terraform test (modules/secure-bucket)
PASS  terraform init (envs/dev)
PASS  terraform validate (envs/dev)
PASS  terraform test (envs/dev)
PASS  tflint --init
PASS  tflint --recursive
PASS  checkov
SKIP  node --test: no app/package.json yet

All checks passed.
(exit code 0)
```

`terraform test -verbose` in `modules/secure-bucket/` (excerpts):

```text
  run "accepts_name_with_3_characters"... pass
  # aws_s3_bucket.this will be updated in-place
  ~ resource "aws_s3_bucket" "this" {
      ~ bucket                      = "devop2-test-a1b2c3" -> "abc"
Plan: 0 to add, 1 to change, 0 to destroy.

  run "rejects_name_that_is_too_long"... pass
Error: Invalid value for variable
  on tests\secure_bucket.tftest.hcl line 145, in run "rejects_name_that_is_too_long":
    │ var.name is "devop2-test-01234567890123456789012345678901234567890123456789ab"
This was checked by the validation rule at variables.tf:5,3-13.

  run "rejects_reserved_suffix_an"... pass
Error: Invalid value for variable
  on tests\secure_bucket.tftest.hcl line 265, in run "rejects_reserved_suffix_an":
    │ var.name is "devop2-test-an"
This was checked by the validation rule at variables.tf:10,3-13.
```

`terraform test -verbose "-filter=tests\bootstrap.tftest.hcl"` in `bootstrap/` (excerpts):

```text
  run "rejects_zero_budget"... pass
  on tests\bootstrap.tftest.hcl line 96, in run "rejects_zero_budget":
    │ var.monthly_budget_usd is "0"
This was checked by the validation rule at variables.tf:22,3-13.
  run "rejects_negative_budget"... pass
  on tests\bootstrap.tftest.hcl line 106, in run "rejects_negative_budget":
    │ var.monthly_budget_usd is "-5"
This was checked by the validation rule at variables.tf:22,3-13.
```

Temporary runs: sections 9.4 to 9.6 rely on run blocks that I added to the two new QA test files for one execution and removed before the commit. They read the reviewed files with `file()`, so no value from those files was typed again by hand.

After the QA tests were added (section 9.6), the full quality gate gave the same 16 PASS and 1 SKIP with exit code 0. `terraform test (bootstrap)` reported 5 passed and `terraform test (modules/secure-bucket)` reported 23 passed.

### 9.3 Acceptance criteria

| AC | Criterion | Result | Evidence |
|---|---|---|---|
| AC-1 | Each remaining R2-06 gap has its own run | Pass | Detail table below |
| AC-2 | Both notification asserts check `comparison_operator` and the recipient list | Pass | `bootstrap/tests/bootstrap.tftest.hcl`, run `creates_state_bucket_and_budget`: the ACTUAL assert at lines 50-61 (operator at line 54, recipients at lines 57-58) and the FORECASTED assert at lines 63-74 (operator at line 67, recipients at lines 70-71). Each one requires `GREATER_THAN` and exactly one address equal to `var.budget_email`. The test-side mutations in 9.5 show that both comparisons can fail. |
| AC-3 | `"0"` and `"-5"` are rejected by the validation | Pass | Same file: `rejects_zero_budget` (lines 92-100, input at line 96) and `rejects_negative_budget` (lines 102-110, input at line 106). The verbose output shows that both stop at the validation rule at `bootstrap/variables.tf:22`. |
| AC-4 | `scripts/check.ps1` exits 0; the diff holds only the 2 test files and the learning note | Pass | 9.2 (exit code 0 before and after the QA tests); 9.1 (3 files) |
| AC-5 | The dev tried to break the code; the tester checks at least one case | Pass | Dev: four code mutations in `docs/learning/task-02.md:134-137`, not re-run (9.9). Tester: a mutation table for the reserved-name rule and test-side mutations of the AC-2 asserts (9.5), and five new edge-case runs (9.6). |

AC-1 detail. All runs are in `modules/secure-bucket/tests/secure_bucket.tftest.hcl`. "Rule" is the validation block that the verbose output names.

| R2-06 gap | Run | Lines | Input (measured length) | Rule |
|---|---|---|---|---|
| Longer than 63 characters | `rejects_name_that_is_too_long` | 140-149 | literal at line 145 (64) | `variables.tf:5` |
| Ends with a hyphen | `rejects_name_that_ends_with_a_hyphen` | 171-179 | `devop2-test-` (12) | `variables.tf:5` |
| Prefix `sthree-` | `rejects_reserved_prefix_sthree` | 201-209 | `sthree-devop2-test` (18) | `variables.tf:10` |
| Prefix `amzn-s3-demo-` | `rejects_reserved_prefix_amzn_s3_demo` | 211-219 | `amzn-s3-demo-devop2-test` (24) | `variables.tf:10` |
| Valid name at the lower limit | `accepts_name_with_3_characters` | 94-110 | `abc` (3), length asserted at line 102 | accepted |
| Valid name at the upper limit | `accepts_name_with_63_characters` | 112-128 | literal at line 116 (63), length asserted at line 120 | accepted |
| Suffix `--ol-s3` | `rejects_reserved_suffix_ol_s3` | 231-239 | `devop2-test--ol-s3` (18) | `variables.tf:10` |
| Suffix `--x-s3` | `rejects_reserved_suffix_x_s3` | 241-249 | `devop2-test--x-s3` (17) | `variables.tf:10` |
| Suffix `--table-s3` | `rejects_reserved_suffix_table_s3` | 251-259 | `devop2-test--table-s3` (21) | `variables.tf:10` |
| Suffix `-an` | `rejects_reserved_suffix_an` | 261-269 | `devop2-test-an` (14) | `variables.tf:10` |

Each negative input breaks exactly one rule. The verbose output shows one error per run, from the intended validation block, so no run passes for the wrong reason. The older runs keep this property: `ab`, the uppercase name, the leading hyphen and the periods stop at `variables.tf:5`; `xn--` and `-s3alias` stop at `variables.tf:10`.

### 9.4 Measured length of every name literal

A temporary run read `tests/secure_bucket.tftest.hcl` with `file()`, collected every `name = "..."` literal with `regexall()`, and printed `length()` of each one through a failing assert.

| Literal | Length |
|---|---|
| `devop2-test-a1b2c3` (file-level default) | 18 |
| `abc` | 3 |
| `devop2-test-01234567890123456789012345678901234567890123456789a` | 63 |
| `ab` | 2 |
| `devop2-test-01234567890123456789012345678901234567890123456789ab` | 64 |
| `Devop2-Test-Bucket` | 18 |
| `-devop2-test` | 12 |
| `devop2-test-` | 12 |
| `devop2.test.bucket` | 18 |
| `xn--devop2-test` | 15 |
| `sthree-devop2-test` | 18 |
| `amzn-s3-demo-devop2-test` | 24 |
| `devop2-test-s3alias` | 19 |
| `devop2-test--ol-s3` | 18 |
| `devop2-test--x-s3` | 17 |
| `devop2-test--table-s3` | 21 |
| `devop2-test-an` | 14 |

The boundary literals are 2, 3, 63 and 64 characters long, as the run names and the comment at line 144 say.

### 9.5 Test design

**Shared state of the two boundary runs.** The tech lead asked whether `accepts_name_with_3_characters` and `accepts_name_with_63_characters` may share state with `secure_defaults`, which uses `command = apply`.

- Observed: both runs plan `~ update in-place` of `aws_s3_bucket.this`, with `Plan: 0 to add, 1 to change, 0 to destroy` (9.2). The dev's statement is right: the mock provider does not plan a replacement when the bucket name changes.
- Against AWS the plan would differ. The provider documentation for v6.75.0 (`website/docs/r/s3_bucket.html.markdown`) marks `bucket` as "Forces new resource". A real plan would replace the bucket, and `prevent_destroy` would stop that plan with an error.
- What the two runs prove does not depend on update or replace: the variable validation accepts the name, and the name reaches `aws_s3_bucket.this.bucket`. If a later Terraform release made the mock plan replacements, the runs would fail with a lifecycle error. They would not pass by mistake.
- The alternative works. In a temporary file, after an apply run with `devop2-test-a1b2c3`, a plan with the name `abc` showed `~ update in-place` in the shared state and `+ create` in a run with `state_key = "naming"`. The Terraform documentation describes `state_key` in "Tests", section "Modules state".
- Conclusion: acceptable as it is. Separate state is optional hardening (R2-14). The new QA file has no apply run, so its runs always plan a create.

**Mutation table for the reserved-name rule.** A temporary run read the pattern at `modules/secure-bucket/variables.tf:11` with `file()`, made three broken copies of it, and counted the matches for every name literal in both test files. One match or more means that the name would be rejected.

| Broken copy of the pattern | Positive names in the dev's runs | Reserved names in the dev's runs | New QA runs |
|---|---|---|---|
| `$` removed: suffixes match anywhere | 0 matches, still accepted | 1 match each, still rejected | The suffix name has 5 matches, so `accepts_reserved_suffixes_inside_a_name` fails |
| `^` removed: prefixes match anywhere | 0 matches | 1 match each | The prefix name has 3 matches, so `accepts_reserved_prefixes_inside_a_name` fails |
| Parentheses removed: only `xn--` stays tied to the start and `-an` to the end | 0 matches | 1 match each | 2 and 4 matches, so both runs fail |

The dev's runs stay green under all three broken copies, because no positive name in them contains a reserved string. The two new runs catch each of them.

**Test-side mutations of the AC-2 asserts.** Two temporary asserts used the same `anytrue` loop as the real ones but expected `LESS_THAN` and the address `other@example.com`. Both failed against the current code, so the comparisons on the sensitive `notification` set are evaluated and can fail. The failure output was `aws_budgets_budget.monthly.notification is "(sensitive value)"`.

**Claims in the learning note** (`docs/learning/task-02.md:119-139`):

- Failure output hides the notifications as `(sensitive value)`: confirmed above.
- Runs after an error show `skip`: confirmed. In a temporary file, a run that failed with `Missing expected failure` was followed by `skip`. A run that failed an assert did not stop the next run.
- The AWS provider's own error `expected length of bucket to be in the range (0 - 63)` under the mock provider (line 139): not re-checked (9.9).

### 9.6 Extra edge cases

New committed runs: `modules/secure-bucket/tests/bucket_name_edge_cases.tftest.hcl` (4 runs) and `bootstrap/tests/budget_amount_edge_cases.tftest.hcl` (1 run). Each file has its own state and uses `command = plan` only.

| Case | Input | Expected, with source | Observed | Run |
|---|---|---|---|---|
| Reserved prefixes inside a name | `devop2-xn--sthree-amzn-s3-demo-test` | Accepted: S3 reserves them only at the start [1] | Accepted | `accepts_reserved_prefixes_inside_a_name` |
| Reserved suffixes inside a name, including `--x-s3` | `devop2-s3alias--ol-s3--x-s3--table-s3-an-test` | Accepted: S3 reserves them only at the end [1] | Accepted | `accepts_reserved_suffixes_inside_a_name` |
| Two adjacent hyphens | `devop2--test` | Accepted: S3 forbids two adjacent periods, not hyphens [1] | Accepted | `accepts_consecutive_hyphens_inside_a_name` |
| Underscore | `devop2_test` | Rejected: only lowercase letters, numbers, periods and hyphens are allowed [1] | Rejected by the rule at `variables.tf:5` | `rejects_underscores` |
| Decimal budget | `"20.5"` | Accepted: matches `([0-9]*\.)?[0-9]+` [2] | Accepted; `limit_amount` is `"20.5"` | `accepts_decimal_budget` |
| Scientific notation | `"1e3"` | Rejected by the API pattern [2] | Accepted by the validation | none, see R2-13 |
| Leading plus sign | `"+20"` | Rejected by the API pattern [2] | Accepted | none, see R2-13 |
| Trailing period | `"20."` | Rejected by the API pattern [2] | Accepted | none, see R2-13 |
| Infinity | `"Inf"` | Rejected by the API pattern [2] | Accepted | none, see R2-13 |
| Leading space | `" 20"` | Rejected by the API pattern [2] | Rejected by the validation | not committed, low value |

- [1] General purpose bucket naming rules: https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html (read 2026-12-21)
- [2] AWS Budgets API reference, `Spend`: https://docs.aws.amazon.com/aws-cost-management/latest/APIReference/API_budgets_Spend.html (read 2026-12-21)

### 9.7 Status of R2-06 and R2-07

| ID | Status before this round | Status now | Reason |
|---|---|---|---|
| R2-06 | Open: no run for a name longer than 63 characters, a trailing hyphen, the prefixes `sthree-` and `amzn-s3-demo-`, or valid names at both length limits (`docs/plan.md` section 5.4) | Closed | AC-1; lengths measured in 9.4 |
| R2-07 | Open: `comparison_operator`, the recipients, `"0"` and `"-5"` not tested | Closed | AC-2 and AC-3 |

### 9.8 New findings

No blocker, major or minor finding.

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R2-13 | info | `bootstrap/variables.tf:22-25` | `try(tonumber(var.monthly_budget_usd) > 0, false)` accepts `"1e3"`, `"+20"`, `"20."` and `"Inf"`. Plans with the mock provider passed for all four in a temporary run. The AWS Budgets API accepts only amounts that match `([0-9]*\.)?[0-9]+` [2], so these values pass `terraform plan` and would fail only when AWS is called. Risk is low: the amount is the default `"20"` unless someone overrides it. Not checked against the live API. | Optional, for the dev: put `can(regex("^([0-9]*\\.)?[0-9]+$", var.monthly_budget_usd)) &&` in front of the current condition, and add one `expect_failures` run per value to `bootstrap/tests/budget_amount_edge_cases.tftest.hcl`. |
| R2-14 | info | `modules/secure-bucket/tests/secure_bucket.tftest.hcl:94-128` | The two boundary runs share state with `secure_defaults` and plan a rename of an existing bucket. Under the mock provider this is an in-place update; against AWS it would be a replacement that `prevent_destroy` blocks. The runs prove what they claim today (9.5). A future change to the mock would make them fail, not pass. | Optional: add `state_key = "naming"` to both runs, or move them to a file without an apply run. |
| R2-15 | info | `modules/secure-bucket/tests/secure_bucket.tftest.hcl:144-145` | `rejects_name_that_is_too_long` cannot assert the length of its own input, because the plan stops at the validation. The literal is 64 characters today (9.4), but an edit that made it longer would still pass and would no longer test the boundary. | Optional: build the input from the 63-character run, `name = "${run.accepts_name_with_63_characters.id}b"`. A temporary run confirmed that this form works and that the rule at `variables.tf:5` rejects the result. |
| R2-16 | info | Windows PowerShell 5.1, `terraform test -filter` | `terraform test -filter=tests/<file>.tftest.hcl` matched no file, printed the warning "Unknown test file" and still exited 0 with `Success! 0 passed, 0 failed.` PowerShell 5.1 cut the unquoted argument at the first period, and Terraform on Windows names test files with a backslash (`tests\secure_bucket.tftest.hcl`). | On Windows, quote the flag and use a backslash: `terraform test "-filter=tests\<file>.tftest.hcl"`, then check the pass count. In CI on Linux, the forward slash is correct. |

### 9.9 Not checked in this round, and why

- The dev's four code mutations (`docs/learning/task-02.md:134-137`) and the provider-side length error (line 139): re-running them needs edits to `bootstrap/main.tf` and `modules/secure-bucket/variables.tf`, and the tester may not edit `.tf` files outside `tests/`. The mutation table and the test-side mutations in 9.5 cover the same risk from the test side.
- The live AWS Budgets API response to `"1e3"`, `"+20"`, `"20."` and `"Inf"`: it needs AWS credentials. R2-13 relies on the documented pattern.
- `terraform plan` against AWS, and the real behavior of S3 and AWS Budgets: no credentials in this round. See 9.10.
- The `checks` job on GitHub: the branch is not pushed yet.

### 9.10 Manual checks for the PO after the bootstrap apply

Run these after `terraform apply` in `bootstrap/` (Task 2 in `docs/plan.md` section 5.7). Every command only reads. Do not paste the account ID or the email address into `docs/evidence/task-02.md`.

- [ ] In `bootstrap/`, `terraform output -raw state_bucket_name` prints `devop2-tfstate-` and 6 characters from `0-9a-f`: 21 characters, inside the 3 to 63 limit.
- [ ] `aws sts get-caller-identity --query Account --output text` prints the account ID for the next commands.
- [ ] `aws budgets describe-budget --account-id <ACCOUNT_ID> --budget-name devop2-monthly-cost` shows a `BudgetLimit` of 20 `USD`, `TimeUnit` `MONTHLY` and `CostTypes.IncludeCredit` `false`.
- [ ] `aws budgets describe-notifications-for-budget --account-id <ACCOUNT_ID> --budget-name devop2-monthly-cost` lists exactly two notifications: `ACTUAL`, `GREATER_THAN`, 80, `PERCENTAGE`; and `FORECASTED`, `GREATER_THAN`, 100, `PERCENTAGE`.
- [ ] `aws budgets describe-subscribers-for-notification --account-id <ACCOUNT_ID> --budget-name devop2-monthly-cost --notification "NotificationType=ACTUAL,ComparisonOperator=GREATER_THAN,Threshold=80,ThresholdType=PERCENTAGE"` lists one subscriber of type `EMAIL` with the address from `TF_VAR_budget_email`. Repeat with `NotificationType=FORECASTED` and `Threshold=100`. Keep the quotes: without them PowerShell splits the value at the commas.
- [ ] The Budgets page of the Billing and Cost Management console shows the same two alerts, each with one email recipient.
- [ ] In the evidence, write "one EMAIL subscriber per alert" instead of the address.

If R2-02 renames the budget before the first apply, use the new name in these commands.
