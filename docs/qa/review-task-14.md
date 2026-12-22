# QA review: Task 14 (CD with production approval) and the fixes for R13-01 to R13-09

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Date | 2026-12-22 |
| Branch | `task-14-cd`, compared with `c5c88d5` |
| Commits reviewed | `git diff c5c88d5..HEAD`, 13 commits (section 1.1). HEAD was `d6a1e7d`; `git status --short` was empty before QA started. |
| Reviewed against | `docs/backlog/task-14.md` (Scope, 24 acceptance criteria); issue "Task 14" in `scripts/create-task-issues.ps1` (5 criteria); `docs/evidence/task-14.md`; `docs/qa/review-task-13.md`, section 6; ADR 0005, 0006 and 0007; `docs/conventions.md` |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked); random provider 3.9.1 (real); TFLint 0.66.0 with ruleset AWS 0.50.0; Checkov 3.4.15; Node.js v26.15.1; Windows PowerShell 5.1. GitHub Actions and AWS were not used (no push, no credentials for the tester). |

Line numbers refer to the files at `d6a1e7d`, and to the QA test files at the QA commit.

Severity scale, as in `docs/qa/review-task-02.md`:

- **blocker**: wrong or insecure behavior, or a broken quality gate. Fix before the pull request merges or before anything is deployed.
- **major**: a requirement from the backlog, the plan or the conventions is missing or unproven. Fix before Task 14 is marked done.
- **minor**: a gap in code, tests, validation or documentation with low risk. Fix at the start of the next task.
- **info**: an observation or a question. No change required.

## Summary

- One major finding (R14-01), one minor (R14-02) and five info findings (section 6).
- **R14-01:** `deploy-prod` has no status check function in its `if`, so GitHub adds `success()`, and a skipped `deploy-dev` makes it skip too. While `DEV_AUTO_APPLY` is not `true`, prod is never deployed: neither the manual run that builds prod nor a merge that changes it asks for a review. GitHub documents that a skip "applies to all jobs in the dependency chain from the point of failure or skip onwards" (section 2.5). The failure is safe (nothing is deployed), but issue criterion 3 and backlog criteria 16 and 18 fail whenever dev deployments are off, which the runbook makes the normal state.
- `scripts/check.ps1` exits 0 with every step PASS, before and after the QA tests. Checkov (Terraform): 179 passed, 0 failed, 28 skipped, no parsing error; the 3 new skips are the ones the tech lead approved, each with an inline reason (`bootstrap/main.tf:371-373`) and a row in ADR 0007. Checkov (GitHub Actions): 196 passed, 0 failed, 0 skipped.
- Privilege escalation (section 2.3): every one of the 10 paths in the assignment is blocked, by a condition key that the IAM Service Authorization Reference lists for that action, by the name prefix, by an explicit Deny, or because `PowerUserAccess` v12 leaves out `iam:*`. A permissions boundary does not protect the deployment roles themselves (they have none); their own role is protected by the prefix and the Deny on `role/devop2-ci-*`. Remaining exposure, none of it an escalation: the dev role can change prod's non-IAM resources (R14-02), can create boundary-capped roles with any trust policy (R14-05), and can use IAM paths in role names (R14-03).
- `cd.yml` (section 2.4): all 5 actions are pinned to the commit of their tag (GitHub API, including upload-artifact v7.0.2 and download-artifact v8.0.2); no `${{ }}` in a `run` script; the archive is encrypted before the only upload, with `retention-days: 1`; `deploy-prod` has `environment: prod`; decryption uses the same cipher, key derivation and key variable as encryption; GNU tar keeps extracted names inside `envs/prod` by default. PyYAML was not run (not on the tester's command list).
- The bootstrap plan from an empty state is `Plan: 43 to add, 0 to change, 0 to destroy.` with the mock provider, as the learning note says (section 2.6).
- The R13 fixes are in place (section 4). No internal decision code, no reference to local-only files and no account ID outside the test data (section 2.7).
- QA added 6 Terraform runs and 6 JavaScript tests, all passing on the current code (section 5).

## 1. Commits and files

### 1.1 Commits

From `git log --oneline` and `git diff --stat c5c88d5..HEAD` (37 files, 3337 insertions, 91 deletions):

| Commit | Message (shortened) | Main files |
|---|---|---|
| `c67bb81` | ci(check): fail the Checkov step when a file could not be parsed (task 13) | `scripts/check.ps1` (R13-02, tech lead) |
| `39eeb53` | docs(evidence): record the drill steps, the OK emails and the CloudTrail check, and align the task 13 backlog with ci.yml (task 13) | `docs/evidence/task-12.md`, `docs/evidence/task-13.md`, `docs/backlog/task-13.md` (BA) |
| `4d4a92a` | fix(bootstrap): deny the plan role every read and write of the bootstrap state, with tests (task 13) | `bootstrap/main.tf`, `tests/ci_oidc.tftest.hcl`, ADR 0005 |
| `67eaecb` | fix(ci): mask the hyphenated account ID form ... (task 13) | `.github/workflows/ci.yml`, `app/test/qa-task13-ci-workflow.test.js`, `docs/runbook.md`, ADR 0005 |
| `4a26ba1` | feat(bootstrap): add the workload permissions boundary and one deployment role per environment ... (task 14) | `bootstrap/main.tf`, `outputs.tf`, `tests/ci_apply.tftest.hcl` |
| `09490d2` | feat(envs): find the workload boundary by name and give it to the app role in dev and prod ... (task 14) | `envs/dev/main.tf`, `envs/prod/main.tf`, `modules/app-iam/outputs.tf`, tests |
| `dd7c804` | ci(cd): add the CD workflow ... (task 14) | `.github/workflows/cd.yml`, `app/test/cd-workflow.test.js` |
| `cb383dc` | docs(adr): record the deployment roles ... (task 14) | ADR 0006, ADR 0007, `docs/learning/task-14.md`, `docs/runbook.md` |
| `580620d` | docs(backlog): align task 14 with cd.yml ... (task 14) | `docs/backlog/task-14.md`, `docs/evidence/task-14.md`, `scripts/create-task-issues.ps1` |
| `b56148a` | ci(cd): drop the input of the manual run ... (task 14) | `.github/workflows/cd.yml`, test |
| `cffd57c` | feat(bootstrap): deny both deployment roles every change to the bootstrap ... (task 14) | `bootstrap/main.tf`, `tests/ci_apply.tftest.hcl` |
| `ff49180` | docs(adr): record the bootstrap protection ... (task 14) | ADR 0006, learning note, runbook |
| `d6a1e7d` | docs(team): avoid blocked words in new file names and split delete commands (task 14) | `docs/team.md` (tech lead) |

### 1.2 Files

| File | How reviewed |
|---|---|
| `bootstrap/main.tf:337-832` (Task 14 section) and the plan role of Task 13 up to `:335` (R13-05) | Line by line against the IAM Service Authorization Reference and the `PowerUserAccess` managed policy (2.3) |
| `bootstrap/tests/ci_apply.tftest.hcl` (15 runs), `tests/ci_oidc.tftest.hcl` (new run) | Read and run; gaps covered by QA runs (section 5) |
| `envs/dev/main.tf:73-89`, `envs/prod/main.tf` (same text), `modules/app-iam/outputs.tf:37-42`, root and module tests | Read and run |
| `.github/workflows/cd.yml` (398 lines), `.github/workflows/ci.yml` (R13-04, R13-09) | Line by line against the workflow syntax, expressions and artifact action documentation (2.4, 2.5) |
| `scripts/check.ps1:295-310` (R13-02) | Read; probe in 2.1 |
| ADR 0005, 0006, 0007; `docs/learning/task-14.md`; `docs/runbook.md`, "CD deployments (Task 14)"; `docs/evidence/task-12.md`, `task-13.md`, `task-14.md`; `docs/backlog/task-13.md`, `task-14.md` | Claims, numbers and commands; PO checklist (section 8) |

## 2. Commands and main output

### 2.1 Quality gate

From the repository root, after the QA tests were added:

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
Repository: C:\Users\a\Downloads\New folder\devop2-aws-terraform
...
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
terraform scan results:
Passed checks: 179, Failed checks: 0, Skipped checks: 28

PS> checkov -d .github --framework github_actions --compact --quiet
github_actions scan results:
Passed checks: 196, Failed checks: 0, Skipped checks: 0
```

The same `check.ps1` command also exited 0 before the QA tests. The script stops at the first failed step, so "All checks passed." with exit code 0 means every step passed. A first run after the QA tests stopped at `terraform fmt -check` (a QA file was not formatted) and a second at `terraform init (bootstrap)` (a QA assert referred to no configuration object); both were QA mistakes, fixed before the run above.

Per folder (`terraform test -no-color`, `node --test`):

```text
bootstrap            Success! 88 passed, 0 failed.   (82 before QA, as the learning note says, + 6 in qa_task14_ci_deploy.tftest.hcl)
envs/dev             Success! 26 passed, 0 failed.   (as the learning note says)
envs/prod            Success! 12 passed, 0 failed.   (as the learning note says)
modules/app-iam      Success! 38 passed, 0 failed.   (as the learning note says)
app                  pass 107, fail 0                 (101 before QA, as the learning note says, + 6 in qa-task14-cd-workflow.test.js)
```

R13-02 probe: a scratch file `bootstrap/build/tests/qa14_parse_probe.tftest.hcl` with a template that holds quotes inside `${ }` gave no parsing error in `checkov --config-file .checkov.yaml` (179 passed, as without it). Either Checkov does not scan that folder, or the probe parses; this was not resolved. The step logic was reviewed by reading instead (section 4).

### 2.2 Sources read on 2026-12-22

- [AWS managed policy reference, PowerUserAccess](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/PowerUserAccess.html): policy version v12. Statement 1: `Allow`, `NotAction` `iam:*`, `organizations:*`, `account:*`, `Resource "*"`. Statement 2: `Allow` `account:GetAccountInformation`, `account:GetGovCloudAccountInformation`, `account:GetPrimaryEmail`, `account:ListRegions`, `iam:CreateServiceLinkedRole`, `iam:DeleteServiceLinkedRole`, `iam:ListRoles`, `organizations:DescribeEffectivePolicy`, `organizations:DescribeOrganization`.
- [Service Authorization Reference, IAM](https://docs.aws.amazon.com/service-authorization/latest/reference/list_awsidentityandaccessmanagementiam.html): `iam:PermissionsBoundary` is a condition key of `CreateRole`, `PutRolePermissionsBoundary`, `PutRolePolicy`, `DeleteRolePolicy`, `AttachRolePolicy`, `DetachRolePolicy`, `UpdateAssumeRolePolicy`, `DeleteRole` and `DeleteRolePermissionsBoundary`; `AttachRolePolicy` and `DetachRolePolicy` also have `iam:PolicyARN`; `PassRole` has `iam:PassedToService` and `iam:AssociatedResourceArn`; `AddRoleToInstanceProfile` has only `aws:ResourceTag`; the role ARN is `arn:${Partition}:iam::${Account}:role/${RoleNameWithPath}`. The list also has `UpdateOpenIDConnectProvider` ("update the context provider and IAM Identity Center configuration").
- [GitHub, workflow syntax, `jobs.<job_id>.needs`](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax); [expressions, status check functions](https://docs.github.com/en/actions/reference/workflows-and-actions/expressions); [actions/runner issue 2205](https://github.com/actions/runner/issues/2205) (state `open`, label `bug`, created 2022-10-14, GitHub API).
- [GitHub, control the concurrency of workflows and jobs](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-workflow-concurrency); [deployments and environments](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments).
- GitHub API, `GET /repos/<owner>/<repo>/git/ref/tags/<tag>` for the 5 actions (2.4); the `action.yml` of upload-artifact at `cf430e0` and download-artifact at `9000827`.
- [GNU tar manual, Absolute File Names](https://www.gnu.org/software/tar/manual/html_node/absolute.html).

### 2.3 Privilege escalation of the deployment roles

`bootstrap/main.tf`: deployment roles `:438-466` (trust `:460`), `PowerUserAccess` `:472-478`, `manage-workload-roles` `:484-621` (`PassWorkloadRolesToEc2` `:565`, `DenyBoundaryRemoval` `:599`), `terraform-state` `:624-670` (`DenyOtherEnvironment` resources `:664-665`), `protect-bootstrap` `:683-814` (`DenyCiRoleChanges` resource `:797`, `DenyOidcProviderChanges` `:800`), boundary `:370-435`.

| # | Path | Conclusion | Why (and test) |
|---|---|---|---|
| 1 | Create a role without the boundary | Blocked by the `iam:PermissionsBoundary` condition | `iam:CreateRole` is allowed only in `ChangeRolesThatHaveTheBoundary`, on `role/devop2-<env>-*`, with `StringEquals` `iam:PermissionsBoundary` = boundary ARN. `CreateRole` supports that key; a request without a boundary has no value, so `StringEquals` fails. `PowerUserAccess` gives no `iam:CreateRole`. Run `create_role_and_permission_changes_require_the_boundary` (`ci_apply.tftest.hcl:315`). Residual: a role path (R14-03) |
| 2 | Remove the boundary from a role | Blocked by an explicit Deny | `iam:DeleteRolePermissionsBoundary` is denied on `"*"` without condition (`:599`) and again on `role/devop2-ci-*`. `PutRolePermissionsBoundary` is allowed only with the same boundary in the request, so it cannot swap in another policy. Run `boundary_cannot_be_removed_or_changed` (`:397`) |
| 3 | Change the boundary policy | Blocked: no Allow, and an explicit Deny | No Allow names `CreatePolicyVersion`, `SetDefaultPolicyVersion`, `DeletePolicyVersion` or `DeletePolicy` (`PowerUserAccess` leaves out `iam:*`; the inline policy allows only `GetPolicy`, `GetPolicyVersion`, `ListPolicyTags` on it), and all four are denied on the boundary ARN. Runs `boundary_cannot_be_removed_or_changed` (`:397`), QA `qa_allow_statements_grant_no_identity_or_policy_creation` (`qa_task14_ci_deploy.tftest.hcl:96`) |
| 4 | Attach `AdministratorAccess` to `devop2-<env>-*` | Blocked by `iam:PolicyARN`, and capped by the boundary | `iam:AttachRolePolicy` only with `iam:PolicyARN` = `AmazonSSMManagedInstanceCore` and the boundary on the role. Even an attached policy would be cut to the boundary (no IAM action, SSM core, `s3:GetObject` on `app/*`). Run `create_role_and_permission_changes_require_the_boundary` (`:315`, last assert) |
| 5 | `PutRolePolicy` with admin rights on its own role | Blocked by the name prefix and the Deny on `role/devop2-ci-*`; **not** by the boundary | The deployment roles carry no boundary, so a boundary cannot cap them. Their own name `devop2-ci-apply-<env>` is outside `role/devop2-<env>-*`, `PowerUserAccess` gives no `iam:PutRolePolicy`, and `protect-bootstrap` denies `PutRolePolicy`, `AttachRolePolicy`, `UpdateAssumeRolePolicy` and the boundary actions on `role/devop2-ci-*` (`:797`). On a `devop2-<env>-*` role, `PutRolePolicy` with admin rights is allowed but the boundary cuts it to the boundary. Runs `iam_resources_stay_within_the_environment_prefix` (`:474`), `protect_bootstrap_denies_changes_to_the_ci_roles_and_the_oidc_provider` (`:901`) |
| 6 | `PassRole` to a service other than EC2 | Blocked by `iam:PassedToService` | One Allow, on `role/devop2-<env>-*`, with `StringEquals` `iam:PassedToService` = `ec2.amazonaws.com`; `PowerUserAccess` gives no `iam:PassRole`; `PassRole` on `role/devop2-ci-*` is denied. Run `pass_role_only_to_ec2` (`:443`); QA run `:96`, last assert |
| 7 | Change the trust or the policies of `devop2-ci-*` | Blocked: no Allow, and an explicit Deny | The prefix keeps every Allow away (run `:474`), and 14 IAM write actions are denied on `role/devop2-ci-*`, including `UpdateAssumeRolePolicy`, `PutRolePolicy`, `AttachRolePolicy`, `UpdateRole` and `PassRole` (run `:901`). The exclusive resources also remove a hand-added policy at the next bootstrap deployment |
| 8 | Dev role writes the prod state or a prod release | Blocked by an explicit Deny | `DenyOtherEnvironment` denies `s3:GetObject`, `GetObjectVersion`, `PutObject`, `DeleteObject`, `DeleteObjectVersion` on `<state bucket>/prod/*` and `<artifacts bucket>/app/prod/*` (`:664-665`), over `PowerUserAccess`. Bucket-level changes that could remove prod objects (lifecycle, versioning, policy, replication) are denied in `protect-bootstrap`. Runs `state_access_only_for_the_own_environment` (`:545`), QA `qa_other_environment_deny_covers_object_versions` (`:228`). Residual: reading `app/prod/*` through a role it creates (R14-05); changing prod's non-S3 resources (R14-02); requests through an S3 access point (section 7) |
| 9 | Create an access key, an IAM user or a group | Blocked: no Allow | `PowerUserAccess` v12 has `NotAction` `iam:*`, and its second statement adds only `iam:CreateServiceLinkedRole`, `iam:DeleteServiceLinkedRole` and `iam:ListRoles` (2.2). No inline Allow names a user, group, access key, login profile or policy action. QA run `qa_allow_statements_grant_no_identity_or_policy_creation` (`:96`) |
| 10 | Change the state bucket settings or the alert KMS key | Blocked by an explicit Deny | `DenyBootstrapBucketSettings`: `s3:DeleteBucket*`, `s3:PutBucket*` and 9 configuration actions on both bucket ARNs (no `/*`). `DenyAlertKeyChanges`: `ScheduleKeyDeletion`, `DisableKey`, `DisableKeyRotation`, `PutKeyPolicy`, `DeleteAlias`, `UpdateAlias` on the key and its alias. The state bucket itself uses the AWS managed key `aws/s3`, whose key policy cannot be changed. Runs `protect_bootstrap_denies_the_settings_of_both_buckets` (`:700`), `protect_bootstrap_denies_changes_to_the_alerts_the_parameter_and_the_budget` (`:819`). Residual: `kms:CreateGrant` and others not denied (R14-04) |

### 2.4 Workflow

| Point | Code (`.github/workflows/cd.yml`) | Source | Result |
|---|---|---|---|
| Pins | `actions/checkout@3d3c42e5...` v7.0.1, `hashicorp/setup-terraform@dfe3c3f8...` v4.0.1, `aws-actions/configure-aws-credentials@78968351...` v6.3.3, `actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9` v7.0.2 (`:305`), `actions/download-artifact@9000827ccba6bdab643e8b6fd33ac0654aef8333` v8.0.2 (`:367`) | GitHub API, `git/ref/tags/<tag>`: each tag points straight to that commit (`"type":"commit"`) | Match, all 5 |
| Action inputs | upload: `name`, `path`, `if-no-files-found`, `retention-days`, `compression-level`; download: `name`, `path` | `action.yml` at the pinned commits: all are inputs; download has `digest-mismatch` with default `error` | Pass (QA test checks the defaults are kept) |
| `${{ }}` in `run` | None; values reach scripts through step `env` | Dev test "no ${{ }} expression is written into a run script" | Pass |
| Encrypt before upload | `:299-301` tar, `openssl enc -aes-256-cbc -pbkdf2 -salt ... -pass env:PLAN_ENCRYPTION_KEY`, `rm -f prod-plan.tar.gz tfplan`; upload of `envs/prod/prod-plan.tar.gz.enc` only (`:308`), `retention-days: 1` (`:310`) | Backlog Scope | Pass |
| Decryption | `:378` `openssl enc -d -aes-256-cbc -pbkdf2 -in ... -out ... -pass env:PLAN_ENCRYPTION_KEY` | Same cipher, same `-pbkdf2` defaults (iterations and digest) because both jobs use the same runner image and options | Pass (QA test compares the two option lists) |
| Unpack | `:379` `tar -xzf prod-plan.tar.gz` in `envs/prod`; no `-P`, `-C`, `-h` | GNU tar strips a leading `/` and "prevents attempts to extract such files [with `..`] if that would affect files outside the working directory" unless `-P` is given | Pass. The archive comes only from `plan-prod` of the same run, encrypted with a key nobody else has, and the download checks the artifact digest; the residual risk is low. No explicit list check of the members (optional: `tar -tzf` and compare with `tfplan` and `build/`) |
| `environment: prod` | `:328` | Required reviewers gate the job before it gets the OIDC token | Pass |
| `if` of the three jobs | `:43-47`, `:154-159`, `:318-322` | Section 2.5 | **Fails 2 of 9 cases (R14-01)** |
| Empty prod state | `:211-236`: `terraform state list`; "No state file was found" also counts as empty; `workflow_dispatch` plans | Dev test "plan-prod skips the plan on an empty prod state, except in a manual run" | Pass by reading; the real output of a missing state object is to verify on the first run |
| YAML | Not parsed with PyYAML (no Python on the tester's command list). Checkov's GitHub Actions scan read both workflows (196 checks) | | Tech lead: run PyYAML |

### 2.5 The `if` conditions, case by case

| Case | `deploy-dev` | `plan-prod` | `deploy-prod` today | Expected |
|---|---|---|---|---|
| Push, prod state empty, `DEV_AUTO_APPLY=true` | runs | runs, "skipped: prod state is empty", `has_changes` false | skipped | skipped: pass |
| Push, prod state empty, `DEV_AUTO_APPLY` off | skipped | runs (`!failure() && !cancelled()`), same skip message | skipped | skipped: pass |
| Push, prod deployed, plan has changes, `DEV_AUTO_APPLY=true` | succeeds | `has_changes` true | waits for review | waits: pass |
| Push, prod deployed, plan has changes, `DEV_AUTO_APPLY` off | skipped | `has_changes` true | **skipped** | waits: **fail** |
| Push, prod deployed, no changes | either | `has_changes` false | skipped | skipped: pass |
| Manual run, prod empty, `DEV_AUTO_APPLY=true` | succeeds | plans, `has_changes` true | waits for review | waits: pass |
| Manual run, prod empty, `DEV_AUTO_APPLY` off | skipped | plans, `has_changes` true | **skipped** | waits: **fail** |
| Manual run on another branch | skipped | skipped | skipped | skipped: pass |
| `deploy-dev` fails | failed | skipped | skipped | skipped: pass |

`deploy-prod` (`:318-322`) contains no status check function, so GitHub applies the default `success()` ("A default status check of `success()` is applied unless you include one of these functions"). GitHub documents for `needs`: "If a job fails or is skipped, all jobs that need it are skipped unless the jobs use a conditional expression that causes the job to continue. If a run contains a series of jobs that need each other, a failure or skip applies to all jobs in the dependency chain from the point of failure or skip onwards." `plan-prod` continues because of `!failure() && !cancelled()`; `deploy-prod` does not. Issue 2205 of `actions/runner` reproduces exactly this three-job chain (skipped job, then a job with `always()`, then a job without a status function, which is skipped). The comment at `cd.yml:147-152` and the learning note explain the rule for `plan-prod` only.

### 2.6 Bootstrap plan size (mock provider)

The tester profile cannot write to `bootstrap/build/`, so the scratch file went to `bootstrap/build/tests/qa14_plan_count.tftest.hcl` (ignored by Git through `build/`; `check.ps1` does not run it). It has the mocks of `ci_apply.tftest.hcl`, the two emails and one `command = plan` run; the other inputs come from `bootstrap/terraform.tfvars`.

```text
PS bootstrap> terraform test -no-color -verbose -test-directory=build/tests
build\tests\qa14_plan_count.tftest.hcl... in progress
  run "qa14_plan_count_from_empty_state"... pass
...
Plan: 43 to add, 0 to change, 0 to destroy.

Changes to Outputs:
  + alerts_topic_name             = "devop2-alerts"
  + artifacts_bucket_name         = (known after apply)
  + ci_apply_dev_role_arn         = (sensitive value)
  + ci_apply_prod_role_arn        = (sensitive value)
  + ci_plan_role_arn              = (sensitive value)
  + github_oidc_provider_arn      = (sensitive value)
  + state_bucket_name             = (known after apply)
  + workload_boundary_policy_arn  = (sensitive value)
  + workload_boundary_policy_name = "devop2-workload-boundary"

Success! 1 passed, 0 failed.
```

43 matches `docs/learning/task-14.md`, step 1. The 16 new resources in the plan are the ones the learning note lists (boundary, 2 roles, 2 `PowerUserAccess` attachments, 6 inline policies of the deployment roles, 4 exclusive resources, `deny-bootstrap-state`); 43 - 16 = 27, the empty-state count of Task 13 (`docs/qa/review-task-13.md`, 2.5). The plan shows the boundary `policy` as `(known after apply)` and the three new ARN outputs as `(sensitive value)`, as the learning note says. `16 to add, 1 to change` from a Task 13 state stays derived, not measured.

### 2.7 Secrets, account IDs and internal references

| Check | Command | Result |
|---|---|---|
| Internal decision codes | `git diff c5c88d5..HEAD --stat "-GD-[0-9]"` | None |
| Local-only files and decision numbers | `git diff c5c88d5..HEAD --stat "-G(plan[.]md\|handoff[.]md\|[Dd]ecision [0-9]\|quyet dinh [0-9])"` (Vietnamese spelling with diacritics in the real command); positive control `-G(PowerUserAccess\|D-1[0-9])` on `docs` listed 4 files | None |
| 12-digit numbers outside test files | `git diff c5c88d5..HEAD --stat "-G[0-9]{12}" -- . ":(exclude)*.tftest.hcl"` | Only `app/test/qa-task13-ci-workflow.test.js`, whose test data uses the documentation examples `123456789012` and `111122223333` |
| Role ARNs | `bootstrap/outputs.tf:31-52` | The two new ARN outputs and the boundary ARN are `sensitive = true` (run `apply_role_outputs`, `ci_apply.tftest.hcl:989`); `workload_boundary_policy_name` stays readable |

## 3. Acceptance criteria and their checks

### 3.1 Issue "Task 14" in `scripts/create-task-issues.ps1`

| Criterion | Check | Result |
|---|---|---|
| deploy-dev runs on push to main in the dev environment | `app/test/cd-workflow.test.js`, "deploy-dev runs in the dev environment only while DEV_AUTO_APPLY is true"; PO checklist | Pass by reading; PO for the live run |
| The prod plan is encrypted before it is uploaded as an artifact | `cd-workflow.test.js`, "the prod plan and build/ are encrypted with PLAN_ENCRYPTION_KEY before the upload, which keeps them one day"; QA tests "decryption uses the same cipher ...", "no plain plan leaves the runner"; PO checklist (`Salted__`) | Pass by reading |
| deploy-prod waits for a required reviewer and runs the saved plan | `cd-workflow.test.js`, "deploy-prod waits in the prod environment and runs the approved plan, without a new plan"; QA test "the encrypted artifact goes from plan-prod to deploy-prod ..." | **Fail** while `DEV_AUTO_APPLY` is off (R14-01) |
| Apply roles trust only their own environment sub claim | `bootstrap/tests/ci_apply.tftest.hcl`, runs `apply_roles_trust_only_their_own_environment` (`:157`), `prod_role_refuses_the_dev_subject` (`:236`); QA run `qa_committed_prefix_gives_the_environment_subjects_of_this_repository` (`qa_task14_ci_deploy.tftest.hcl:62`); PO checklist | Pass |
| ADR 0006 records the apply role permissions | `docs/adr/0006-ci-apply-roles-and-plan-encryption.md` | Pass (its pipeline bullet for `deploy-prod` repeats the R14-01 assumption) |

### 3.2 Backlog `docs/backlog/task-14.md`

| # | Criterion (short) | Check | Result |
|---|---|---|---|
| 1 | One exact `sub` per deployment role, `StringEquals`, `aud`, no wildcard | Runs `apply_roles_trust_only_their_own_environment` (`:157`), `prod_role_refuses_the_dev_subject` (`:236`); QA run `:62` | Pass |
| 2 | `PowerUserAccess`; `CreateRole` only on `role/devop2-<env>-*` with the boundary | Runs `apply_roles_have_power_user_access_and_exact_policy_lists` (`:270`), `create_role_and_permission_changes_require_the_boundary` (`:315`) | Pass |
| 3 | `PassRole` only to EC2; Deny boundary removal and boundary changes | Runs `pass_role_only_to_ec2` (`:443`), `boundary_cannot_be_removed_or_changed` (`:397`); QA run `:96` | Pass |
| 4 | No Allow resource matches `devop2-ci-*`; dev has no `devop2-prod-` | Run `iam_resources_stay_within_the_environment_prefix` (`:474`) | Pass |
| 5 | Explicit Deny on the bootstrap resources; no Deny on the own `app/<env>/*` | Runs `protect_bootstrap_holds_only_plain_deny_statements` (`:656`), `protect_bootstrap_denies_the_settings_of_both_buckets` (`:700`), `deploy_roles_still_write_their_release_and_state` (`:773`), `protect_bootstrap_denies_changes_to_the_alerts_the_parameter_and_the_budget` (`:819`), `protect_bootstrap_denies_changes_to_the_ci_roles_and_the_oidc_provider` (`:901`); QA runs `qa_no_deny_statement_has_a_condition` (`:258`), `qa_no_deny_blocks_the_reads_of_the_roots` (`:285`) | Pass |
| 6 | `simulate-principal-policy`: `explicitDeny` on both buckets, `allowed` on `app/prod/app-test.zip` | PO checklist | PO |
| 7 | Boundary named `devop2-workload-boundary`, `s3:GetObject` on `app/*` | Run `workload_boundary_allows_only_the_app_role_permissions` (`:68`) | Pass |
| 8 | Roots pass the boundary from `override_data` | `envs/dev/tests/app_iam_wiring.tftest.hcl`, runs `dev_app_iam` and `boundary_follows_the_policy_found_by_name` (`:131`, another account in the ARN); `envs/prod/tests/prod.tftest.hcl`, run `prod_release_and_role`; the `compare envs` step of `check.ps1` keeps `envs/prod/main.tf` identical to dev's | Pass |
| 9 | IAM console shows one subject per role | PO checklist | PO |
| 10 | Reading `cd.yml`: triggers, `deploy-dev` environment and switch, `deploy-prod` environment and changes only, concurrency, full SHAs | Dev tests "the only triggers ...", "deploy-dev runs ...", "deploy-prod waits ...", "each environment has its own concurrency group ...", "every action is pinned ..."; SHAs checked by QA (2.4) | Pass by reading, but `deploy-prod` also depends on `deploy-dev` not being skipped (R14-01) |
| 11 | Reading: `state list` before the plan; push with an empty state skips; manual run plans | Dev test "plan-prod skips the plan on an empty prod state, except in a manual run" | Pass |
| 12 | Reading: `openssl enc -aes-256-cbc -pbkdf2`, key not on the command line, only the encrypted file uploaded, 1 day | Dev test (encryption); QA tests "decryption uses the same cipher ...", "no plain plan leaves the runner" | Pass |
| 13 | Merge with `DEV_AUTO_APPLY=true` starts `deploy-dev` | PO checklist | PO |
| 14 | `DEV_AUTO_APPLY` off skips `deploy-dev` | Condition `:45`; PO checklist | Pass by reading |
| 15 | Artifact starts with `Salted__` | PO checklist | PO |
| 16 | `deploy-prod` waits for review and runs the saved plan | PO checklist | **Fail by reading** while `DEV_AUTO_APPLY` is off (R14-01) |
| 17 | Merge while prod is torn down: skip message, no review | PO checklist; 2.5 rows 1-2 | Pass by reading |
| 18 | First prod deployment by a manual run | PO checklist | **Fail by reading** while `DEV_AUTO_APPLY` is off (R14-01) |
| 19 | Merge with no prod change: no review | 2.5 row 5 | Pass by reading |
| 20 | Environments allow `main` only | PO checklist | PO |
| 21 | ADR 0006 | Read | Pass |
| 22 | Checkov: no failed check; new skips documented | 2.1: 179, 0, 28 (25 before Task 14 plus `CKV_AWS_355`, `CKV_AWS_290`, `CKV_AWS_288`); inline at `bootstrap/main.tf:371-373`, rows in ADR 0007 | Pass |
| 23 | Teardown and `DEV_AUTO_APPLY=false` at the end | PO checklist | PO |

## 4. Fixes for the Task 13 findings

| ID | Fix | Check | Result |
|---|---|---|---|
| R13-01 | `docs/evidence/task-12.md`: OK emails after the deployment, suspend and resume of `ReplaceUnhealthy`, `systemctl start app`, the OK email of the drill with previous state `ALARM`, an empty `describe-auto-scaling-groups` at the end | Read | Fixed |
| R13-02 | `scripts/check.ps1:295-310`: the Checkov output is captured; exit 0 with a line matching `Parsing errors:\s*[1-9]` fails the step with exit code 1; any other exit code is kept | Read: `Invoke-Step` sets `$ErrorActionPreference = 'Continue'`, so `2>&1` does not throw on stderr in PowerShell 5.1; the regex matches 1-9 and 10 or more, not 0. Dynamic probe not reproduced (2.1) | Fixed by reading |
| R13-03 | `docs/evidence/task-13.md`, "CloudTrail: the role assumption of a plan run": fields to verify, masking, removing the `credentials` block | Read | Fixed |
| R13-04 | `ci.yml:82-87` and ADR 0005 now say "triggered by Dependabot" and explain `github.actor` | Read; the expression did not change | Fixed (comment option) |
| R13-05 | Inline policy `deny-bootstrap-state` on `devop2-ci-plan`; the same statement in `terraform-state` of both deployment roles | Run `plan_role_cannot_read_the_bootstrap_state` (`ci_oidc.tftest.hcl`); QA run `qa_every_ci_role_denies_the_bootstrap_state` (`:181`) checks the exact 5 actions on all three roles | Fixed |
| R13-06 | `docs/runbook.md:105`: the step `env` entry and `${TF_STATE_BUCKET}` in the script | Read | Fixed |
| R13-07 | `docs/backlog/task-13.md`, steps 3-6 match `ci.yml` (no saved plan) | Read | Fixed |
| R13-08 | `cd.yml` triggers are `push` to `main` and `workflow_dispatch` only (dev test "the only triggers ..."); no event that outsiders can start | Read | Holds for Task 14 |
| R13-09 | `sed -E 's/[0-9]{4}-?[0-9]{4}-?[0-9]{4}/************/g'` in `ci.yml` and in the four summaries of `cd.yml` | QA test of Task 13 updated ("the sed expression masks the hyphenated form of the AWS console"); dev test "every job summary reads only text in which the account ID is masked as in ci.yml" | Fixed; two documents still describe the old pattern (R14-07) |

## 5. QA tests

| File | Runs or tests | Covers |
|---|---|---|
| `bootstrap/tests/qa_task14_ci_deploy.tftest.hcl` | 6 runs: `qa_committed_prefix_gives_the_environment_subjects_of_this_repository` (`:62`), `qa_allow_statements_grant_no_identity_or_policy_creation` (`:96`), `qa_every_ci_role_denies_the_bootstrap_state` (`:181`), `qa_other_environment_deny_covers_object_versions` (`:228`), `qa_no_deny_statement_has_a_condition` (`:258`), `qa_no_deny_blocks_the_reads_of_the_roots` (`:285`) | The committed prefix of `terraform.tfvars` gives exactly `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:environment:<env>` (the dev's tests use an example prefix), and the plan role trusts no environment subject; no Allow action of the deployment roles has `*` or `?`, no statement has `NotAction`, `NotResource` or `Principal`, no Allow creates users, groups, access keys, login profiles, policies or identity providers, and every Allow of `iam:PassRole` is limited to EC2; all three CI roles deny exactly the 5 object actions on `bootstrap/*` without condition, and no Allow names the bootstrap state; the Deny on the other environment covers `s3:GetObjectVersion` too (the dev's run checks 4 of the 5 actions); every Deny of every CI role has only `Sid`, `Effect`, `Action`, `Resource`; no Deny matches the reads of the roots (`ssm:GetParameter`, `sns:GetTopicAttributes`, `iam:GetPolicy`, `iam:ListPolicies`, `s3:ListBucket`, `kms:DescribeKey` and others), with a positive control of the wildcard matcher on `s3:PutBucket*` |
| `app/test/qa-task14-cd-workflow.test.js` | 6 tests | The artifact name `prod-plan` and the paths match between upload, download and decryption, `retention-days` is 1, and download-artifact keeps its defaults (`digest-mismatch`, no cross-run download, no `skip-decompress`); encryption and decryption use the same options apart from `-salt` and `-d`, and both read `secrets.PLAN_ENCRYPTION_KEY` through the step `env`; the archive holds `tfplan` and `build` by relative name and is unpacked without `-P`, `-C` or `-h`; the plain archive and plan are removed before the only upload, and the deploy jobs upload and cache nothing; every checkout has `persist-credentials: false` and no `ref`, `repository`, `token` or `ssh-key`; a self-test of the helpers |

All 12 pass on the current code; none needed a code change. No QA test covers R14-01: a test for it fails until the workflow is fixed, so it belongs with the fix (section 6).

## 6. Findings

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R14-01 | major | `.github/workflows/cd.yml:318-322`; `docs/adr/0006-ci-apply-roles-and-plan-encryption.md:54`; `app/test/cd-workflow.test.js`, test "deploy-prod waits in the prod environment ..." | `deploy-prod` has no status check function, so the default `success()` applies, and a skipped `deploy-dev` skips `deploy-prod` through the chain `deploy-dev` -> `plan-prod` -> `deploy-prod` (2.5). While `DEV_AUTO_APPLY` is not `true`, which the runbook makes the state between sessions, the manual run that builds prod plans it and then skips `deploy-prod`, and a merge that changes a deployed prod never asks for a review. Nothing wrong reaches AWS, but issue criterion 3 and backlog criteria 16 and 18 fail in that state. The evidence and the learning note run the manual build with `DEV_AUTO_APPLY=true`, so the PO steps would not show the defect. | Dev: give `deploy-prod` a status function and check its direct need, for example `!cancelled() && needs.plan-prod.result == 'success' && needs.plan-prod.outputs.has_changes == 'true' && github.ref == 'refs/heads/main' && vars.TF_STATE_BUCKET != '' && vars.AWS_APPLY_PROD_ROLE_ARN != ''`. Update the dev test of the exact condition, and add a test that every job whose `needs` chain contains a job with a conditional `if` has a status check function. Explain it next to the `plan-prod` comment, in the learning note ("Giai thich code") and in ADR 0006. Tester of the next round: check the PO step in section 8 that runs the manual build with `DEV_AUTO_APPLY` off. |
| R14-02 | minor | `docs/adr/0006-ci-apply-roles-and-plan-encryption.md:36` and `:62`; `docs/learning/task-14.md:292` | The documents say "the dev role cannot touch `devop2-prod-*`" and, in interview question 3, that a leaked dev token does not spread to prod. That holds for IAM and for the prod state and releases. `PowerUserAccess` still lets `devop2-ci-apply-dev` change or delete every non-IAM resource of prod in the same account: the VPC, the load balancer (including `elasticloadbalancing:ModifyLoadBalancerAttributes`, which turns off deletion protection), the Auto Scaling group, the launch template and the alarms. ADR 0006 mentions "resources that `bootstrap/` does not create" only in general. The dev role is reached only by a job in the `dev` environment on `main`, so the risk is low. | Dev or tech lead: say plainly in ADR 0006 (Decision and Consequences) and in the learning note that dev and prod share one account and the dev role can change prod's non-IAM resources; one account per environment remains the alternative. Optional: a Deny for the dev role with `aws:ResourceTag/Environment` = `prod` (the roots set `Environment` through `default_tags`); which actions support that key is to verify per service in the Service Authorization Reference. |
| R14-03 | info | `bootstrap/main.tf`, `manage-workload-roles` (resources `role/devop2-<env>-*` and `instance-profile/devop2-<env>-*`) | A role ARN is `role/${RoleNameWithPath}` (Service Authorization Reference). `role/devop2-dev-*` therefore also matches a role created with the path `/devop2-dev-x/` and any name, for example `devop2-prod-app` or `devop2-ci-other`; the Deny on `role/devop2-ci-*` does not match it. Such a role still needs the boundary, so this is no escalation. If role names stay unique across paths (to verify), a dev deployment could take the name `devop2-prod-app` while prod is torn down and make the next prod deployment fail. | Optional: an explicit Deny of `iam:CreateRole` and `iam:CreateInstanceProfile` on `role/*/*` and `instance-profile/*/*` (any path other than `/`), with a test. |
| R14-04 | info | `bootstrap/main.tf`, `protect-bootstrap` (`DenyAlertKeyChanges`, `DenyOidcProviderChanges` at `:800`) | The Deny lists do not name `iam:UpdateOpenIDConnectProvider` (listed in the Service Authorization Reference), `kms:CreateGrant` or `kms:TagResource` on the alert key, or `ce:UpdateCostAllocationTagsStatus` for the cost allocation tags that `bootstrap/` manages. `PowerUserAccess` leaves out `iam:*`, so the OIDC action is unreachable today; the KMS and Cost Explorer actions are reachable but cannot silence the alarms or remove the budget. | Optional: add the IAM action, so the Deny keeps its promise against a policy attached later; accept or add the others. |
| R14-05 | info | `bootstrap/main.tf`, `ChangeRolesThatHaveTheBoundary` (`iam:CreateRole`, `iam:UpdateAssumeRolePolicy`) | The conditions check only the boundary, not the trust policy. A deployment role can create or change a `devop2-<env>-*` role that trusts itself or another account, and `PowerUserAccess` allows `sts:AssumeRole`. The effective rights stay within the boundary (SSM core actions on `"*"`, `s3:GetObject` on `app/*`), so the dev role can read `app/prod/*` through such a role, around `DenyOtherEnvironment`; it cannot write there. The releases come from the public repository. | None required. If the read matters, split the S3 statement of the boundary per environment (two boundaries), or accept it in ADR 0006. |
| R14-06 | info | `cd.yml:310` (`retention-days: 1`), `:328-330` (`environment: prod`, `concurrency: cd-prod`); `docs/runbook.md`, "Approve or reject a prod deployment" | The encrypted plan expires after one day, while a deployment can wait for review longer; an approval after a day fails at the download. The runbook does not say so. Whether a job that waits for review holds the concurrency group `cd-prod` is not documented: if it does, the plan of a newer run waits until the older deployment is approved or rejected, and the advice "approve only the newest run and reject the older ones" cannot be followed as written; if it is only pending, a newer `plan-prod` replaces it (GitHub cancels the existing pending job). | Runbook: "approve within one day, or start the workflow again"; verify the concurrency behavior on the first two-merge case and correct the advice. |
| R14-07 | info | `docs/adr/0005-github-oidc-for-ci.md:32`; `docs/backlog/task-13.md:45` | Both still say the summary replaces "every 12-digit number" or "every run of 12 digits"; since R13-09 the pattern also masks `1234-5678-9012`. | Update the wording. |

## 7. Not checked, and why

- Anything on GitHub or AWS: the environments and their branch rules, the review gate, the OIDC exchange for the environment subjects, `simulate-principal-policy`, the artifact, the first deployments. No credentials, and the tester may not call AWS or GitHub. They are in the PO checklist.
- PyYAML parse of `cd.yml`: not on the tester's command list. Tech lead: `py -c "import yaml; yaml.safe_load(open('.github/workflows/cd.yml', encoding='ascii'))"`.
- Whether `iam:AddRoleToInstanceProfile` and the Auto Scaling group with an instance profile in its launch template pass the condition `iam:PassedToService = ec2.amazonaws.com`: the Service Authorization Reference lists the key for `PassRole` but not which value these calls send. A mismatch makes the first dev deployment fail with `AccessDenied` (CloudTrail shows it), which the runbook already covers.
- Whether the IAM Deny on `<bucket>/prod/*` and `<bucket>/bootstrap/*` also applies to a request through an S3 access point that a deployment role creates on the bucket (`PowerUserAccess` allows `s3:CreateAccessPoint`; the S3 guide says both the access point and the bucket must permit the request). Not resolved from the documentation.
- The real output of `terraform state list` for a missing prod state object on the S3 backend: the workflow handles both an empty output and "No state file was found"; to verify on the first run.
- The R13-02 gate with a real parsing error (2.1).
- Mutations of `bootstrap/main.tf` and `cd.yml`: the tester may not edit them. The dev's mutations are in `docs/learning/task-14.md` ("Thu pha").
- `pwsh` 7: not on the tester's command list.

Scratch files left by QA (the tester cannot delete files; `build/` is ignored by Git and `check.ps1` does not run them, but please delete them):

- `bootstrap/build/tests/qa14_plan_count.tftest.hcl`
- `bootstrap/build/tests/qa14_parse_probe.tftest.hcl` (already emptied)

## 8. Manual checks for the PO after the deployment

These follow `docs/evidence/task-14.md`, `docs/learning/task-14.md` and `docs/runbook.md` ("CD deployments (Task 14)"). Every `aws` command here only reads; the steps marked **changes AWS** or **changes GitHub** are the owner's. The role, boundary and provider ARNs contain the account ID: never paste them unmasked. Do the prod steps only after R14-01 is fixed.

Local checks:

- [ ] `scripts/check.ps1` (no `-Skip*`): PASS for `terraform test (bootstrap)`, `terraform test (modules/app-iam)`, `terraform test (envs/dev)`, `terraform test (envs/prod)`, `checkov` and `node --test (app)`.
- [ ] `aws sts get-caller-identity`: `Arn` ends with `user/devop2-admin`.

Bootstrap:

- [ ] `terraform plan -out=tfplan` in `bootstrap/` prints `Plan: 16 to add, 1 to change, 0 to destroy.` (state from Task 13) or `Plan: 43 to add, 0 to change, 0 to destroy.` (empty state). The `~` change is `aws_iam_role_policies_exclusive.ci_plan`. The three new ARN outputs show `(sensitive value)`.
- [ ] **changes AWS**: deploy the saved plan; `Apply complete!` shows the same numbers.
- [ ] IAM console: `devop2-workload-boundary` is a customer managed policy; `devop2-ci-apply-dev` and `devop2-ci-apply-prod` each have one trust statement with `StringEquals`, `aud` = `sts.amazonaws.com` and exactly `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:environment:dev` (or `:environment:prod`); `PowerUserAccess` is the only managed policy; the inline policies are `manage-workload-roles`, `protect-bootstrap`, `terraform-state`. `devop2-ci-plan` has `deny-bootstrap-state` and `terraform-state-lock`.
- [ ] The two `aws iam get-role ... --query "Role.AssumeRolePolicyDocument.Statement[].Condition"` commands of the evidence print the same blocks.

Policy simulation (evidence, "Deployment roles and bootstrap resources"; learning note, step 1):

- [ ] `devop2-ci-apply-prod`, `s3:PutBucketPolicy` on the state bucket and on the artifacts bucket: `explicitDeny`; `s3:PutObject` on `<artifacts bucket>/app/prod/app-test.zip`: `allowed`.
- [ ] `devop2-ci-apply-dev`: `iam:CreateRole` on `role/devop2-dev-test` with the boundary context `allowed`, without it `implicitDeny`, on `role/devop2-prod-test` `implicitDeny`; `budgets:ModifyBudget` and `sns:Unsubscribe` `explicitDeny`; `devop2-ci-plan` `s3:GetObject` on `bootstrap/terraform.tfstate` `explicitDeny`.
- [ ] Extra for R14-02 and R14-05 (read-only, for the record): `devop2-ci-apply-dev`, `s3:GetObject` on `<artifacts bucket>/app/prod/app-test.zip` is `explicitDeny`, and `elasticloadbalancing:ModifyLoadBalancerAttributes` on `*` is `allowed` (the dev role can change prod's load balancer).
- [ ] The pasted output contains no unmasked account ID.

GitHub settings (**changes GitHub**):

- [ ] Environment `dev`: no reviewer, deployment branches **Selected branches and tags** with the rule `main`.
- [ ] Environment `prod`: Required reviewers with the owner, "Prevent self-review" off, branch rule `main`.
- [ ] Variables `TF_STATE_BUCKET`, `AWS_PLAN_ROLE_ARN`, `AWS_APPLY_DEV_ROLE_ARN`, `AWS_APPLY_PROD_ROLE_ARN`, `DEV_AUTO_APPLY`; secret `PLAN_ENCRYPTION_KEY` (generated with the PowerShell command of the runbook, never written to a file). Screenshot with the ARN values hidden.

Merge to `main` with `DEV_AUTO_APPLY=true` (prod not built yet):

- [ ] `deploy-dev` shows the deployment to `dev` and ends with `Apply complete!`; with an empty dev state the plan was `Plan: 43 to add, 0 to change, 0 to destroy.`.
- [ ] `plan-prod` is green, its summary says "skipped: prod state is empty", no artifact; `deploy-prod` is skipped and nothing asks for a review.
- [ ] Ctrl+F for the account ID in every summary and log: not found.

Build prod by a manual run, with `DEV_AUTO_APPLY` **off** (the case of R14-01):

- [ ] Set `DEV_AUTO_APPLY` to `false`. **Actions**, **CD**, **Run workflow** on `main`, no input.
- [ ] `deploy-dev` is skipped; `plan-prod` plans a full create of prod (`Plan: 45 to add, 0 to change, 0 to destroy.` with an empty prod state); `deploy-prod` shows **Waiting** with **Review deployments**. If `deploy-prod` shows **Skipped** instead, R14-01 is not fixed: stop and report.
- [ ] Download the artifact `prod-plan`: one file `prod-plan.tar.gz.enc`, first 8 bytes `Salted__`, retention 1 day on the run page. Delete the downloaded files.
- [ ] Approve within one day (R14-06). The log of `deploy-prod` shows the download, the decryption, `terraform init` and the deployment of `tfplan`, no plan step; `Apply complete!` numbers equal the `Plan:` line of `plan-prod`.

Merges while prod runs:

- [ ] With `DEV_AUTO_APPLY=false`, merge a documentation-only change: `deploy-dev` skipped, `plan-prod` reports `No changes.`, `deploy-prod` skipped without a review.
- [ ] Optional (R14-06): two merges a few minutes apart while a `deploy-prod` waits; note whether the newer `plan-prod` waits, runs, or cancels the older job, and send it to the team.

CloudTrail:

- [ ] Event history, `AssumeRoleWithWebIdentity`: one event for `devop2-ci-apply-dev` with the `sub` ending in `:environment:dev`, one for `devop2-ci-apply-prod` with `:environment:prod` (account ID masked, `credentials` block removed).
- [ ] No `AccessDenied` event for the deployment roles; if there is one, note the action (section 7, `PassRole` from `AddRoleToInstanceProfile`).

Teardown at the end of the session:

- [ ] Prod torn down with "Tear down prod (Task 11)", then dev with the "End-of-session checklist"; no load balancer, no running instance and no available NAT gateway with `Project = devop2`.
- [ ] `DEV_AUTO_APPLY` is `false`.

## 9. Round 2 (2026-12-22): fixes for R14-01 to R14-07

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Commits reviewed | `git diff 79535ce..HEAD`, 4 commits, 9 files, 541 insertions, 54 deletions: `47cbb6c` (BA: `docs/backlog/task-13.md`, R14-07), `e1baac4` (R14-01: `cd.yml`, `app/test/cd-workflow.test.js`), `5a18039` (R14-04: `bootstrap/main.tf`, `bootstrap/tests/ci_apply.tftest.hcl`), `27be9fb` (ADR 0005, ADR 0006, `docs/learning/task-14.md`, `docs/runbook.md`). HEAD was `27be9fb`; `git status --short` was empty before QA started. |
| Sections 1-8 | Not changed; they describe round 1 at `d6a1e7d`. Line numbers in this section refer to `27be9fb`. |
| Tools | As in round 1. The tech lead parsed `cd.yml` with PyYAML (valid, ASCII only); the tester did not run Python. |

### 9.1 Commands and main output

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
...
PASS  terraform test (envs/prod)
PASS  tflint --init
PASS  tflint --recursive
PASS  checkov
PASS  node --test (app)

All checks passed.
(exit code 0; run before and after the QA test of 9.6)

PS bootstrap> terraform test -no-color
...
  run "protect_bootstrap_denies_the_account_level_settings"... pass
...
Success! 89 passed, 0 failed.          (82 + 6 QA runs of round 1 + 1 new run, as the learning note says)

PS app> node --test
ℹ tests 119
ℹ pass 119
ℹ fail 0                               (112 as the learning note says, + 7 in qa-task14-cd-conditions.test.js)

PS> checkov --config-file .checkov.yaml --compact --quiet
Passed checks: 179, Failed checks: 0, Skipped checks: 28   (as round 1: no new skip)

PS> checkov -d .github --framework github_actions --compact --quiet
Passed checks: 196, Failed checks: 0, Skipped checks: 0
```

Other checks on `git diff 79535ce..HEAD`: `-G(D-[0-9]{2}|plan[.]md|handoff[.]md|[Dd]ecision [0-9])` and `-G[0-9]{12}` list no file; the positive control `-G(UpdateOpenIDConnectProvider[^T]|1234-5678)` lists 6 files. `git log -S` finds `aws_ce_cost_allocation_tag` only in `bootstrap/` commits and `aws_s3_account_public_access_block` nowhere, so no root needs the two new account-level actions.

### 9.2 R14-01: the job conditions, case by case

Code: `plan-prod` `needs: deploy-dev` at `.github/workflows/cd.yml:158`, `if` at `:159-165`; `deploy-prod` `needs: plan-prod` at `:328`, `if` at `:329-335`.

GitHub documentation, read 2026-12-22:

- [Expressions, status check functions](https://docs.github.com/en/actions/reference/workflows-and-actions/expressions#status-check-functions): "A default status check of `success()` is applied unless you include one of these functions"; `cancelled()` "Returns `true` if the workflow was canceled"; for `always()`, "If you want to run a job or step regardless of its success or failure, use the recommended alternative: `if: ${{ !cancelled() }}`".
- [Workflow syntax, `jobs.<job_id>.needs`](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#jobsjob_idneeds): "If a job fails or is skipped, all jobs that need it are skipped unless the jobs use a conditional expression that causes the job to continue. If a run contains a series of jobs that need each other, a failure or skip applies to all jobs in the dependency chain from the point of failure or skip onwards."
- [Contexts, `needs`](https://docs.github.com/en/actions/reference/workflows-and-actions/contexts#needs-context): only direct dependencies; `needs.<job_id>.result` is `success`, `failure`, `cancelled` or `skipped`; `needs.<job_id>.outputs.<output name>` is a string.
- [Expressions, operators](https://docs.github.com/en/actions/reference/workflows-and-actions/expressions#operators): strings compare without case; operands of different types are turned into numbers.

Both conditions start with `!cancelled()`, a status check function, so no `success()` is added, and each one checks the result of its only direct need. `has_changes` is `${{ steps.plan.outputs.has_changes == 'true' }}`, which GitHub turns into the string `true` or `false`.

| # | Case | `deploy-dev` | `plan-prod` | `deploy-prod` | Expected (backlog) | Round 1 | Now |
|---|---|---|---|---|---|---|---|
| 1 | Push, prod state empty, `DEV_AUTO_APPLY=true` | success | success, "skipped: prod state is empty", `has_changes` `false` | skipped | skipped | pass | pass |
| 2 | Push, prod state empty, `DEV_AUTO_APPLY` off | skipped | success, same message | skipped | skipped | pass | pass |
| 3 | Push, prod deployed with changes, `DEV_AUTO_APPLY=true` | success | success, `true` | waits | waits | pass | pass |
| 4 | Push, prod deployed with changes, `DEV_AUTO_APPLY` off | skipped | success, `true` | **waits** | waits | fail | **pass** |
| 5 | Push, prod deployed, no change (switch on or off) | success or skipped | success, `false` | skipped | skipped | pass | pass |
| 6 | Manual run, prod state empty, `DEV_AUTO_APPLY=true` | success | success, full create, `true` | waits | waits | pass | pass |
| 7 | Manual run, prod state empty, `DEV_AUTO_APPLY` off | skipped | success, full create, `true` | **waits** | waits | fail | **pass** |
| 8 | Manual run on another branch | skipped | skipped | skipped | skipped | pass | pass |
| 9 | `deploy-dev` fails | failure | skipped | skipped | skipped | pass | pass |
| 10 | Run cancelled during `deploy-dev` | cancelled | skipped (`!cancelled()` false) | skipped | skipped | pass | pass |
| 11 | Run cancelled during `plan-prod` | any | cancelled | skipped | skipped | pass | pass |
| 12 | `plan-prod` fails after it wrote `has_changes` (for example a missing `PLAN_ENCRYPTION_KEY`) | any | failure | skipped (`result == 'success'` false) | skipped | pass | pass |
| 13 | `deploy-dev` cancelled alone: a pending job that a newer run's job replaces in the concurrency group `cd-dev` ([concurrency](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-workflow-concurrency)) | cancelled | skipped (result is not `success` or `skipped`) | skipped | skipped | pass only if `cancelled()` is true then (not documented) | pass either way |
| 14 | Repository variables not set | skipped | skipped | skipped | skipped | pass | pass |

Result: **R14-01 is fixed.** Cases 4 and 7, the two failures of round 1 (2.5), now reach the review gate; no case that was right before changed. Case 13 is a small extra gain: the round-1 `!failure() && !cancelled()` of `plan-prod` would have planned prod after a `deploy-dev` that was cancelled alone, if `cancelled()` stays false when only a job is cancelled; the explicit result check skips it whatever `cancelled()` returns. The comments at `cd.yml:147-157` and `:321-327`, ADR 0006 (`:54`, `:56`, `:57`), the runbook table (`docs/runbook.md:133-135`) and the learning note describe the new rule correctly. The runbook explains a red `deploy-dev` (`:190`) but not case 13 (R14-10).

### 9.3 The evaluator in `app/test/cd-workflow.test.js`

Read: `app/test/cd-workflow.test.js:402-697` (`tokenize`, `evaluate`, `needsOf`, `ancestorsOf`, `simulate` and 5 tests), and the exact condition strings in the tests "plan-prod plans with the read-only role ..." and "deploy-prod waits in the prod environment ...".

| Point | Model in the dev's test | GitHub documentation | Conclusion |
|---|---|---|---|
| Default `success()` | Added when the expression has no call to `success`, `always`, `cancelled`, `failure` | Same | Correct |
| `success()` of a job | Every ancestor (direct or not) has `success` | The chain rule of `needs` | Correct; the test "the simulation reproduces the skip through the chain ..." reproduces R14-01 with the round-1 condition |
| `failure()` | Some ancestor has `failure` | "returns `true` if any ancestor job fails" | Correct |
| `cancelled()` | Some ancestor ended `cancelled` | "if the workflow was canceled" | Same results while a cancelled job means a cancelled run, which is what the scenarios mean ("cancelled means the run was cancelled during that job"). A job cancelled alone (case 13) is not modelled. No effect on the current conditions, because they also check `needs.<job>.result` |
| `needs` | Direct needs only | Same | Correct |
| `==`, `!=` | `String(a).toLowerCase() === String(b).toLowerCase()` | Case-insensitive for strings; different types are turned into numbers (`true == 'true'` is false) | Same results for `cd.yml`, where every operand is a string (contexts, outputs, literals); would differ for a Boolean or number literal |
| Precedence, `!`, parentheses | `!` above `==` above `&&` above `||` | Operator table | Correct; self-test "the expression evaluator follows the operators ..." |
| `has_changes` | An input of the scenario (`prodChanges`) | The state step, the plan step condition and the output expression decide it | Not evaluated from `cd.yml`; "prod torn down" and "no prod change" are the same input. The dev's test "plan-prod skips the plan on an empty prod state, except in a manual run" reads that logic as text |

No assertion of the dev's tests claims something that the documentation contradicts, and every expected result matches the backlog. The simplifications are R14-08 (info); the QA test of 9.6 covers them.

### 9.4 R14-02 to R14-07

| ID | Fix | Check | Status |
|---|---|---|---|
| R14-02 (minor) | ADR 0006 `:36` (the prefix limits IAM only), `:65` (new Consequence "Dev and prod share one account", with `elasticloadbalancing:ModifyLoadBalancerAttributes`, the two ways to close it, and what limits it today), Alternatives (one account per environment); learning note, paragraph "Dev và prod chung một account" and interview question 3 | Read; matches round 1 (2.3, row 8) | Fixed |
| R14-03 (info) | ADR 0006 `:68`: role paths, no escalation, uniqueness of names across paths "to verify", the optional Deny on paths other than `/` | Read | Documented; no code change (optional in round 1) |
| R14-04 (info) | `bootstrap/main.tf`, `protect-bootstrap`: `kms:CreateGrant`, `kms:RetireGrant`, `kms:RevokeGrant` in `DenyAlertKeyChanges` (`:719-737`); `iam:UpdateOpenIDConnectProvider` in `DenyOidcProviderChanges` (`:808-825`); new `DenyAccountPublicAccessBlockChanges` with `s3:PutAccountPublicAccessBlock` on `"*"` (`:826-838`) and `DenyCostAllocationTagChanges` with `ce:UpdateCostAllocationTagsStatus` on `"*"` (`:839-847`). Tests: `ci_apply.tftest.hcl`, runs `protect_bootstrap_holds_only_plain_deny_statements` (9 statements; `"*"` only for the two account-level actions, alone in their statement), `protect_bootstrap_denies_changes_to_the_alerts_the_parameter_and_the_budget` (grant actions), `protect_bootstrap_denies_changes_to_the_ci_roles_and_the_oidc_provider` (Update action; no IAM statement on `"*"`), new `protect_bootstrap_denies_the_account_level_settings` (exact actions; no match with `s3:PutBucketPublicAccessBlock`, object actions, `s3:ListBucket`, `ce:GetCostAndUsage`). QA runs `qa_no_deny_statement_has_a_condition` and `qa_no_deny_blocks_the_reads_of_the_roots` still pass with the new statements | Action names checked in the Service Authorization Reference (below) | Fixed. `kms:TagResource` and `kms:UntagResource` were not added; accepted, because the key policy (`bootstrap/main.tf:72-99`) has no tag condition |
| R14-05 (info) | ADR 0006 `:67`: a boundary role can trust any principal, the dev role can read `app/prod/*` through one, the risk and the per-environment boundary that would close it | Read | Accepted and documented |
| R14-06 (info) | Runbook `:176` (approve within one day, then run again) and `:179` (concurrency behavior "to verify"); ADR 0006 `:71`, `:73`; learning note, step 6.4 | Read | Documented; the concurrency behavior stays for the PO's first case with two merges (section 8) |
| R14-07 (info) | ADR 0005 `:33` and `docs/backlog/task-13.md:45` describe the pattern `[0-9]{4}-?[0-9]{4}-?[0-9]{4}` and the form `1234-5678-9012` | `git diff <empty tree> HEAD --stat "-G(every 12-digit\|run of 12 digits\|every run of 12)"` lists only `docs/qa/review-task-13.md` and this file, which are records | Fixed |

Action names for R14-04 (Service Authorization Reference and S3 User Guide, read 2026-12-22):

- [IAM](https://docs.aws.amazon.com/service-authorization/latest/reference/list_awsidentityandaccessmanagementiam.html): `UpdateOpenIDConnectProvider` exists ("update the context provider and IAM Identity Center configuration of an existing IAM OpenID Connect (OIDC) provider resource"), resource type `oidc-provider*`, access level Write. With it the Deny names every write on `oidc-provider` except the create action.
- [AWS KMS](https://docs.aws.amazon.com/service-authorization/latest/reference/list_awskeymanagementservice.html): `CreateGrant` ("You can use grants to add permissions without changing the key policy or IAM policy"), `RetireGrant` and `RevokeGrant`, each with resource type `key*`, access level Permissions management.
- [Amazon S3](https://docs.aws.amazon.com/service-authorization/latest/reference/list_amazons3.html): the only actions whose name contains `AccountPublicAccessBlock` are `GetAccountPublicAccessBlock` and `PutAccountPublicAccessBlock`; both list no resource type. **There is no action `s3:DeleteAccountPublicAccessBlock`.** The [S3 User Guide, "Account operations and permissions"](https://docs.aws.amazon.com/AmazonS3/latest/userguide/using-with-s3-policy-actions.html) maps the account-level `DeletePublicAccessBlock` and `PutPublicAccessBlock` to `s3:PutAccountPublicAccessBlock`, and says the `Resource` of account operations must be `"*"`. So the one Deny blocks both turning off and removing the setting.
- [AWS Cost Explorer Service](https://docs.aws.amazon.com/service-authorization/latest/reference/list_awscostexplorerservice.html): `UpdateCostAllocationTagsStatus` lists no resource type, so `"*"` is right. The table of API operations maps this operation to two IAM actions, `ce:UpdateCostAllocationTagsStatus` and `aws-portal:ModifyBilling` (R14-11).

### 9.5 New findings

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R14-08 | info | `app/test/cd-workflow.test.js:402-697` | The dev's evaluator compares with `String()` instead of GitHub's loose equality, models `cancelled()` as "an ancestor ended cancelled", and takes `has_changes` as an input instead of evaluating the state step, the plan step condition and the output expression. None of this changes a result for the current `cd.yml` (9.3). | None. `app/test/qa-task14-cd-conditions.test.js` evaluates the same conditions with the documented coercions, a job cancelled alone, and `has_changes` from `cd.yml`. |
| R14-09 | info | `docs/learning/task-14.md:46`, `:56` | "Sửa từ QA Task 14 (`docs/qa/review-task-14.md`, vòng 3)" and "Sau vòng 3": the QA review has round 1 (sections 1-8) and this round 2; "vòng 3" is the dev's own count. The total `node --test` 112 is right for the dev's commit; with the 7 QA tests of round 2 it is 119. | At the start of the next task: write "QA vòng 1" (or drop the round), and update the total if the note keeps totals. |
| R14-10 | info | `docs/runbook.md:190` | The runbook explains that a red `deploy-dev` skips `plan-prod` and `deploy-prod`. A `deploy-dev` that the concurrency group `cd-dev` cancels (case 13) also skips both jobs of that run; the newer run carries the later commit, so nothing is lost, but the PO may wonder why prod was not planned. | Optional: one sentence in the same bullet. |
| R14-11 | info | `bootstrap/main.tf:839-847` | The Cost Explorer table of API operations lists `aws-portal:ModifyBilling` next to `ce:UpdateCostAllocationTagsStatus` for `UpdateCostAllocationTagsStatus`. If the call needs both, the Deny is enough; if an account still evaluates only the legacy `aws-portal` action, it is not, and `PowerUserAccess` allows `aws-portal:*`. Not resolved from the documentation. The impact is low: the tag status changes cost reports only, not the alarms or the budget. | None required. Optional: the simulator step in 9.7, or a Deny of `aws-portal:ModifyBilling` on `"*"` (no deployment changes billing settings). |

### 9.6 QA test added

| File | Tests | Covers |
|---|---|---|
| `app/test/qa-task14-cd-conditions.test.js` | 7: "QA evaluator: the documented operators, coercions and the default success()"; "QA: cd.yml is read as the job chain deploy-dev, plan-prod, deploy-prod"; "QA: every combination of trigger, branch, switch, prod state, job outcome and variables matches the backlog"; "QA: the cases of R14-01, one by one"; "QA: a job cancelled alone (for example by the concurrency group) starts no later job, whatever cancelled() returns"; "QA: has_changes is the string true only when the plan step ran and found changes"; "QA positive control: the conditions before the fix break the backlog in the R14-01 cases" | An evaluator written apart from the dev's, with GitHub's loose equality, falsy values, string casts and the default `success()`. It reads the three job conditions, the `needs`, the plan step condition and the `has_changes` output expression from `cd.yml`, models only the bash of the state step, and compares 3840 combinations (push or manual run; `main` or another branch; `DEV_AUTO_APPLY` `true`, `TRUE`, `false` or unset; prod empty, unchanged or changed; `deploy-dev` and `plan-prod` succeed, fail, end with a cancelled run or are cancelled alone; each variable unset; `cancelled()` true or false after a job-only cancel) with expectations written from the backlog. The positive control runs the round-1 conditions (from `79535ce`) and requires that every difference is either R14-01 (cases 4 and 7 of 9.2) or case 13 |

The file passes on the current code (`node --test test/qa-task14-cd-conditions.test.js`: 7 pass, 0 fail). Its positive control shows it fails for the round-1 conditions. No code change was needed. Scratch files: none in this round; the two files listed in section 7 no longer exist.

### 9.7 Additions to the PO checklist (section 8)

The note "Do the prod steps only after R14-01 is fixed" no longer applies: R14-01 is fixed by reading and by tests. The live proof is the step of section 8 that builds prod by a manual run with `DEV_AUTO_APPLY` **off**, which stays as written. Add:

- [ ] With prod deployed and `DEV_AUTO_APPLY=false`, merge a pull request that changes prod (case 4 of 9.2). Expected: `deploy-dev` **Skipped**, `plan-prod` green with a `Plan:` line that has changes, `deploy-prod` **Waiting** with **Review deployments**. If it shows **Skipped**, stop and report. Approve it, or reject it if prod should not change (rejecting changes nothing in AWS).
- [ ] Policy simulation for R14-04 (read-only; account ID masked in the evidence), with the role ARN of `devop2-ci-apply-dev`:
  - `aws iam simulate-principal-policy --policy-source-arn <dev role ARN> --action-names s3:PutAccountPublicAccessBlock ce:UpdateCostAllocationTagsStatus --query "EvaluationResults[].[EvalActionName,EvalDecision]" --output text`: both `explicitDeny`.
  - The same command with `--action-names kms:CreateGrant --resource-arns <alert key ARN>`: `explicitDeny`.
  - The same command with `--action-names iam:UpdateOpenIDConnectProvider --resource-arns <OIDC provider ARN>`: `explicitDeny`.
  - For the record (R14-11): `--action-names aws-portal:ModifyBilling`: note the decision; `allowed` is expected and is no failure of this task.
- [ ] After two merges a few minutes apart with `DEV_AUTO_APPLY=true` (optional, case 13): if the older run's `deploy-dev` shows **Cancelled**, its `plan-prod` and `deploy-prod` are **Skipped**, and the newer run plans prod.

### 9.8 Not checked in round 2, and why

- GitHub itself: whether `cancelled()` is true after a job-only cancel, and whether a `deploy-prod` that waits for review holds the concurrency group `cd-prod`. The conditions do not depend on the first (9.2, case 13); the second is in the PO checklist (section 8).
- The IAM policy simulator for the new Deny statements (no AWS credentials for the tester); in 9.7.
- Whether `UpdateCostAllocationTagsStatus` needs both IAM actions (R14-11).
- Mutations of `cd.yml` and `bootstrap/main.tf` (the tester may not edit them); the dev's mutations are in the learning note ("Thu pha"), and the positive control of 9.6 runs the round-1 conditions instead.
- `pwsh` 7 and PyYAML: not on the tester's command list (the tech lead parsed `cd.yml` with PyYAML).

Conclusion of round 2: R14-01 (major) and R14-02 (minor) are fixed; R14-03 to R14-07 are fixed or documented as the round-1 recommendations allowed; the new findings R14-08 to R14-11 are info only. **VERDICT: PASS**
