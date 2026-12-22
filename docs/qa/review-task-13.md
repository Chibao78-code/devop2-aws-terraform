# QA review: Task 13 (CI for pull requests with OIDC) and the fixes for R12-01, R12-02, R12-03, R12-05 and R12-08

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Date | 2026-12-22 |
| Branch | `task-13-ci-oidc`, compared with `3994f31` |
| Commits reviewed | `git diff 3994f31..HEAD`: `28ba917` and `5cfecf8` (Task 12 fixes), `7025dec` (bootstrap), `911145d` and `bde883c` (workflow), `2106f3f` (ADR 0005, learning note, runbook). HEAD was `2106f3f`; `git status --short` was empty before QA started. |
| Reviewed against | `docs/backlog/task-13.md` (Scope, Acceptance criteria); issue "Task 13" in `scripts/create-task-issues.ps1` (4 criteria); `docs/evidence/task-13.md`; `docs/qa/review-task-12.md`, section 6; `docs/adr/0005-github-oidc-for-ci.md`; `docs/conventions.md` |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked); random provider 3.9.1 (real); TFLint 0.66.0 with ruleset AWS 0.50.0; Checkov 3.4.15; Node.js v26.15.1; Windows PowerShell 5.1. GitHub Actions itself was not run (no push, no GitHub access for the tester). |

Line numbers refer to the files at `2106f3f`, and to the QA test files at the QA commit.

Severity scale, as in `docs/qa/review-task-02.md`:

- **blocker**: wrong or insecure behavior, or a broken quality gate. Fix before the pull request merges or before anything is deployed.
- **major**: a requirement from the backlog, the plan or the conventions is missing or unproven. Fix before Task 13 is marked done.
- **minor**: a gap in code, tests, validation or documentation with low risk. Fix at the start of the next task.
- **info**: an observation or a question. No change required.

## Summary

- No blocker and no major finding. Three minor findings (R13-01 to R13-03) and six info findings (section 6).
- Each of the 4 issue criteria and each of the 13 backlog criteria has a passing test, a reading check or a step in the PO checklist (section 3).
- `scripts/check.ps1` exits 0 with every step PASS, before and after the QA tests. Checkov at the repository root: 122 passed, 0 failed, 25 skipped, no parsing error; no new skip.
- The trust policy matches the GitHub OIDC reference (immutable subject format) and the IAM example for GitHub: one statement, `StringEquals` on `aud` = `sts.amazonaws.com` and on `sub` = exactly `<prefix>:pull_request` and `<prefix>:ref:refs/heads/main`, no wildcard (2.2). The committed prefix holds owner ID 193848033 and repository ID 1500449476, the values of the public GitHub API.
- The role cannot write a state object; it can read, write and delete only the two `.tflock` objects, which is what the Terraform S3 backend documentation lists for `use_lockfile` (2.3). `ReadOnlyAccess` contains `ssm:Get*` and `sns:Get*`, so it covers `ssm:GetParameter` and `sns:GetTopicAttributes`.
- `aws-actions/configure-aws-credentials@789683517d297d8e6dae7a179e3ab5483a61a739` is the commit of tag `v6.3.3` (GitHub API, the tag points straight to a commit). Every action is pinned to a 40-character SHA with its version; no run script holds a `${{ }}` expression; `shell: bash` makes GitHub run `bash --noprofile --norc -eo pipefail`, so a failed plan fails the `| tee` pipe (2.4).
- The `sed` expression of the summary step masks every 12-digit run; a QA test reads it from `ci.yml` and checks it in JavaScript (5).
- The bootstrap plan from an empty state is `Plan: 27 to add, 0 to change, 0 to destroy.` with the mock provider, as the learning note says (2.5).
- No internal decision code, no reference to `docs/plan.md` or `docs/handoff.md`, no 12-digit number outside the tests, and no role ARN written anywhere; the ARNs exist only as sensitive outputs and in `terraform output -raw` commands (2.6).
- The R12 fixes are in the code, the module README, the learning note and the runbook; the evidence file of Task 12 was not updated (R13-01).
- QA added 30 runs and tests in 2 files, all passing (section 5).

## 1. Commits and files

### 1.1 Commits

From `git log --oneline -8` and `git diff --stat 3994f31..HEAD` (16 files, 1217 insertions, 19 deletions):

| Commit | Message | Main files |
|---|---|---|
| `28ba917` | fix(monitoring): check the evaluation window of each alarm against the CloudWatch limits, with tests, and explain the OK emails after each deployment (task 12) | `modules/monitoring/main.tf`, `README.md`, `tests/evaluation_window.tftest.hcl` |
| `5cfecf8` | docs(learning): suspend instance replacement during the alarm drill, explain the OK emails after each deployment and fix the 5XX wording (task 12) | `docs/learning/task-12.md`, `docs/runbook.md` |
| `7025dec` | feat(bootstrap): add the GitHub Actions OIDC provider and the read-only devop2-ci-plan role that trusts two exact subjects, with tests (task 13) | `bootstrap/main.tf`, `variables.tf`, `outputs.tf`, `terraform.tfvars`, `tests/ci_oidc.tftest.hcl`, `aws_partition` mocks in 3 test files |
| `911145d` | ci(plan): add the plan job for dev and prod with OIDC credentials of the read-only role, masked account ID and the plan in the job summary (task 13) | `.github/workflows/ci.yml` |
| `bde883c` | ci(plan): explain why the plan job skips forks and Dependabot pull requests (task 13) | `.github/workflows/ci.yml` (comment) |
| `2106f3f` | docs(adr): record OIDC for CI with exact subjects, and add the learning note and the runbook steps for the plan job (task 13) | `docs/adr/0005-github-oidc-for-ci.md`, `docs/learning/task-13.md`, `docs/runbook.md` |

### 1.2 Files

| File | How reviewed |
|---|---|
| `bootstrap/main.tf:182-304` | Line by line; trust policy against GitHub and IAM documentation (2.2); state policy against the S3 backend documentation (2.3) |
| `bootstrap/variables.tf:63-78`, `terraform.tfvars:10-14`, `outputs.tf:16-29` | Validation regex; prefix against the GitHub API; sensitive outputs |
| `bootstrap/tests/ci_oidc.tftest.hcl` (12 runs) and the `aws_partition` mocks in `artifacts.tftest.hcl`, `bootstrap.tftest.hcl`, `budget_amount_edge_cases.tftest.hcl` | Read and run; gaps covered by QA tests (section 5) |
| `.github/workflows/ci.yml:73-177` | Line by line against Workflow syntax, Contexts, Workflow commands and the `action.yml` of the pinned action (2.4); QA test (section 5) |
| `modules/monitoring/main.tf:90-99`, `tests/evaluation_window.tftest.hcl`, `README.md` | Against PutMetricAlarm, `Period` (section 4) |
| `docs/adr/0005-github-oidc-for-ci.md`, `docs/learning/task-13.md`, `docs/learning/task-12.md`, `docs/runbook.md` ("Backend configuration file", "CI plans for pull requests (Task 13)", "Alarm drill"), `docs/evidence/task-13.md`, `docs/evidence/task-12.md` | Claims, numbers and commands; PO checklist (section 8) |

## 2. Commands and main output

### 2.1 Quality gate

From the repository root, after the QA tests were added:

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
Repository: C:\Users\a\Downloads\New folder\devop2-aws-terraform

==> compare envs (dev, prod)

==> terraform fmt -check -recursive
...
PASS  terraform test (modules/security)
PASS  terraform init (envs/dev)
PASS  terraform validate (envs/dev)
PASS  terraform test (envs/dev)
PASS  terraform init (envs/prod)
PASS  terraform validate (envs/prod)
PASS  terraform test (envs/prod)
PASS  tflint --init
PASS  tflint --recursive
PASS  checkov
PASS  node --test (app)

All checks passed.
(exit code 0)

PS> checkov --config-file .checkov.yaml
Passed checks: 122, Failed checks: 0, Skipped checks: 25
```

The same command also exited 0 before the QA tests were added. The tool shows only the start and the end of the long output; the script stops at the first failed step, so exit code 0 with "All checks passed." means every step passed.

Per folder (`terraform test -no-color` and `node --test`):

```text
bootstrap            Success! 50 passed, 0 failed.   (before QA; 38 + 12 new, as the learning note says)
bootstrap            Success! 66 passed, 0 failed.   (after QA: + 16 in qa_task13_ci_oidc.tftest.hcl)
modules/monitoring   Success! 39 passed, 0 failed.   (30 + 9 new, as the learning note says)
app                  pass 84, fail 0                  (70 + 14 in qa-task13-ci-workflow.test.js)
```

### 2.2 Trust policy against the documentation

Sources, read 2026-12-22: [GitHub, OpenID Connect reference](https://docs.github.com/en/actions/reference/security/oidc) ("Example subject claims", "Immutable subject claims"); [IAM, Create a role for OIDC federation](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_create_for-idp_oidc.html), "Configuring a role for GitHub OIDC identity provider"; [GitHub API, the repository](https://api.github.com/repos/Chibao78-code/devop2-aws-terraform).

| Point | Code | Documentation | Result |
|---|---|---|---|
| Subject format | `bootstrap/main.tf:195-198`: `<prefix>:pull_request` and `<prefix>:ref:refs/heads/main` | GitHub: pull request jobs without an environment get `repo:ORG/REPO:pull_request`; branch jobs without an environment and not from a pull request get `repo:ORG/REPO:ref:refs/heads/BRANCH`. Repositories created after July 15, 2026 put the IDs in the `repo` segment: `repo:OWNER@OWNER-ID/REPO@REPO-ID:...` | Match |
| Prefix | `bootstrap/terraform.tfvars:14`: `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476` | GitHub API: `owner.login` `Chibao78-code`, `owner.id` 193848033, `name` `devop2-aws-terraform`, `id` 1500449476, `created_at` 2026-12-17T09:36:06Z (after July 15, 2026) | Match; QA run `qa_committed_prefix_gives_the_two_subjects_of_this_repository` reads the committed value |
| Operator and keys | `bootstrap/main.tf:236-241`: one `StringEquals` with `token.actions.githubusercontent.com:aud` = `sts.amazonaws.com` and `...:sub` = list of 2 | IAM example for GitHub: the same `StringEquals` block with `aud` and an exact `sub`; IAM requires the `sub` key and refuses a value that is only a wildcard | Match. A list under `StringEquals` matches any one value exactly (OR); two keys must both match (AND) |
| Wildcards | None | IAM: without a limited `sub`, workflows of other organizations can assume the role | Pass; runs `plan_role_trusts_only_two_exact_subjects` (StringEquals-only assert at line 107, wildcard assert at line 147) and QA runs |
| Principal and action | `Federated` = `aws_iam_openid_connect_provider.github.arn`, `sts:AssumeRoleWithWebIdentity` | Same as the IAM example | Match; QA run `qa_trust_principal_follows_the_provider_arn` proves the ARN is not written into the code |
| Audience | `client_id_list = ["sts.amazonaws.com"]` (line 217) | `action.yml` of the pinned action: input `audience`, default `sts.amazonaws.com` | Match |
| Thumbprint | Not set (lines 208-211) | Provider 6.75.0 plan shows `thumbprint_list = (known after apply)` (optional and computed) | Plausible; AWS behavior to verify on the first deployment |

### 2.3 Role permissions

Sources, read 2026-12-22: [Terraform S3 backend](https://developer.hashicorp.com/terraform/language/backend/s3), "S3 Bucket Permissions"; [AWS managed policy reference, ReadOnlyAccess](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/ReadOnlyAccess.html).

| Need | Documentation | Code (`bootstrap/main.tf:263-290`) | Result |
|---|---|---|---|
| List the bucket | `s3:ListBucket` on the bucket | Statement `ListStateBucket` | Pass |
| Read the state | `s3:GetObject` on the key | Statement `ReadEnvironmentState` on `dev/terraform.tfstate` and `prod/terraform.tfstate` | Pass |
| Write the state | `s3:PutObject` on the key (needed for deployments, not for a plan; a plan never persists state for the default workspace) | Not granted | Pass: the role cannot write state. `ReadOnlyAccess` grants no `s3:Put*` |
| Lock file | "If `use_lockfile` is set, `s3:GetObject`, `s3:PutObject`, and `s3:DeleteObject` are required on the lock file, e.g. `<key>.tflock`" | Statement `LockEnvironmentState` on the two `.tflock` ARNs | Pass. QA run `qa_lock_arns_match_the_backend_keys_of_the_roots` reads `envs/dev/terraform.tf` and `envs/prod/terraform.tf` and checks that the ARNs are `<backend key>.tflock` and that both roots set `use_lockfile = true` |
| SSM parameter (`/devop2/artifacts-bucket-name`, AMI public parameter) | `ReadOnlyAccess` lists `ssm:Describe*`, `ssm:Get*`, `ssm:List*` | Managed policy attached (lines 249-252) | Covered (`ssm:GetParameter`) |
| SNS topic `devop2-alerts` | `ReadOnlyAccess` lists `sns:Check*`, `sns:Get*`, `sns:List*` | Same | Covered (`sns:GetTopicAttributes`, `sns:ListTopics`) |
| S3 reads | `ReadOnlyAccess` lists `s3:Get*`, `s3:List*` | Same | Covered; also reads every other object of the account (R13-05) |

The `aws/s3` key for SSE-KMS objects: no IAM statement for KMS; whether its key policy is enough is to verify on the first CI run (ADR 0005, "Consequences"), the same open question as Task 8.

### 2.4 Workflow

Sources, read 2026-12-22: [GitHub API, ref tags/v6.3.3](https://api.github.com/repos/aws-actions/configure-aws-credentials/git/ref/tags/v6.3.3); [`action.yml` at that commit](https://raw.githubusercontent.com/aws-actions/configure-aws-credentials/789683517d297d8e6dae7a179e3ab5483a61a739/action.yml); [Workflow syntax](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax) (`shell`, "Exit codes and error action preference", `permissions`); [Contexts reference](https://docs.github.com/en/actions/reference/workflows-and-actions/contexts), "Context availability"; [Workflow commands](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-commands), "Step isolation and limits".

| Point | Code (`.github/workflows/ci.yml`) | Source | Result |
|---|---|---|---|
| SHA of the AWS action | Line 122: `@789683517d297d8e6dae7a179e3ab5483a61a739 # v6.3.3` | API: `"ref":"refs/tags/v6.3.3"`, `"object":{"sha":"789683517d297d8e6dae7a179e3ab5483a61a739","type":"commit"}` | Match; lightweight tag, no dereference needed |
| Inputs | Lines 124-126: `role-to-assume`, `aws-region`, `mask-aws-account-id: true` | All three are inputs of that `action.yml`; `mask-aws-account-id` "Whether to mask the AWS account ID ... By default the account ID will not be masked" | Match |
| Other pins | Lines 36, 41, 47, 52, 60, 108, 113 | Same SHAs as `checks` before this task; `checkout` and `setup-terraform` use the same SHA in both jobs | Pass (QA test) |
| `if` with `vars` | Lines 84-88 | `jobs.<job_id>.if` allows `github, needs, vars, inputs` (not `matrix`) | Pass |
| `working-directory` with `matrix` | Line 103 | `jobs.<job_id>.defaults.run` allows `matrix` | Pass |
| Permissions | Workflow lines 22-23 `contents: read`; plan job lines 93-95 `contents: read`, `id-token: write`; `checks` has none | Fork pull requests cannot get write permissions; Dependabot-triggered runs get a read-only token by default | Pass |
| Pipe failure | `defaults.run.shell: bash` (line 102); line 146 `terraform plan ... \| tee plan.txt` | `bash` runs `bash --noprofile --norc -eo pipefail {0}`; "When `shell: bash` is specified, `-o pipefail` is also applied"; unspecified would be `bash -e {0}` without pipefail | Pass: a failing plan fails the step |
| Script injection | No `${{ }}` in any `run` script; bucket via step `env` (lines 139-141); `ENVIRONMENT` via step `env` (lines 149-150) | GitHub "Secure use reference", intermediate environment variable | Pass (QA test) |
| Summary size | Line 163: `limit_bytes=900000` | "each step is restricted to a maximum size of 1MiB"; over the limit the upload fails with an annotation | Pass; headings fit in the remaining 148,576 bytes |
| Summary masking | Line 154 `sed -E 's/[0-9]{12}/************/g'` | "Summaries automatically mask any secrets"; whether `::add-mask::` values count as secrets is not stated | The `sed` copy makes the summary independent of that (QA test) |

### 2.5 Bootstrap plan size (mock provider)

The tester profile could not write to `bootstrap/build/`, so the scratch file went to `bootstrap/build/tests/` (ignored by Git through `build/`, and outside `tests/`, so `check.ps1` does not run it). It has the mocks of `ci_oidc.tftest.hcl`, the two emails and one `command = plan` run; the other inputs come from `bootstrap/terraform.tfvars`.

```text
PS bootstrap> terraform test -no-color -verbose -test-directory=build/tests
  run "qa_plan_count_from_empty_state"... pass
...
  # aws_iam_openid_connect_provider.github will be created
  # aws_iam_role.ci_plan will be created
  # aws_iam_role_policies_exclusive.ci_plan will be created
  # aws_iam_role_policy.ci_plan_state will be created
  # aws_iam_role_policy_attachment.ci_plan_read_only will be created
  # aws_iam_role_policy_attachments_exclusive.ci_plan will be created
...
Plan: 27 to add, 0 to change, 0 to destroy.

Changes to Outputs:
  + alerts_topic_name        = "devop2-alerts"
  + artifacts_bucket_name    = (known after apply)
  + ci_plan_role_arn         = (sensitive value)
  + github_oidc_provider_arn = (sensitive value)
  + state_bucket_name        = (known after apply)
```

27 matches `docs/learning/task-13.md`, step 1. The 6 new resources are the six above; 27 - 6 = 21, the empty-state count of Task 12 (`docs/qa/review-task-12.md`, 2.5), so `6 to add` from a Task 12 state is consistent. The plan shows `assume_role_policy` and the state policy as `(known after apply)`, as the learning note says, and both ARN outputs as `(sensitive value)`.

### 2.6 Secrets, account IDs and internal references

| Check | Command | Result |
|---|---|---|
| Internal decision codes | `git diff 3994f31..HEAD -U0 "-GD-[0-9]"` | None |
| Local-only files and decision numbers | `git diff 3994f31..HEAD --stat "-G(plan[.]md\|handoff[.]md\|[Dd]ecision [0-9])"` (positive control with `ReadOnlyAccess` listed 5 files) | None |
| 12-digit numbers outside tests | `git diff 3994f31..HEAD -U0 "-G[0-9]{12}" -- . ":(exclude)*.tftest.hcl"` | None. Only `ci_oidc.tftest.hcl` and `evaluation_window.tftest.hcl` hold `123456789012` |
| A role ARN written down | `git diff 3994f31..HEAD -U0 "-Grole/devop2-ci-plan" -- . ":(exclude)*.tftest.hcl"` | None. The ARN exists only as `output.ci_plan_role_arn` (`sensitive = true`, QA run `qa_arn_outputs_are_sensitive`), in `terraform output -raw ci_plan_role_arn` commands, and as the repository variable |
| ASCII in code and English docs | `git diff 3994f31..HEAD --stat "-G[^ -~]" -- .github bootstrap modules docs/adr docs/runbook.md` | No added line with a non-ASCII character |

## 3. Acceptance criteria and their checks

### 3.1 Issue "Task 13" in `scripts/create-task-issues.ps1`

| Criterion | Check |
|---|---|
| GitHub OIDC provider and a read-only plan role whose trust policy lists exact sub claims, without wildcards | `bootstrap/tests/ci_oidc.tftest.hcl`, runs `oidc_provider_for_github_actions` (line 58) and `plan_role_trusts_only_two_exact_subjects` (line 77); QA runs `qa_committed_prefix_gives_the_two_subjects_of_this_repository`, `qa_trust_statement_has_no_extra_elements`; PO checklist (IAM console, `get-role`) |
| The plan job runs for dev and prod and writes the plan to the job summary with the account ID masked | `app/test/qa-task13-ci-workflow.test.js` (matrix, permissions, order of the mask steps, `sed` masking); PO checklist (two runs, search for the account ID) |
| A pull request with a terraform fmt error cannot be merged | `scripts/check.ps1` step `terraform fmt -check -recursive` (job `checks`); PO checklist (demo pull request, ruleset) |
| ADR 0005 records the OIDC decision | `docs/adr/0005-github-oidc-for-ci.md`: Status Accepted, both exact subjects, 4 alternatives |

### 3.2 Backlog `docs/backlog/task-13.md`

| # | Criterion | Check | Result |
|---|---|---|---|
| 1 | Provider URL and the single client ID | Run `oidc_provider_for_github_actions` (line 58; asserts at lines 61 and 66) | Pass |
| 2 | One statement, `sts:AssumeRoleWithWebIdentity`, federated principal, `StringEquals` with `aud` and exactly the two subjects | Run `plan_role_trusts_only_two_exact_subjects` (line 77; asserts at lines 90, 95, 115, 126, 134); QA runs `qa_trust_principal_follows_the_provider_arn`, `qa_committed_prefix_gives_the_two_subjects_of_this_repository` | Pass |
| 3 | No `StringLike`; no `sub` with `*` | Same run, asserts at lines 107 (`keys(s.Condition) == ["StringEquals"]`) and 147 (`*` and `?`); QA run `qa_committed_prefix_gives_the_two_subjects_of_this_repository` (no environment, tag or other branch) | Pass |
| 4 | A prefix with `*`, or not starting with `repo:`, fails validation | Runs `rejects_subject_prefix_with_wildcard` (line 281), `rejects_subject_prefix_with_wildcard_id` (291), `rejects_subject_prefix_without_repo_scheme` (301), `rejects_subject_prefix_in_the_previous_format` (313), `rejects_subject_prefix_with_an_event` (324), `rejects_subject_prefix_with_a_name_as_id` (334), `rejects_empty_subject_prefix` (344); 10 QA runs (section 5) | Pass |
| 5 | Only `ReadOnlyAccess`; inline policy writes and deletes only the two `.tflock` objects | Run `plan_role_reads_everything_and_writes_only_lock_objects` (line 163; asserts at lines 166, 172, 177, 200, 209, 220); QA runs `qa_lock_arns_match_the_backend_keys_of_the_roots`, `qa_state_policy_is_exact` | Pass |
| 6 | IAM console shows the provider and the trust policy | PO checklist | PO |
| 7 | Reading `ci.yml`: `needs: checks`; only `plan` has `id-token: write`; the `if`; full SHAs; no `${{ }}` in `run` | QA tests "the plan job needs checks ...", "only the plan job may request an OIDC token", "every action is pinned ...", "no ${{ }} expression is written into a run script" | Pass |
| 8 | Before the variables: `checks` green, `plan` skipped | PO checklist | PO |
| 9 | Two plan runs with the plan in the summary; no account ID in summary or log | QA tests on the `sed` expression and the mask order; PO checklist | Pass by reading; PO for the live run |
| 10 | Tokens that must be refused are refused (assumption: the tests are the proof) | Runs of criteria 2 to 4; the table in `docs/learning/task-13.md`, step 5; PO checklist (trust policy screenshot) | Pass |
| 11 | A `terraform fmt` error blocks the merge | PO checklist | PO |
| 12 | ADR 0005 | Read | Pass |
| 13 | Checkov: no failed check; new skips documented | 2.1: 122 passed, 0 failed, 25 skipped; the skipped count did not change since Task 12 (25) | Pass |

## 4. Fixes for the Task 12 findings

| ID | Fix | Check | Result |
|---|---|---|---|
| R12-01 | `docs/learning/task-12.md`, step 3, and `docs/runbook.md`, "Alarm drill: stop the app on one instance": suspend `ReplaceUnhealthy`, stop the app, wait for ALARM, start the app, wait for OK, resume; a 5-minute fallback with the alarm History and `describe-scaling-activities` | [How suspended processes affect other processes](https://docs.aws.amazon.com/autoscaling/ec2/userguide/understand-how-suspending-processes-affects-other-processes.html), read 2026-12-22: with `ReplaceUnhealthy` suspended, instances that fail ELB health checks "are still marked as unhealthy", and on resume they are replaced. Matches the notes, including the replacement after the resume | Fixed in the learning note and the runbook; the evidence file was not updated (R13-01) |
| R12-02 | OK emails after each deployment explained in `modules/monitoring/README.md:16`, the learning note (step 1 and "Ba trạng thái") and the runbook | PutMetricAlarm, `OKActions`: "when this alarm transitions to an `OK` state from any other state" | Fixed in the README, the learning note and the runbook; not in the evidence (R13-01) |
| R12-03 | Precondition at `modules/monitoring/main.tf:95-98`: `period * evaluation_periods <= (period < 3600 ? 86400 : 604800)`; 9 runs in `tests/evaluation_window.tftest.hcl` | PutMetricAlarm, `Period`: at most 604,800 seconds, and at most 86,400 seconds for periods under 3,600 seconds. Boundaries tested on both sides: 288/289 CPU periods of 300 s (lines 24, 39), 1,440/1,441 ALB periods (51, 70, 81), 120 x 721 (92), 3,540 x 25 (105), 3,600 x 168/169 (117, 132). Run `rejects_5xx_window_over_one_day` covers both 5XX alarms through one input | Fixed |
| R12-05 | `modules/monitoring/README.md:21` and the learning note now give the reporting rule per metric | ALB metrics page, as in `docs/qa/review-task-12.md`, 2.2 | Fixed |
| R12-08 | The reference to the tech lead's assignment is replaced by the reason (`count` against `for_each` by stable key) | Read | Fixed |

## 5. QA tests

| File | Runs or tests | Covers |
|---|---|---|
| `bootstrap/tests/qa_task13_ci_oidc.tftest.hcl` | 16 | The committed prefix of `terraform.tfvars` (the dev tests always override it) gives exactly the two subjects of this repository, with no environment, tag or other branch; the principal follows the provider ARN (override with account `111122223333`, own `state_key`); the trust statement has only `Sid`, `Effect`, `Principal`, `Action`, `Condition` and a `Federated` principal; the lock and state ARNs are built from the backend keys in `envs/dev/terraform.tf` and `envs/prod/terraform.tf`, which both set `use_lockfile = true`; the state policy has no wildcard resource, no condition, no `Deny` or `Not*` element and no bootstrap key; both ARN outputs are sensitive and `state_bucket_name` is not; rejected prefixes: `?` wildcard, `*` as owner, trailing newline, leading space, `REPO:`, trailing `:` and `/`, missing repository ID, missing owner ID, `_` in the owner |
| `app/test/qa-task13-ci-workflow.test.js` | 14 | `ci.yml` is ASCII with LF and holds no 12-digit number; the only trigger is `pull_request` into `main`; every `uses:` has a 40-character SHA and `# vX.Y.Z`, the same SHA per action; the AWS action is the v6.3.3 commit; no `${{` in any run script (with a self-test of the parser); permissions; the exact `if` expression; matrix and `fail-fast`; one `shell: bash` and no step that hides a failure; the order credentials, `::add-mask::`, init, plan, summary; no access key, no secret, no plan file; the `sed` expression read from the file and run in JavaScript on ARNs, `aws:SourceAccount` values and lines with several IDs; CIDRs, AMI IDs, bucket names and the plan line stay readable; digits next to an ID still leave no 12-digit run |

All 30 pass on the current code; none needed a code change. While writing the Terraform file, a first draft with a `${regex("...\"...")}` template inside a string passed `terraform test` but made Checkov report `Parsing errors: 1` with exit code 0, and `check.ps1` stayed green (R13-02). The committed file uses `format()` and `\x22` instead, and Checkov reports no parsing error.

## 6. Findings

No blocker or major finding.

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R13-01 | minor | `docs/evidence/task-12.md`, "Alarm drill: stop the app on one instance" | R12-01 and R12-02 asked for the evidence to change too. The time table still has "Target healthy again, or replacement healthy" and no rows for suspending and resuming `ReplaceUnhealthy`, for `systemctl start app`, or for the OK emails after the deployment. The PO fills in this file during the drill, so the missing resume row makes it easier to leave the process suspended. | Tech lead or BA: add rows for the suspend command (and the read-only check), the OK emails after the deployment, `systemctl start app`, the OK email of the drill (previous state `ALARM`) and the resume command, as in `docs/runbook.md`, "Alarm drill". |
| R13-02 | minor | `scripts/check.ps1`, step 4 (`Invoke-Step -Name 'checkov'`) | The step decides on the exit code only. Checkov 3.4.15 exits 0 when it cannot parse a file and prints `Parsing errors: 1` (seen with a QA draft, section 5). A `.tf` file that Terraform accepts but the Checkov parser cannot read would then go unscanned while the gate stays green. Nothing in the repository has a parsing error now (2.1). | Tech lead: make the step fail when the Checkov output reports a parsing error count above 0 (the exact output field or JSON key to verify against Checkov 3.4.15). |
| R13-03 | minor | `docs/evidence/task-13.md`; `docs/learning/task-13.md`, "Báo lại cho agent"; ADR 0005, "Consequences" | ADR 0005 says CloudTrail records each `AssumeRoleWithWebIdentity` call and that the fields that show the token claims are "to verify in the first event". Neither the evidence nor the learning note has a step to look at that event, so the claim stays unverified. | BA or tech lead: add a CloudTrail item to the evidence and the learning note (event name `AssumeRoleWithWebIdentity`, time of a plan run, which field shows the `sub`, account ID masked). The PO checklist below already has it. |
| R13-04 | info | `.github/workflows/ci.yml:82-83`, `:88`; ADR 0005, "Decision" | The comment and the ADR say the job is skipped when "Dependabot opened" the pull request. `github.actor` is the actor that triggered the run, which is the form GitHub documents for "no longer triggered by Dependabot" ([Troubleshooting Dependabot on GitHub Actions](https://docs.github.com/en/code-security/reference/supply-chain-security/troubleshoot-dependabot/dependabot-on-actions)). When the owner pushes a commit to a Dependabot branch or reopens the pull request, the actor is the owner and the plan runs with the new action SHAs. | Optional: add `github.event.pull_request.user.login != 'dependabot[bot]'`, or say "triggered by Dependabot" in the comment and the ADR. |
| R13-05 | info | `bootstrap/main.tf:249-252`; ADR 0005, "Consequences" | `ReadOnlyAccess` includes `s3:Get*` on every resource, so the plan role can read `bootstrap/terraform.tfstate` once bootstrap uses the S3 backend. That state holds the budget and alert email addresses in plain text (`subscriber_email_addresses`, `endpoint`); `sensitive` only hides them in plan output. The ADR says the state must not hold secrets that the plan role should not see. Only the owner can push branches, and the job skips forks, so the risk is low. CI never plans `bootstrap/` (backlog, "Out of scope"). | Optional: an explicit `Deny` of `s3:GetObject` on `<state bucket>/bootstrap/*` in the inline policy, or name the email addresses in the ADR consequence. |
| R13-06 | info | `docs/runbook.md:105` | The line still shows the CI form as `terraform init -backend-config="bucket=${{ vars.TF_STATE_BUCKET }}"`, the expression-in-script form that the workflow avoids. The next sentence explains the environment variable. | Optional: show `-backend-config="bucket=${TF_STATE_BUCKET}"` with the step `env`. |
| R13-07 | info | `docs/backlog/task-13.md`, Scope, step 4; `.github/workflows/ci.yml:146` | The backlog says `terraform plan -out=tfplan`, then `terraform show -no-color tfplan`. The workflow prints the plan straight into `tee plan.txt`. The text is the same, and no binary plan file with sensitive values lands on the runner. | None; the backlog wording is outdated. |
| R13-08 | info | `bootstrap/main.tf:195-198`; ADR 0005, "Consequences" | `<prefix>:ref:refs/heads/main` matches every job on `main` without an environment, whatever the event. In a public repository anyone can trigger some events that run on the default branch, for example `issue_comment`. The ADR accepts this because new workflows reach `main` only by review. Whether `pull_request_target` jobs get the `pull_request` or the `ref` subject was not checked. | Reviews of Tasks 14 and 15: no workflow that requests `id-token: write` may run on an event that outsiders can trigger. |
| R13-09 | info | `.github/workflows/ci.yml:154` | The mask covers runs of 12 digits. A run of 13 or more digits keeps its last digits (QA test), and the console form `1234-5678-9012` would not be masked. AWS APIs and Terraform print the plain 12-digit form. | None. |

## 7. Not checked, and why

- Anything on GitHub or AWS: whether GitHub parses the workflow (the tech lead parsed it with PyYAML), the OIDC exchange, whether `ReadOnlyAccess` and the `aws/s3` key policy cover every read of the dev and prod plans, the job summary, the log masks, the ruleset, the CloudTrail event. No credentials, and the tester may not call AWS or GitHub. They are in the PO checklist.
- Whether `::add-mask::` values are masked in the job summary: not documented. The `sed` copy does not depend on it.
- Whether the AWS CLI is on the `ubuntu-26.04` image (the mask step calls `aws sts get-caller-identity`): to verify on the first run; a missing CLI fails the step, it does not leak anything.
- Whether AWS creates the OIDC provider without `thumbprint_list`: provider 6.75.0 accepts it (plan above); AWS behavior on the first deployment.
- Mutations of `bootstrap/main.tf`, `modules/monitoring/main.tf` and `ci.yml`: the tester may not edit them. The dev's mutations are in `docs/learning/task-13.md` ("Thử phá"). The QA workflow test checks the real file and has a self-test of its parser.
- `pwsh` 7: not on the tester's command list.

Scratch file left by QA (the tester cannot delete files; `build/` is ignored by Git and `check.ps1` does not run it, but please delete it):

- `bootstrap/build/tests/tmp_qa_plan_count.tftest.hcl`

## 8. Manual checks for the PO after the deployment

These follow `docs/evidence/task-13.md`, `docs/learning/task-13.md` and `docs/runbook.md` ("CI plans for pull requests (Task 13)"). Every `aws` command here only reads, except the steps marked **changes AWS**. The ARNs of the OIDC provider and of the role contain the account ID: never paste them unmasked.

Local checks:

- [ ] `scripts/check.ps1` (no `-Skip*`): the Summary has PASS for `terraform test (bootstrap)`, `terraform test (modules/monitoring)`, `checkov` and `node --test (app)`.
- [ ] `git status` lists no `tmp_qa_*` file.
- [ ] `aws sts get-caller-identity`: `Arn` ends with `user/devop2-admin`.

Bootstrap:

- [ ] `$env:TF_VAR_budget_email` and `$env:TF_VAR_alert_email` set in this terminal only.
- [ ] `terraform plan -out=tfplan` prints `Plan: 6 to add, 0 to change, 0 to destroy.` (state from Task 12) or `Plan: 27 to add, 0 to change, 0 to destroy.` (empty state). If the cost allocation tags were switched on in Task 12, add the same `-var`, or the plan shows `2 to destroy`. The plan shows `url = "https://token.actions.githubusercontent.com"`, `client_id_list = ["sts.amazonaws.com"]`, the role `devop2-ci-plan` with `max_session_duration = 3600`, the policy `terraform-state-lock`, the attachment of `ReadOnlyAccess`, and both ARN outputs as `(sensitive value)`.
- [ ] **changes AWS**: `terraform apply tfplan` prints `Apply complete!` with the same number added.
- [ ] IAM console, **Identity providers**: `token.actions.githubusercontent.com`, audience `sts.amazonaws.com`.
- [ ] IAM console, role `devop2-ci-plan`, **Permissions**: `ReadOnlyAccess` and the inline policy `terraform-state-lock`, nothing else.
- [ ] **Trust relationships**: one statement, `StringEquals`, `aud` = `sts.amazonaws.com`, `sub` = exactly `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:pull_request` and `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:ref:refs/heads/main`; no `StringLike`, no `*`. Screenshot with the account ID in the provider ARN cut out.
- [ ] `aws iam get-role --role-name devop2-ci-plan --query "Role.AssumeRolePolicyDocument.Statement[].Condition" --output json` prints the same block.
- [ ] `aws iam list-attached-role-policies --role-name devop2-ci-plan --query "AttachedPolicies[].PolicyName" --output text` prints `ReadOnlyAccess`; `aws iam list-role-policies --role-name devop2-ci-plan --query "PolicyNames" --output text` prints `terraform-state-lock`.
- [ ] `aws iam simulate-principal-policy` as in the learning note, step 1: `implicitDeny` for `dev/terraform.tfstate`, `allowed` for `dev/terraform.tfstate.tflock`.

Repository variables:

- [ ] **Settings**, **Secrets and variables**, **Actions**, **Variables**: `TF_STATE_BUCKET` (from `terraform output -raw state_bucket_name`) and `AWS_PLAN_ROLE_ARN` (from `terraform output -raw ci_plan_role_arn`), copied from the terminal, written into no file. Screenshot with the role ARN value hidden.
- [ ] **Secrets** tab: no AWS access key.

Pull request of Task 13:

- [ ] Opened before the variables existed: `checks` green, `plan` skipped.
- [ ] After the variables (re-run or new commit): two runs, `plan (dev)` and `plan (prod)`, both green.
- [ ] Each job summary: heading `Terraform plan: dev` (or `prod`), a `Plan:` line, and the collapsible block "Full plan of envs/...". With empty dev and prod states: `Plan: 43 to add, 0 to change, 0 to destroy.` (dev) and `Plan: 45 to add, 0 to change, 0 to destroy.` (prod).
- [ ] Ctrl+F for the 12-digit account ID in both summaries and both logs: not found (write only "not found" in the evidence). The ARNs in the summary show `************`, in the log `***`.
- [ ] The log of **Configure AWS credentials** shows the role session with the account ID masked.
- [ ] The description has `Closes #<issue of Task 13>`.

CloudTrail (R13-03):

- [ ] CloudTrail console, **Event history**, Region `ap-southeast-1` (the Region of the action; to verify), filter **Event name** = `AssumeRoleWithWebIdentity`: one event per plan run, at the time of the run. Note which field shows the `sub` of the token (to verify in the first event) and paste the event with the account ID masked.

A pull request with a `terraform fmt` error:

- [ ] Ruleset of `main`: required check `checks` only; `plan` is not required.
- [ ] Demo pull request with a badly indented `.tf` line: `checks` fails at `terraform fmt -check -recursive`, `plan` is skipped (`needs: checks`), the merge box is blocked. Screenshot.
- [ ] The demo pull request is closed without merging and its branch deleted.

Task 12 alarm drill, if it is run in this session (R13-01): follow `docs/runbook.md`, "Alarm drill", and check that `aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names devop2-dev-app --query "AutoScalingGroups[0].SuspendedProcesses[].ProcessName" --output text --region ap-southeast-1` prints nothing at the end.

Teardown at the end of the session:

- [ ] `envs/dev` (and `envs/prod`) torn down as in the runbook; `bootstrap/` stays with the OIDC provider and the role (no charge expected, to verify in the IAM documentation).
