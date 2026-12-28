# QA review: fixes for the final audit (R1 to R4)

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Date | 2026-12-24 |
| Branch | `task-16-wrap-up`, compared with `9294cdd` |
| Commits reviewed | `git log --oneline 9294cdd..HEAD`: 19 commits, `93f425d` to `4341f51`; `git diff --stat 9294cdd..HEAD`: 77 files, 2012 insertions, 500 deletions (section 1.1). HEAD was `4341f51`; `git status --short` was empty before QA started. |
| Reviewed against | The four audit reports (`.terraform/audit/R1-network-alb-monitoring.md`, `R2-compute-app-iam.md`, `R3-bootstrap-iam.md`, `R4-workflows-scripts.md`, not in Git); the tech lead's decision for each finding (assignment of this review); `docs/conventions.md`; `docs/qa/review-task-16.md` |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked); TFLint 0.66.0 with ruleset AWS 0.50.0; Checkov 3.4.15; Node.js v26.15.1; Windows PowerShell 5.1. GitHub Actions, GitHub and AWS were not used (no push, no credentials for the tester). |

Line numbers refer to the files at `4341f51`, and to the QA files at the QA commits.

Severity scale, as in `docs/qa/review-task-02.md`:

- **blocker**: wrong or insecure behavior, or a broken quality gate. Fix before the pull request merges or before anything is deployed.
- **major**: a requirement from the backlog, the plan or the conventions is missing or unproven. Fix before the task is marked done.
- **minor**: a gap in code, tests, validation or documentation with low risk. Fix at the start of the next round.
- **info**: an observation or a question. No change required.

## Summary

- No blocker and no major finding. Two minor findings (RA-01, RA-02) and four info findings (section 6).
- Every audit finding has its fix as the tech lead decided it (section 4). Every code fix has a test that fails without the fix: 19 mutation runs were made, and each one failed the tests that guard it (section 2.3). Two wiring cases were checked by reading the assertions instead (section 2.3, last table).
- **RA-01:** the descriptions of the outputs `ci_plan_role_arn`, `ci_apply_dev_role_arn` and `ci_apply_prod_role_arn` (`bootstrap/outputs.tf:26`, `:32`, `:38`) still say "Store it only in the GitHub repository variable ...". R4-03 moved the role ARNs to repository secrets.
- **RA-02:** `docs/conventions.md:81` still says "CI role ARNs live in GitHub repository variables", and `AGENTS.md`, section 7, line "Secret", repeats it.
- `scripts/check.ps1` (full, no `-Skip*`) exits 0 with every step PASS, before and after the QA tests (section 2.1). Checkov: 179 passed, 0 failed, 28 skipped, as in Task 16. `node --test`: 199 passed before QA, 206 after. No new Checkov skip.
- Regressions: none found. The low-healthy-hosts alarm is wired the same way in dev and prod, `depends_on` on the module outputs creates no cycle (`terraform validate` in `envs/dev` and `envs/prod`), the retry loop is correct bash under `set -euo pipefail`, the boundary and bucket policy statements are well formed and deny no normal request, the three budget notifications are distinct, every job still skips while `TF_STATE_BUCKET` is unset, `deploy-dev` still needs `DEV_AUTO_APPLY`, no `if:` reads a secret, every `::stop-commands::` block resumes on every exit path, and the three workflows parse (section 3).
- Documents: no committed document outside `docs/qa/` names `unhealthy-hosts` as a current alarm, says that a pull request or drift plan takes the lock, or says that `encrypt = true` gives SSE-KMS. Apart from RA-01 and RA-02, none tells the owner to set the role ARNs as variables. The evidence counts 43 / 43 / 45 are unchanged, because no fix adds or removes a resource (section 3.3).
- QA added 3 test files with 10 runs and tests, all passing (section 5).

## 1. Commits and files

### 1.1 Commits

| Commit | Message (shortened) | Audit finding |
|---|---|---|
| `93f425d` | fix(monitoring): alarm on too few healthy targets instead of any unhealthy target | R1-01, R1-03 (code comment) |
| `e2000c3` | docs(monitoring): describe the low-healthy-hosts alarm in the runbook drills, the task 12 note and the architecture | R1-01, R1-03 |
| `d583ae4` | fix(network,alb): let the load balancer wait for the internet gateway route and the group and scaling policy wait for the listener | R1-02, R2 S2 |
| `ca39458` | fix(bootstrap): allow kms:Decrypt through S3 in the workload boundary | R2-01 |
| `fe9a1e8` | fix(compute): retry the release download up to 5 times, 10 seconds apart | R2-02 |
| `aff1a97` | fix(backend): drop encrypt from the S3 backend blocks | R3-01 |
| `e5b12f6` | feat(bootstrap): email the budget subscriber at 100 percent of the actual cost too | R3-02 |
| `5f812c6` | docs(bootstrap): say that the owner and repository IDs never change | R3-04 |
| `b312fbb` | fix(secure-bucket): deny every request that comes through an S3 access point | R3 suspected access point path |
| `eea0aeb` | docs(runbook): name the state encryption check by its S3 call | R3-01 |
| `3ea62a8` | docs(evidence): match evidence 02, 07, 09, 10, 12 and 16 to the audit fixes | R1-01, R2-02, R3-01, R3-02, access points |
| `4bbf0a7` | fix(ci): read role ARNs from secrets, plan pull requests and drift without the state lock, and pause workflow commands while Terraform prints | R4-01, R4-03, R4-04, hardening |
| `5132db6` | fix(scripts): judge every gh call by its exit code under Windows PowerShell 5.1 | R4-05, R1-01 (issue text) |
| `a3eac31` | docs(learning): explain the role ARN secrets, the plans without a state lock, the paused workflow commands and the release download retries | R4-01, R4-03, R2-02 |
| `d2761bb` | docs(ci): describe the role ARN secrets, every skip of the plan job, the plans without a state lock, the recovery after a cancelled deployment and the authenticated alert confirmation | R4-02, R4-03, R4-06, R4-07, R3-03 |
| `6b2a451` | docs(runbook): every build from an empty state may send one low-healthy-hosts ALARM | R1-01, R3-01, R4-08 |
| `140b280` | docs(backlog): align backlogs 02 and 12 to 15 with the audit fixes | all |
| `6968c04` | docs(evidence): role ARNs as secrets, the variable last, lock-free plans, no cancelled deploys and the CLI subscription confirm in evidence 12 to 16 | R4-01, R4-02, R4-03, R3-03 |
| `4341f51` | docs(runbook): create the environments and secrets before TF_STATE_BUCKET | R4-03 |

### 1.2 Files

| File | How reviewed |
|---|---|
| `modules/monitoring/main.tf`, `variables.tf`, `outputs.tf`, `README.md`; `envs/dev/main.tf:132-145`, `envs/prod/main.tf:132-145`, both `outputs.tf:76-79` | Diff read; mutations T-M1 (section 2.3); README read against the CloudWatch missing-data page and the ALB health check page (2.2) |
| `modules/network/outputs.tf:11-27`, `modules/alb/outputs.tf:21-41` | Diff read; mutations N-M5, N-M6; `terraform validate` in both roots |
| `bootstrap/main.tf:150-194` (budget), `:372-475` (boundary), `:286-295` (plan role comment); `bootstrap/variables.tf:65`; `bootstrap/terraform.tf`; `envs/*/terraform.tf` | Diff read; mutations T-M3 to T-M5, N-M7; Terraform 1.17.3 S3 client source read (2.2) |
| `modules/secure-bucket/main.tf:48-98` | Diff read; mutations T-M2a, T-M2b |
| `modules/compute/templates/user_data.sh.tftpl:30-52` | Read as bash against the bash manual (3.1); mutations N-M16, N-M17 |
| `.github/workflows/ci.yml`, `cd.yml`, `drift.yml` | Read in full; mutations N-M8 to N-M13, N-M15; parsed by Checkov's `github_actions` framework (2.1) |
| `scripts/create-task-issues.ps1:227-305` | Diff read; mutation N-M14 |
| `app/test/backend-config.test.js`, `module-ordering.test.js`, `workflow-hardening.test.js`, `pipeline-docs.test.js`, `create-task-issues.test.js` and the changed existing workflow tests | Read; each one ran unchanged against mutated source text (2.3) |
| `docs/runbook.md` (sections "Backend configuration file", "CI plans for pull requests (Task 13)", "CD deployments (Task 14)", "A deployment job was cancelled or timed out (Task 16)", "Incident drills (Task 10)", "Alert topic and alarms (Task 12)", "Handling drift (Task 15)"), ADR 0002, 0005, 0006, 0009, `docs/architecture.md`, evidence 02, 07, 09, 10, 12 to 16, learning notes 02, 03, 09, 11 to 15, backlogs 02, 12 to 15 | Read against the code and the sources of 2.2; QA scan of every published file (5) |

## 2. Commands and main output

### 2.1 Quality gate and parsers

From the repository root, at `4341f51` before QA, and again at `cc6e4ab` with the QA tests and this review committed (the scratch files of section 5 present and emptied):

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
...
PASS  terraform test (modules/secure-bucket)
PASS  terraform init (modules/security)
PASS  terraform validate (modules/security)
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
(exit code 0, both runs; the tool shows only the end of the Summary)

PS> checkov --config-file .checkov.yaml --compact --quiet
terraform scan results:
Passed checks: 179, Failed checks: 0, Skipped checks: 28   (before and after QA)

PS app> node --test --test-reporter=tap
# tests 199   # pass 199   # fail 0         (before QA)
# tests 206   # pass 206   # fail 0         (after QA: + 7 in qa-final-audit.test.js)

PS envs\dev> terraform validate
Success! The configuration is valid.
PS envs\prod> terraform validate
Success! The configuration is valid.

PS> checkov -f .github/workflows/ci.yml --framework github_actions --compact
github_actions scan results:
Passed checks: 304, Failed checks: 0, Skipped checks: 0
PS> checkov -f .github/workflows/cd.yml --framework github_actions --compact
Passed checks: 364, Failed checks: 0, Skipped checks: 0
PS> checkov -f .github/workflows/drift.yml --framework github_actions --compact
Passed checks: 276, Failed checks: 0, Skipped checks: 0
```

The Checkov `github_actions` runs show that the three workflows parse as YAML; they are not part of `check.ps1`.

### 2.2 Sources read on 2026-12-24

- GitHub docs, [workflow cancellation reference](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-cancellation), step 4: `SIGINT` to the entry process of the step (`bash` for `run`), `SIGTERM` after 7500 ms, the process tree killed after 2500 ms more. The runbook section "A deployment job was cancelled or timed out (Task 16)" and ADR 0005 say the same.
- GitHub docs, [using conditions to control job execution](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-jobs-with-conditions): a skipped job reports "Success" and "will not prevent a pull request from merging, even if it is a required check" (R4-06).
- GitHub docs, [workflow commands](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-commands), "Stopping and starting workflow commands": a random token per run, resumed with `::{token}::`.
- actions/runner source, `src/Runner.Worker/ActionCommandManager.cs` (main): `_stopProcessCommand` and `_stopToken` are fields of the job's command manager, so commands stay off in later steps until the token arrives, and a token longer than 6 characters is added to the secret masker. `src/Runner.Common/ActionCommand.cs`, `TryParseV2`: `message.TrimStart()` before the `::` check, so a value line with leading spaces can be a command. Both support the hardening and the comments in `ci.yml:176-183`.
- AWS CLI reference, [`sns confirm-subscription`](https://docs.aws.amazon.com/cli/latest/reference/sns/confirm-subscription.html): `--topic-arn`, `--token` ("short-lived"), `--authenticate-on-unsubscribe`; with `true` and a signed request only the topic owner and the subscription owner can unsubscribe (R3-03).
- AWS Budgets API reference, [CreateBudget](https://docs.aws.amazon.com/aws-cost-management/latest/APIReference/API_budgets_CreateBudget.html): "A budget can have up to five notifications"; errors `CreationLimitExceededException` and `DuplicateRecordException` (R3-02).
- IAM User Guide, [IAM and AWS STS quotas](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_iam-quotas.html): a customer managed policy holds at most 6,144 characters, white space not counted (R2-01).
- ELB User Guide, [health checks for Application Load Balancer target groups](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html): "Each load balancer node checks the health of each target"; a target is health-checked only after "its target group [is specified] in a listener rule"; deregistering a target decreases `HealthyHostCount`. This supports `Maximum` of `HealthyHostCount` as the count that every node sees (R1-01) and the wait for the listener (R2 S2).
- GNU Bash manual, [Bourne Shell Builtins](https://www.gnu.org/software/bash/manual/html_node/Bourne-Shell-Builtins.html), `trap`: the `ERR` trap is not executed for a command "immediately following an until or while reserved word" or "part of the test following the if", "the same conditions obeyed by the errexit (-e) option"; `exit` runs only the `EXIT` trap.
- Terraform v1.17.3 source, [`internal/backend/remote-state/s3/client.go`](https://raw.githubusercontent.com/hashicorp/terraform/v1.17.3/internal/backend/remote-state/s3/client.go): `put()` and `lockWithFile()` set `ServerSideEncryption = "AES256"` only when `serverSideEncryption` (`encrypt`) is true and no `kms_key_id` or customer key is set (R3-01).
- Provider v6.75.0 docs, [`aws_iam_policy`](https://raw.githubusercontent.com/hashicorp/terraform-provider-aws/v6.75.0/website/docs/r/iam_policy.html.markdown): `description` "Forces new resource" (RA-05).

### 2.3 Mutations

The tester profile may not write outside `tests/`, `app/test/` and `docs/qa/` (an attempt to edit `modules/monitoring/main.tf` was refused: "Blocked by a permission rule ... Source: subagent-profile"). No source file was changed. Two methods were used instead, so the original bytes stayed in place and nothing had to be restored:

- **Node tests (N-M):** the preload `docs/qa/scratch/mutate.js` replaces `fs.readFileSync` for one repository file and applies one text change from `docs/qa/scratch/mutation.json`; the unchanged test files then run in the same process: `node --test --test-isolation=none --require ../docs/qa/scratch/mutate.js test/<file>.test.js` in `app/`. The preload throws if the text to change is not found, and prints how often the file was read with the mutation.
- **Terraform tests (T-M):** a copy of the module under `tests/mutant_*` (identical to the source: `git diff --no-index --stat` printed nothing for `modules/monitoring/main.tf` and `modules/secure-bucket/main.tf`; the bootstrap copy holds the budget and boundary resources verbatim), and a test file `tests/zz_mutant_*.tftest.hcl` with the original assertions copied unchanged plus `module { source = "./tests/mutant_*" }`. Each copy first passed unchanged (2 passed, 0 failed in all three), then was mutated.

After the runs, `git status --short --untracked-files=all` listed only untracked scratch files (section 5) and no modified tracked file.

| ID | Fix | Mutation | Tests that failed | Result |
|---|---|---|---|---|
| T-M1 | R1-01 | copy of `modules/monitoring/main.tf`: metric `UnHealthyHostCount`, operator `LessThanOrEqualToThreshold`, `treat_missing_data = "breaching"` | copied runs of `monitoring.tftest.hcl`: `four_alarms_on_the_right_metrics` (metric) and `names_thresholds_and_missing_data` (missing data, operator, `alarms` output): 4 assertions, 0 passed, 2 failed | caught |
| N-M5 | R1-02 | `modules/network/outputs.tf`: `depends_on` of `public_subnet_ids` removed | `module-ordering.test.js` "public_subnet_ids waits for the public route and the route table associations" | caught |
| N-M6 | R2 S2 | `modules/alb/outputs.tf`: `depends_on` of `target_group_arn_suffix` removed | `module-ordering.test.js` "the target group outputs wait for the listener" | caught |
| T-M4 | R2-01 | bootstrap copy: `kms:ViaService = "s3.amazonaws.com"` | copied run of `ci_apply.tftest.hcl` (statement count = 1) and QA ViaService assertion | caught |
| T-M5 | R2-01 | bootstrap copy: statement `DecryptReleasesThroughS3` removed | copied run of `ci_apply.tftest.hcl`: exact action set and statement count | caught |
| N-M16 | R2-02 | template: `attempt=$((attempt + 1))` becomes `((attempt++))` | `qa-final-audit.test.js`: "no arithmetic command that set -e would stop at", "set -euo pipefail and the ERR trap ..." | caught |
| N-M17 | R2-02 | template: `max_attempts=5` becomes `3` | `qa-final-audit.test.js`: loop layout test and the attempt model (3 downloads, 2 sleeps instead of 5 and 4) | caught |
| N-M7 | R3-01 | `envs/prod/terraform.tf`: `encrypt = true` added | `backend-config.test.js`, both prod tests | caught |
| T-M3 | R3-02 | bootstrap copy: the new `ACTUAL` 100 % notification becomes `FORECASTED` (Terraform merges it with the existing block, 2 notifications) | copied run of `bootstrap.tftest.hcl`: count = 3 and the `ACTUAL` 100 % assertion | caught |
| T-M2a | access points | secure-bucket copy: `Null` value `"true"` (would deny every normal request) | copied `secure_defaults` access point assertion; QA condition assertion | caught |
| T-M2b | access points | secure-bucket copy: statement `DenyAccessPoints` removed | copied `secure_defaults`: access point assertion and "exactly two statements"; QA condition assertion | caught |
| N-M8 | R4-01 | `ci.yml`: `-lock=false` becomes `-lock-timeout=60s` | `qa-task13-ci-workflow.test.js` "the plan job runs bash ..."; `workflow-hardening.test.js` "the plans of pull requests and of the drift check take no lock ..." | caught |
| N-M9 | R4-01 | `drift.yml`: `-lock=false` becomes `-lock-timeout=5m` | `drift-workflow.test.js` "the plan uses -detailed-exitcode ..."; `workflow-hardening.test.js` (lock); `qa-final-audit.test.js` (contradiction scan) | caught |
| N-M10 | R4-03 | `cd.yml`: `secrets.AWS_APPLY_PROD_ROLE_ARN` becomes `vars.` | `cd-workflow.test.js` (2), `workflow-hardening.test.js` (2), `qa-final-audit.test.js` (1) | caught |
| N-M11 | R4-03 | `cd.yml`: `vars.DEV_AUTO_APPLY == 'true' &&` removed from `deploy-dev` | 8 tests in `cd-workflow.test.js`, `qa-task14-cd-conditions.test.js`, `workflow-hardening.test.js`, `qa-final-audit.test.js` | caught |
| N-M15 | R4-04 | `cd-workflow.test.js` text: a line with a literal 40-character SHA appended | `workflow-hardening.test.js` "no test hard-codes a 40-character commit SHA ..." | caught |
| N-M14 | R4-05 | `create-task-issues.ps1`: `gh auth status` called without `Invoke-NativeCommand` | `create-task-issues.test.js` "every gh call runs through the helper ..." | caught |
| N-M12 | hardening | `cd.yml`, `deploy-dev` plan step: `exit "${exit_code}"` moved before the resume line | `workflow-hardening.test.js` "every step that prints Terraform output turns workflow commands off ..." ("no exit before the resume") | caught |
| N-M13 | hardening | `cd.yml`, `deploy-dev` plan step: `|| exit_code=$?` removed | `workflow-hardening.test.js` (exit code caught); `cd-workflow.test.js` "deploy-dev runs in the dev environment ..." | caught |

Checked by reading the assertion, not run:

| Fix | Mutation | Why it fails |
|---|---|---|
| R1-01 root wiring | `envs/dev/main.tf`: `min_healthy_hosts = 2` instead of `var.asg_min_size` | Run `healthy_host_minimum_follows_asg_min_size` (`envs/dev/tests/monitoring_wiring.tftest.hcl:136-148`) sets `asg_min_size = 3` and expects threshold 3. Without the argument the plan fails: `min_healthy_hosts` has no default (`modules/monitoring/variables.tf:51-59`). A copy of a root module needs every module path rewritten, so it was not built. |
| R2-02 in the Terraform tests | `max_attempts=3`, or no loop | `modules/compute/tests/compute.tftest.hcl:231-263` matches the literal lines `max_attempts=5`, the `until` line and exactly one `aws s3 cp `; a copy of the compute module (5 files, about 700 lines) was not built. The node mutations N-M16 and N-M17 cover the same template. |

## 3. Checks of the assignment

### 3.1 Regressions

| Check | Result |
|---|---|
| New alarm in dev and prod: threshold wiring | Both roots pass `min_healthy_hosts = var.asg_min_size` (`envs/dev/main.tf:144`, `envs/prod/main.tf:144`); `compare envs (dev, prod)` passes, so the top-level files are equal apart from the backend key. Tests: dev runs `dev_alarms_names_and_topic` (threshold 2) and `healthy_host_minimum_follows_asg_min_size` (threshold 3); prod run `prod_alarms` (threshold 2, `LessThanThreshold`). Outputs: `alarm_names` keys and descriptions updated in both roots (`outputs.tf:76-79`); `module.monitoring.alarms` now carries the operator, threshold and missing-data rule. Pass |
| Drill docs, Task 10 and Task 12 | Drill 1 now expects an ALARM and an OK email of `devop2-dev-low-healthy-hosts` (runbook, "Drill 1", last paragraph; `docs/evidence/task-10.md:66`); drills 2 and 3 expect none (RA-06). The alarm drill keeps `ReplaceUnhealthy` suspended, expects the ALARM 2 to 3 minutes after the stop and the OK after the start, and a possible second pair after the resume (runbook, "Alarm drill"; `docs/evidence/task-12.md`; `docs/learning/task-12.md` step 3). This matches the alarm (2 periods of 60 s, `Maximum` below 2) and the ELB health check (10 s, 2 checks). Pass |
| `depends_on` on module outputs: no cycle | `public_subnet_ids` waits for `aws_route.public` and `aws_route_table_association.public`, which depend on the gateway, the VPC and the subnets only; the target group outputs wait for `aws_lb_listener.http`, which depends on the load balancer and the target group. Nothing in the modules reads the roots back. `terraform validate` succeeds in both roots, and the root tests, which build the full graph, pass. Pass |
| User data loop under `set -euo pipefail` | The download is the condition of `until`, so a failure neither stops the script nor runs the `ERR` trap (bash manual, 2.2). The counter grows by the assignment `attempt=$((attempt + 1))`, whose status is 0, not by `((attempt++))`, which returns 1 when its value is 0. `[ ... -ge ... ]` is the test of an `if`. The fifth failure logs `release download failed 5 times, giving up` and runs `exit 1`, the only `exit` of the script, which skips the `ERR` trap and fails the boot. 5 downloads and 4 sleeps of 10 s at most (QA model test). `$attempt`, `$max_attempts` and `$((` are not `${`, so `templatefile` leaves them alone; the compute test reads the rendered lines. Pass |
| Boundary statement | JSON from `jsonencode()`; `Action` `kms:Decrypt` only; `Resource` `arn:<partition>:kms:<region>:<account>:key/*`; `StringEquals` on `kms:ViaService = s3.<region>.amazonaws.com` and `kms:CallerAccount = <account>`, both keys named in the AWS KMS condition key list cited in `modules/app-iam/README.md:29`. The policy has 5 statements and stays far below 6,144 characters (QA run). It grants nothing by itself. Pass |
| Bucket policy `Null` condition | `Null` `s3:DataAccessPointArn = "false"` matches only requests that carry the key, that is requests through an access point; a request to the bucket endpoint, from Terraform, the CI roles or the instances through the gateway endpoint, has no such key and is not denied. Both statements are conditioned Deny statements (QA run); mutation T-M2a shows that `"true"` would be caught. Pass |
| Budget notification blocks | Three blocks: `ACTUAL` 80, `ACTUAL` 100, `FORECASTED` 100, all `GREATER_THAN`, `PERCENTAGE`, one email subscriber; distinct, at most 5 (CreateBudget, 2.2; QA run). Pass |
| Workflow `if:` after the secret change | Every job that assumes a role has `vars.TF_STATE_BUCKET != ''` as a top-level `&&` term, so it skips while the variable is unset: `ci.yml` `plan`, `cd.yml` `deploy-dev`, `plan-prod`, `deploy-prod`, `drift.yml` `drift`. `deploy-dev` keeps `vars.DEV_AUTO_APPLY == 'true'`. No job or step `if:` reads `secrets.` (QA tests; the CD condition simulator of `qa-task14-cd-conditions.test.js` passes with the new variable sets). Pass |
| `::stop-commands::` blocks | Six steps (the plans of `ci.yml` and `drift.yml`, the two plans and two deployments of `cd.yml`). In each, `openssl rand` runs before the stop, so its failure ends the step with commands on; between stop and resume there is no `exit`, and the Terraform status is caught by `|| exit_code=$?` (pipefail keeps it) or by `set +e` and `PIPESTATUS[0]`; the step ends with `exit "${exit_code}"` or the `case` after the resume. The only path that leaves commands off is a cancelled or timed-out job, whose later steps do not run (no `always()` step follows). Pass |
| Workflow YAML parses | Checkov `github_actions` parses all three files (2.1); `node --test` reads them line by line. `actionlint` is not installed. Pass |
| `create-task-issues.ps1` | Read: `Invoke-NativeCommand` sets `$ErrorActionPreference = 'Continue'` in its own scope, resets `$global:LASTEXITCODE` and runs the script block, which sees `$ghArgs`, `$title` and `$bodyFile` of the script scope; each of the 3 `gh` calls is followed by an exit code check. The script was not parsed or run with `-WhatIf`: neither command is on the tester's list (section 7). |

### 3.2 Documents against the code

| Check | Result |
|---|---|
| No committed document outside `docs/qa/` names `unhealthy-hosts` as a current alarm | QA scan (section 5): the only lines are history (`docs/backlog/task-12.md:31`, `docs/learning/task-12.md:40` and `:298`, `modules/monitoring/README.md:22`) and the metric list of ADR 0007 (`docs/adr/0007-checkov-exceptions.md:32`, "unhealthy hosts" as a load balancer metric, which still exists). Pass |
| Role ARNs as variables | Runbook, evidence 13 to 16, learning 13 to 15, backlogs 13 to 15, ADR 0005 and 0006, README and the architecture say secrets, created before `TF_STATE_BUCKET`. Still variables: `bootstrap/outputs.tf:26`, `:32`, `:38` (RA-01) and `docs/conventions.md:81`, `AGENTS.md` section 7 (RA-02). The owner's checklist, which is not committed, says secrets (lines 690-692, 1209) |
| Pull request and drift plans take no lock | ADR 0005:35, :46, ADR 0009:32, runbook `:141`, `:227`, `:669`, `:708`, architecture `:281`, `:332`, backlogs 13 and 15, evidence 15:50, learning 13 and 15. Nothing says otherwise; `-lock-timeout=5m` appears nowhere. Pass |
| `encrypt = true` and SSE-KMS | ADR 0002 withdraws the decision in "Update 2026-12-24" (`:49`); the runbook (`:87`), evidence 16 (`:145`), backlog 02, learning 02, 03 and 11, and the comments of the three backend blocks say that the blocks set no `encrypt` and that the bucket default applies. Only `docs/backlog/task-03.md:30` still lists `encrypt = true` in the Task 3 backend (RA-03). Pass, with RA-03 |
| R4-06 | ADR 0005:48, `docs/learning/task-13.md:156` and `:211`, and the owner's checklist (line 219) give the reason of the GitHub page in 2.2 | Pass |
| R4-07 | Runbook, "CI plans for pull requests (Task 13)": the variable, forks, Dependabot with the re-run rule of `github.actor`, and `needs: checks`; the same four cases as `ci.yml:85-107` | Pass |
| R4-02 | Runbook, "A deployment job was cancelled or timed out (Task 16)", against the cancellation reference (2.2): signals and times match; the recovery reads the lock with a plan, removes it as in "Verify state locking", and reads the next plan for resources that exist but are missing from the state. `cd.yml:64-69` and `:372-375` point to it | Pass |
| R3-03 | Runbook, "Optional: confirm so that unsubscribing needs AWS credentials", against the CLI reference (2.2): the options, the Region, the **changes AWS** mark, and the read-only check of `ConfirmationWasAuthenticated` | Pass |
| R3-04 | `bootstrap/variables.tf:65` now says the IDs never change and the prefix changes with a rename, a transfer or a re-creation, as R3 proposed | Pass |
| R4-08 | `ci.yml:3-12`, `:66-67` and `.gitignore:19-21` describe what is pinned and what pip and the module tests resolve fresh | Pass |
| R1-03 | `modules/monitoring/README.md:35` and `:37`, `main.tf:77-78`: `missing` goes to INSUFFICIENT_DATA (no email), keeping the state is `ignore`, and no alarm reports a group without registered targets | Pass |

### 3.3 Evidence counts

No fix adds or removes a resource: the alarm keeps 4 instances of `aws_cloudwatch_metric_alarm.this` with a new key, and the budget notification, the boundary statement and the bucket policy statement live inside existing resources. `git diff 9294cdd..HEAD -G"(4[0-9] to add|4[0-9] destroyed|Resources: 4[0-9])"` lists no file. The counts of `docs/qa/review-task-16.md`, section 2.4, stand: 43 (`bootstrap/`), 43 (`envs/dev`), 45 (`envs/prod`). Pass

## 4. Fixes for the audit findings

| ID | Decision | Fix | Test that fails without it | Result |
|---|---|---|---|---|
| R1-01 | `devop2-<env>-low-healthy-hosts`, `HealthyHostCount`, `Maximum` below `min_healthy_hosts` = `asg_min_size`, 2 x 60 s, `missing` | `modules/monitoring/main.tf:26-40`, `variables.tf:51-70`; roots `main.tf:144` | `monitoring.tftest.hcl` (T-M1); `monitoring_wiring.tftest.hcl`, `prod.tftest.hcl` (read) | Fixed |
| R1-02 | `depends_on` on `public_subnet_ids` | `modules/network/outputs.tf:23-26` | `module-ordering.test.js` (N-M5) | Fixed |
| R1-03 | README wording | `modules/monitoring/README.md:35`, `:37`, `main.tf:77-78` | documentation | Fixed |
| R2-01 | `kms:Decrypt` only through S3 (`kms:ViaService`, `kms:CallerAccount`) | `bootstrap/main.tf:450-472`; `modules/app-iam/README.md:29`, `:53`; ADR 0006:22 | `ci_apply.tftest.hcl` (T-M4, T-M5) | Fixed (RA-05 on the description) |
| R2-02 | retry 5 times, 10 s apart | `modules/compute/templates/user_data.sh.tftpl:42-52`; README | `compute.tftest.hcl` (read), `qa-final-audit.test.js` (N-M16, N-M17) | Fixed |
| R2-03 | accepted, no change | none | none | Accepted |
| R2 S2 | `depends_on` on the target group outputs | `modules/alb/outputs.tf:21-41` | `module-ordering.test.js` (N-M6) | Fixed |
| R3-01 | no `encrypt` in the backend blocks; ADR 0002 update | `bootstrap/terraform.tf`, `envs/*/terraform.tf`; ADR 0002:47-49 | `backend-config.test.js` (N-M7) | Fixed (RA-03, RA-04) |
| R3-02 | third notification, `ACTUAL` 100 % | `bootstrap/main.tf:173-185` | `bootstrap.tftest.hcl` (T-M3) | Fixed |
| R3-03 | optional CLI confirmation in the runbook | runbook, "Confirm the email subscription"; evidence 12 | `pipeline-docs.test.js` checks the command and the link | Fixed |
| R3-04 | variable description | `bootstrap/variables.tf:65` | documentation | Fixed |
| R3 access points | bucket policy statement `DenyAccessPoints` | `modules/secure-bucket/main.tf:69-94` | `secure_bucket.tftest.hcl` (T-M2a, T-M2b) | Fixed |
| R4-01 | `-lock=false` for the pull request and drift plans | `ci.yml:189`, `drift.yml:177` | `workflow-hardening.test.js`, `qa-task13-ci-workflow.test.js`, `drift-workflow.test.js` (N-M8, N-M9) | Fixed |
| R4-02 | comment fixed, runbook section, no signal trap | `cd.yml:64-69`, `:372-375`; runbook section | `workflow-hardening.test.js` "no workflow traps signals ..."; `pipeline-docs.test.js` | Fixed |
| R4-03 | role ARNs as secrets, `TF_STATE_BUCKET` as the switch, secrets and environments before the variable | 5 `role-to-assume` lines; job conditions; runbook | `workflow-hardening.test.js`, `cd-workflow.test.js`, `qa-task14-cd-conditions.test.js` (N-M10, N-M11) | Fixed (RA-01, RA-02) |
| R4-04 | no hard-coded SHAs in tests | `cd-workflow.test.js:202-204`, `qa-task13-ci-workflow.test.js:159-163` | `workflow-hardening.test.js` (N-M15) | Fixed |
| R4-05 | `Invoke-NativeCommand` | `scripts/create-task-issues.ps1:227-239`, `:272`, `:276`, `:298` | `create-task-issues.test.js` (N-M14) | Fixed |
| R4-06, R4-07 | docs | ADR 0005:48; learning 13; runbook | `pipeline-docs.test.js` | Fixed |
| R4-08 | comments | `ci.yml:3-12`, `:66-67`, `.gitignore:19-21` | `workflow-hardening.test.js` "the comments of ci.yml do not promise ..." | Fixed |
| Hardening | `::stop-commands::` around Terraform output | 6 steps | `workflow-hardening.test.js` (N-M12, N-M13) | Fixed |
| Hardening | artifact overwrite not changed | none | none | Accepted (R4 "Suspected", not confirmed by the docs) |

## 5. QA tests

| File | Runs or tests | Covers |
|---|---|---|
| `app/test/qa-final-audit.test.js` | 7 | (1) no job or step `if:` in the three workflows reads `secrets.`; (2) `vars.TF_STATE_BUCKET != ''` is a top-level `&&` term of every job that assumes a role, and `vars.DEV_AUTO_APPLY == 'true'` of `deploy-dev`, with a positive control for `||`, parentheses and quotes; (3) the user data has no `(( ))`, `let` or `expr` command; (4) `set -euo pipefail` and the `ERR` trap come before the one `until` loop, the counter starts at 1 with a limit of 5, the body is exactly the 7 expected lines, and `exit 1` is the only `exit` of the script; (5) a model of the loop built from the template numbers: 1, 2 and 5 downloads succeed after 0, 1 and 4 failures, and 5 failures give 5 downloads, 4 sleeps and exit 1; (6) no published file contradicts the fixes (role ARN as a repository variable, the old alarm name, `-lock-timeout=5m`, a backend with `encrypt = true`), apart from the known problems RA-01 to RA-03, and a fixed known problem fails until its entry is removed; (7) positive control of the patterns |
| `bootstrap/tests/qa_final_audit.tftest.hcl` | 2 | `qa_budget_notifications_are_distinct_and_within_the_limit`: distinct type, operator, threshold and threshold type, at most 5, exactly `ACTUAL/80`, `ACTUAL/100`, `FORECASTED/100`, only `budget_email` and no SNS subscriber. `qa_workload_boundary_size_and_kms_conditions`: the boundary JSON has at most 6,144 characters, exactly one statement has a KMS action, and every such statement needs `kms:ViaService = s3.ap-southeast-1.amazonaws.com` |
| `modules/secure-bucket/tests/qa_final_audit.tftest.hcl` | 1 | `qa_bucket_policy_denies_only_conditioned_requests`: every statement is a Deny with a condition, the conditions are exactly `Bool aws:SecureTransport false` and `Null s3:DataAccessPointArn false`, and there is one `DenyAccessPoints` |

All pass (`node --test test/qa-final-audit.test.js`: 7 pass; `terraform test "-filter=tests\qa_final_audit.tftest.hcl"`: 2 passed in `bootstrap/`, 1 passed in `modules/secure-bucket`). The mutations of section 2.3 are their positive controls. One limit, seen in T-M3: Terraform stores `notification` blocks as a set, so two identical blocks merge into one; the distinct check catches two blocks that differ only in their subscribers, and the count assertion of `bootstrap.tftest.hcl` catches a merged copy.

Scratch files (untracked, not committed; the tech lead deletes them):

- `docs/qa/scratch/` (`mutate.js`, `mutation.json`, `scan.test.js`)
- `modules/monitoring/tests/mutant_monitoring/`, `modules/monitoring/tests/zz_mutant_monitoring.tftest.hcl`, `modules/monitoring/tests/mutant-probe.txt` (empty, left by a probe of `git show --output`)
- `modules/secure-bucket/tests/mutant_secure_bucket/`, `modules/secure-bucket/tests/zz_mutant_secure_bucket.tftest.hcl`
- `bootstrap/tests/mutant_bootstrap/`, `bootstrap/tests/zz_mutant_bootstrap.tftest.hcl`

The `.tf` and `.tftest.hcl` scratch files were emptied after the runs: each holds a comment, and each `versions.tf` or `main.tf` a bare `terraform { required_version = ">= 1.11" }`, so `terraform fmt`, TFLint, Checkov and `terraform test` see nothing to check (the emptied test files report `0 passed, 0 failed`). `terraform init -backend=false` in `bootstrap/`, `modules/monitoring` and `modules/secure-bucket` recorded the copies in `.terraform/modules/modules.json` (ignored by Git); the next `init` after the deletion drops them.

## 6. Findings

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| RA-01 | minor | `bootstrap/outputs.tf:26`, `:32`, `:38` | The descriptions of `ci_plan_role_arn`, `ci_apply_dev_role_arn` and `ci_apply_prod_role_arn` say "Store it only in the GitHub repository variable AWS_..._ROLE_ARN". R4-03 made the ARNs repository secrets, and a job that reads `vars.AWS_*_ROLE_ARN` no longer exists: an owner who follows the description creates variables, and with `TF_STATE_BUCKET` set every job fails at **Configure AWS credentials**. The runbook and the owner's checklist say secrets, so the risk is low. The `state_bucket_name` description in the same file says "Use it in every backend "s3" block", while the blocks take the name from `backend.hcl` (older text). | Dev: "Store it only in the GitHub repository secret AWS_..._ROLE_ARN"; for `state_bucket_name`, "Write it into backend.hcl". Remove the three entries from `knownProblems` in `app/test/qa-final-audit.test.js`. |
| RA-02 | minor | `docs/conventions.md:81`; `AGENTS.md`, section 7, line "Secret" | "CI role ARNs live in GitHub repository variables" contradicts R4-03; `AGENTS.md` cites `docs/conventions.md:81` for the same rule. | Dev: "CI role ARNs live in GitHub repository secrets; the bucket name is the repository variable `TF_STATE_BUCKET`". Tech lead: the same in `AGENTS.md`. Remove the entry from `knownProblems`. |
| RA-03 | info | `docs/backlog/task-03.md:30` | The Task 3 backlog still lists `encrypt = true` in the backend of `envs/dev`. Backlogs 02 and 12 to 15 were aligned; 03 was not. A backlog is the spec of its task, so this is history, but a reader takes it for the current code. | Optional: add "(withdrawn in the final review, ADR 0002, Update 2026-12-24)". Remove the entry from `knownProblems` with the change. |
| RA-04 | info | `docs/adr/0005-github-oidc-for-ci.md:49`; `bootstrap/main.tf:292-295` | New with R3-01: the state and lock objects are now SSE-KMS with `aws/s3`. Before, they were SSE-S3 and the plan role needed no KMS. Now every plan decrypts the state, and `plan-prod` writes the prod `.tflock` object, which needs `kms:GenerateDataKey`. The plan role has no KMS permission of its own (`ReadOnlyAccess` has none of these actions), so both rely on the key policy of `aws/s3` (all principals of the account, through S3), as the app role does. The comment says "The first CI run confirms it"; ADR 0005:49 names only the reads. None of the four reviewers looked at the lock write, because before the fix it was SSE-S3. | Optional: ADR 0005:49 and the owner's step for the first `plan-prod` add "and the write of the prod lock object (SSE-KMS, `kms:GenerateDataKey` through the `aws/s3` key policy)". If it fails with a KMS `AccessDenied`, add `kms:GenerateDataKey` and `kms:Decrypt` with `kms:ViaService` to `terraform-state-lock`. |
| RA-05 | info | `bootstrap/main.tf:391` | The boundary description still says "Session Manager and reading app releases. No IAM action.", without the decryption. `description` of `aws_iam_policy` forces a new resource (provider docs, 2.2), and the boundary is attached to the app roles, so a change after the first deployment replaces an attached policy. | Change it before the first deployment of `bootstrap/` (nothing is deployed yet), or leave it as it is for good. |
| RA-06 | info | runbook, "Check the alarms of an environment"; `modules/monitoring/README.md:18`; `docs/evidence/task-10.md:66` | "An instance refresh ... keeps at least `asg_min_size` healthy targets, so it sends no ALARM email" holds only if the refresh waits until the new targets pass the load balancer check. The warmup of 240 s is shorter than the grace period of 300 s (R2 S4, unverified). If a boot takes longer than the warmup, the old targets drain before the new ones are healthy, and drill 3 shows an ALARM email of `low-healthy-hosts` together with failed requests. | None now: evidence 10 records every alarm email, and drill 3 records failed requests. If drill 3 shows an ALARM email, raise `instance_warmup_seconds` (R2 S4). |

## 7. Not checked, and why

- Anything on GitHub or AWS: the runs of the workflows, the masked `role-to-assume` in the step header, the pause of workflow commands on a real runner, the alarm history during a deployment and the drills, whether `HealthyHostCount` is published without traffic (R1 S-2), the KMS decryption of the state and of the release zips, the access point Deny, the budget emails, the SNS confirmation with the CLI. No credentials, and the tester may not call GitHub or AWS. They are in the PO checklist.
- `scripts/create-task-issues.ps1`: neither a PowerShell parse nor `-WhatIf` is on the tester's command list. The node test reads the structure; the owner's first step runs it with `-WhatIf`.
- The retry loop under real bash: no bash on the tester's command list, and JS tests start no programs. Read against the bash manual and modelled in a test (3.1).
- `actionlint` is not installed; Checkov parses the YAML.
- Two mutations were checked by reading only (section 2.3, last table).
- `pwsh` 7 runs of `check.ps1` (CI uses it): not on the tester's command list.

## 8. Manual checks for the PO after the merge

These follow `docs/runbook.md` and the evidence files. Every `aws` and `gh` command only reads, except the steps marked **changes AWS** or **changes GitHub**, which are the owner's. Mask the account ID in everything you paste.

GitHub settings (**changes GitHub**), in this order:

- [ ] Tab **Secrets**: `AWS_PLAN_ROLE_ARN`, `AWS_APPLY_DEV_ROLE_ARN`, `AWS_APPLY_PROD_ROLE_ARN`, `PLAN_ENCRYPTION_KEY`; tab **Variables** has no `*_ROLE_ARN` (RA-01: the output descriptions in `bootstrap/outputs.tf` still say variable; follow the runbook).
- [ ] Environments `dev` and `prod` exist with the branch rule `main` before `TF_STATE_BUCKET` is created; `TF_STATE_BUCKET` last.
- [ ] First pull request plan: the step header of **Configure AWS credentials** shows `role-to-assume: ***`; the log has no 12-digit account ID; the plan step shows `::stop-commands::***` and the resume line, and `plan (dev)` and `plan (prod)` write their summaries.
- [ ] Cancel a pull request plan by pushing a commit while it runs: the next plan starts without `Error acquiring the state lock`.

After the bootstrap deployment:

- [ ] State encryption check (`docs/evidence/task-16.md`): `ServerSideEncryption` `aws:kms`, `BucketKeyEnabled` `True`.
- [ ] Budget console: three alerts, 80 % actual, 100 % actual, 100 % forecasted.
- [ ] Bucket policies of both buckets: statements `DenyInsecureTransport` and `DenyAccessPoints`.
- [ ] IAM, policy `devop2-workload-boundary`: five statements, the last `DecryptReleasesThroughS3` with `kms:ViaService` `s3.ap-southeast-1.amazonaws.com`.
- [ ] Optional (**changes AWS**): SNS confirmation with `--authenticate-on-unsubscribe true`; `ConfirmationWasAuthenticated` prints `true`.

First dev deployment:

- [ ] The deployment completes without `InvalidSubnet ... has no internet gateway` and without a scaling policy error on the target group (R1-02, R2 S2).
- [ ] `journalctl -t devop2-user-data` shows the download without `AccessDenied` for KMS; count any `release download attempt N of 5 failed` lines.
- [ ] Emails: up to four OK emails with previous state `INSUFFICIENT_DATA`, and possibly one ALARM and OK pair of `devop2-dev-low-healthy-hosts`; record them in evidence 12.
- [ ] After 15 minutes without requests, the state of `devop2-dev-low-healthy-hosts` (`OK` or `INSUFFICIENT_DATA`; R1 S-2).
- [ ] Drill 1: one ALARM and one OK email of `devop2-dev-low-healthy-hosts`. Drills 2 and 3: none (RA-06: an ALARM email in drill 3 means the warmup is too short).
- [ ] Alarm drill: ALARM 2 to 3 minutes after `systemctl stop app`, OK after the start, possibly a second pair after the resume.

First `plan-prod` and drift:

- [ ] `plan-prod` takes and releases the prod lock without a KMS `AccessDenied` (RA-04).
- [ ] A drift run during a deployment does not fail on the lock.

Conclusion: every finding of the four audit reports is fixed or accepted as the tech lead decided; every code fix is guarded by a test that fails without it, shown by 19 mutation runs; no regression was found in the alarm wiring, the ordering, the retry loop, the policies, the budget or the workflows. RA-01 and RA-02 are documentation fixes for the next round, and the checks that need GitHub or AWS are listed above for the PO.

VERDICT: PASS
