# QA review: Task 15 (drift detection) and the fixes for R14-09, R14-10 and R14-11

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Date | 2026-12-22 |
| Branch | `task-15-drift`, compared with `59d68e8` |
| Commits reviewed | `git diff 59d68e8..HEAD`, 5 commits, 9 files, 1128 insertions, 25 deletions (section 1.1). HEAD was `6b8e504`; `git status --short` was empty before QA started. |
| Reviewed against | `docs/backlog/task-15.md` (Scope, 11 acceptance criteria); issue "Task 15" in `scripts/create-task-issues.ps1` (4 criteria); `docs/evidence/task-15.md`; `docs/qa/review-task-14.md`, section 9.5; ADR 0009; `docs/conventions.md` |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked); TFLint 0.66.0 with ruleset AWS 0.50.0; Checkov 3.4.15; Node.js v26.15.1; Windows PowerShell 5.1. GitHub Actions, GitHub and AWS were not used (no push, no credentials for the tester). |

Line numbers refer to the files at `6b8e504`, and to the QA test file at the QA commit.

Severity scale, as in `docs/qa/review-task-02.md`:

- **blocker**: wrong or insecure behavior, or a broken quality gate. Fix before the pull request merges or before anything is deployed.
- **major**: a requirement from the backlog, the plan or the conventions is missing or unproven. Fix before Task 15 is marked done.
- **minor**: a gap in code, tests, validation or documentation with low risk. Fix at the start of the next task.
- **info**: an observation or a question. No change required.

## Summary

- No blocker and no major finding. Two minor findings (R15-01, R15-02) and nine info findings (section 6).
- **R15-01:** the schedule is `0 1 * * *`, at the start of an hour. GitHub documents that the start of every hour is a high-load time, that scheduled runs can then be delayed, and that "some queued jobs may be dropped". The workflow comment, ADR 0009, the runbook and the learning note mention only the delay.
- **R15-02:** the CloudTrail commands in the runbook, the learning note and the evidence use `--max-results`, which the AWS CLI reference of `lookup-events` does not list; the documented option is `--max-items`.
- `scripts/check.ps1` exits 0 with every step PASS, before and after the QA test. `node --test`: 137 passed before QA, 146 after; `bootstrap`: 89 passed. Checkov (Terraform): 179 passed, 0 failed, 28 skipped. Checkov (GitHub Actions): 236 passed, 0 failed, 0 skipped. No new Checkov skip.
- `drift.yml` was checked point by point against the GitHub, bash and Terraform v1.17.3 sources (section 2.3 to 2.5). The exit code handling is correct: exit code 2 keeps the step green, every other non-zero code fails it. The empty-state skip also covers a missing state object, which on the S3 backend gives the error "No state file was found!" (traced through the Terraform source, section 2.5).
- R14-09, R14-10 and R14-11 are fixed (section 4). `aws-portal:ModifyBilling` is the action that the Service Authorization Reference lists next to `ce:UpdateCostAllocationTagsStatus`, and the Billing User Guide maps it to that action.
- No internal decision code, no reference to local-only files and no 12-digit number in the diff (section 2.6).
- QA added one JavaScript file with 9 tests, all passing on the current code, each checker with a positive control (section 5).

## 1. Commits and files

### 1.1 Commits

| Commit | Message (shortened) | Main files |
|---|---|---|
| `570c64a` | fix(bootstrap): deny aws-portal:ModifyBilling next to ce:UpdateCostAllocationTagsStatus ... (task 14) | `bootstrap/main.tf`, `bootstrap/tests/ci_apply.tftest.hcl`, ADR 0006 (R14-11) |
| `03ff45e` | docs(learning): name the QA round 2 in the task 14 note, and explain in the CD runbook ... (task 14) | `docs/learning/task-14.md` (R14-09), `docs/runbook.md` (R14-10) |
| `5101e2b` | ci(drift): add a daily drift check ... with tests (task 15) | `.github/workflows/drift.yml`, `app/test/drift-workflow.test.js` |
| `0e17d1a` | docs(drift): add the runbook section Handling drift, ADR 0009 ... (task 15) | `docs/runbook.md`, `docs/adr/0009-drift-detection.md`, `docs/learning/task-15.md` |
| `6b8e504` | fix(drift): list the open issues instead of searching ... (task 15) | `.github/workflows/drift.yml:231-235`, `app/test/drift-workflow.test.js:452-458`, learning note (tech lead) |

### 1.2 Files

| File | How reviewed |
|---|---|
| `.github/workflows/drift.yml` (243 lines) | Line by line against the GitHub workflow syntax, contexts, events and concurrency documentation, the bash manual and the Terraform v1.17.3 source (2.3 to 2.5) |
| `app/test/drift-workflow.test.js` (18 tests) | Read and run; gaps covered by the QA tests (section 5) |
| `bootstrap/main.tf:681-858`, `bootstrap/tests/ci_apply.tftest.hcl` | Read and run (R14-11, section 4) |
| `docs/runbook.md:567-643` ("Handling drift (Task 15)"), `:190` (R14-10) | Commands and claims against the AWS CLI reference and the GitHub documentation |
| ADR 0006, ADR 0009, `docs/learning/task-14.md`, `docs/learning/task-15.md`, `docs/evidence/task-15.md` | Claims, numbers and commands; PO checklist (section 8) |

## 2. Commands and main output

### 2.1 Quality gate

From the repository root, after the QA test was added:

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
Repository: C:\Users\a\Downloads\New folder\devop2-aws-terraform
...
PASS  terraform test (envs/prod)
PASS  tflint --init
PASS  tflint --recursive
PASS  checkov
PASS  node --test (app)

All checks passed.
(exit code 0; the same command also exited 0 before the QA test)

PS bootstrap> terraform test -no-color
...
  run "protect_bootstrap_holds_only_plain_deny_statements"... pass
...
  run "protect_bootstrap_denies_the_account_level_settings"... pass
...
Success! 89 passed, 0 failed.          (as the learning note says)

PS app> node --test
ℹ tests 146
ℹ pass 146
ℹ fail 0                               (137 before QA, as the learning note says, + 9 in qa-task15-drift-workflow.test.js)

PS> checkov --config-file .checkov.yaml --compact --quiet
Passed checks: 179, Failed checks: 0, Skipped checks: 28   (as Task 14)

PS> checkov -d .github --framework github_actions --compact --quiet
Passed checks: 236, Failed checks: 0, Skipped checks: 0    (as the learning note says)
```

### 2.2 Sources read on 2026-12-22

- GitHub: [workflow syntax](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax) (`defaults.run.shell`, "Exit codes and error action preference", `concurrency`); [contexts, context availability](https://docs.github.com/en/actions/reference/workflows-and-actions/contexts); [events that trigger workflows, `schedule`](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows); [notifications for workflow runs](https://docs.github.com/en/actions/concepts/workflows-and-actions/notifications-for-workflow-runs); [GitHub CLI manual, `gh issue list`](https://cli.github.com/manual/gh_issue_list); [runner image Ubuntu 26.04](https://github.com/actions/runner-images/blob/main/images/ubuntu/Ubuntu2604-Readme.md) (GitHub CLI 2.107.0, AWS CLI 2.44.0).
- GNU Bash manual: [The Set Builtin](https://www.gnu.org/software/bash/manual/html_node/The-Set-Builtin.html) (`-e`, `pipefail`), [Bash Variables](https://www.gnu.org/software/bash/manual/html_node/Bash-Variables.html) (`PIPESTATUS`).
- Terraform v1.17.3 source: `internal/command/state_list.go`, `internal/backend/remote-state/s3/backend_state.go`, `internal/backend/remote-state/s3/client.go` (raw files at tag `v1.17.3`).
- AWS: [AWS CLI reference, `cloudtrail lookup-events`](https://docs.aws.amazon.com/cli/latest/reference/cloudtrail/lookup-events.html); [Service Authorization Reference, AWS Cost Explorer Service](https://docs.aws.amazon.com/service-authorization/latest/reference/list_awscostexplorerservice.html); [Billing User Guide, identity-based policies](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/billing-permissions-ref.html); [mapping of the older billing actions](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/migrate-granularaccess-iam-mapping-reference.html).

### 2.3 `drift.yml`, point by point

| Point | Code | Source | Result |
|---|---|---|---|
| Triggers | `:32-37`: `schedule` with `cron: "0 1 * * *"`, `workflow_dispatch` without inputs | Backlog Scope | Pass. The time is at the start of an hour (R15-01) |
| Permissions | `:39-40` `contents: read`; job `:58-61` `contents: read`, `id-token: write`, `issues: write` | Backlog; job permissions replace the workflow ones | Pass. `issues: write` covers the whole job (R15-11) |
| Job condition | `:49-52` `github.ref == 'refs/heads/main'` and both variables not empty | Contexts: `jobs.<job_id>.if` may use `github`, `needs`, `vars`, `inputs` | Pass |
| OIDC subject | No `environment:` key, schedule and manual run on `main` | ADR 0005; the plan role trusts `<prefix>:ref:refs/heads/main` (`bootstrap/main.tf:236-260`, `local.ci_plan_subjects`) | Pass by reading |
| Matrix and concurrency | `:62-70`: `env: [dev, prod]`, `fail-fast: false`; group `drift-${{ matrix.env }}`, `cancel-in-progress: false` | `jobs.<job_id>.concurrency` may use `matrix`; groups are per repository; by default at most one job is pending per group, and a newer pending job replaces it | Pass. A third queued run cancels the pending second one, which is harmless. The group does not cover `cd.yml` (R15-03) |
| Shell | `:71-74` `defaults.run.shell: bash` | GitHub runs `bash --noprofile --norc -eo pipefail {0}` when `shell: bash` is given; without `shell` it runs `bash -e {0}` | Pass: `-e` and `pipefail` are on in every script |
| Pins | Same three SHAs as `ci.yml` and `cd.yml` | Dev test; the pins were checked against the GitHub API in Task 14 | Pass; no new action |
| `${{ }}` in `run` | None in `:100-101`, `:106`, `:116-134`, `:152-172`, `:186-243` | Read, dev test | Pass |
| Account ID | `mask-aws-account-id: true` (`:94`), `::add-mask::` (`:101`), `sed` (`:189`) with the pattern of `ci.yml` | Dev test compares the pattern with `ci.yml` | Pass |
| Body reads only the masked plan | After `:189` the script reads `plan-masked.txt` only; the job summary gets only the `Plan:` line of the masked file | Dev test; QA test "the job token reaches only ..." | Pass |
| Body size | `:200` `limit_bytes=60000`, `:211` `head -c` | GitHub API error "Body is too long (maximum is 65536 characters)" (not in the REST documentation) | Pass. Worst case with 256 characters for every `%s`: about 62400 characters (QA test). A byte cut can split a multi-byte character (R15-08) |
| `ENVIRONMENT` before jq | `:222-228` `case` accepts `dev|prod`, any other name exits 1; `:229` title; `:235` jq with `${issue_title}` only | QA test | Pass |
| Issue lookup | `:235` `gh issue list --state open --limit 1000 --json number,title --jq ...` | `gh issue list` lists open issues by default, `--limit` default 30; no search index | Pass. More than 1000 open issues would hide an existing drift issue, which is not a realistic case here |
| No closing | No `gh issue close`, `reopen`, `edit`, `gh api` | Dev test | Pass |
| No plan file, no upload | No `-out`, no `upload-artifact` | Dev test | Pass |

### 2.4 Exit code of the plan

Code: `drift.yml:155-172`.

```bash
set +e
terraform plan -detailed-exitcode -no-color -input=false -lock-timeout=5m | tee plan.txt
exit_code="${PIPESTATUS[0]}"
set -e
case "${exit_code}" in 0) ... ;; 2) ... ;; *) ...; exit "${exit_code}" ;; esac
```

- With `-e`, bash exits when a pipeline returns a non-zero status, and with `pipefail` the status of the pipeline is that of the last command that failed, here terraform's 2 (Set Builtin). `set +e` switches `-e` off, so the pipeline returning 2 does not end the script.
- `PIPESTATUS` holds the exit status of every command of "the most-recently-executed foreground pipeline", and bash sets it again after every simple command (Bash Variables). The assignment on the next line expands `${PIPESTATUS[0]}` before it runs, so it reads terraform's code, not that of `tee`.
- `set -e` turns the check back on before the `case`.

| Plan exit code | Branch | Step result | Later steps |
|---|---|---|---|
| 0 (no changes) | `0)`: `drift=false`, "No drift" in the summary; the script ends with the status of `printf`, 0 | success | issue step skipped (`drift` is not `true`) |
| 2 (changes) | `2)`: `drift=true`; the script ends with the status of `echo`, 0 | success | issue step runs |
| 1 (error) | `*)`: `::error::`, `exit 1` | failure, the job is red | none |
| Any other code (for example 130 after a signal) | `*)` | failure | none |

`-detailed-exitcode` gives 0, 1 or 2 (Terraform documentation of `terraform plan`). The table matches backlog steps 4 to 6. Other steps also make the job red: `terraform init`, the state step on an error, and `gh` in the issue step (R15-06).

### 2.5 Empty state, including a missing state object

Code: `drift.yml:120-134`. The step treats an empty list and the error text "No state file was found" as "not deployed", and exits 1 on any other error.

| Case | What Terraform v1.17.3 does | Step result |
|---|---|---|
| Environment torn down (state object with no resources) | `state list` prints nothing and returns 0 | `deployed=false`, skip message, success |
| State object never written (key `<env>/terraform.tfstate` missing) | The S3 backend lists `default` as a workspace in every case (`backend_state.go`, `Workspaces`: `wss := []string{backend.DefaultStateName}`), so `StateMgr` does not write an empty state for it. `RemoteClient.Get` returns no payload when `HeadObject` reports `NotFound` (`client.go`), so the state is nil, and `state_list.go` prints `errStateNotFound`, "No state file was found! ...", and returns 1 | grep matches, `deployed=false`, success |
| Any other error (for example `AccessDenied` on the bucket) | Return code 1 with another message | `cat` of the error, `exit 1`, the job is red |

- S3 returns `404 Not Found` for a missing key only to a caller with `s3:ListBucket`; without it the answer is `403`. The plan role has `s3:ListBucket` on the state bucket without a condition (`bootstrap/main.tf`, statement `ListStateBucket` of `terraform-state-lock`), so the missing object gives the expected message.
- Terraform writes the error through its error UI, to stderr, possibly with colour codes around it; `2> state-list.err` captures it and `grep -q` matches a substring, so colour codes do not matter. The stdout list is not mixed with stderr (QA test).
- `terraform state list` takes no lock, so it never waits for a deployment.
- After a full teardown Terraform leaves no resource and no data source in the state, so the list is empty. This is expected from Terraform's behaviour, not tested here; the PO checklist covers it (section 8).

### 2.6 Secrets, account IDs and internal references

| Check | Command | Result |
|---|---|---|
| Internal decision codes and local-only files | `git diff 59d68e8..HEAD --stat "-G(D-[0-9]{2}\|plan[.]md\|handoff[.]md\|[Dd]ecision [0-9]\|quy.t .nh [0-9])"` | None |
| Positive control | `git diff 59d68e8..HEAD --stat "-G(ModifyBilling\|lookup-events)"` | 6 files |
| 12-digit numbers | `git diff 59d68e8..HEAD --stat "-G[0-9]{12}"` | None |
| `drift.yml` | Dev test "drift.yml is ASCII only, uses LF line endings and holds no account ID" | Pass |

The learning notes name QA finding IDs (`R14-09` to `R14-11`); these point to `docs/qa/review-task-14.md`, which is in the repository.

## 3. Acceptance criteria and their checks

### 3.1 Issue "Task 15" in `scripts/create-task-issues.ps1`

| Criterion | Check | Result |
|---|---|---|
| The drift workflow runs terraform plan -detailed-exitcode for dev and prod | `app/test/drift-workflow.test.js`: "the workflow has one job, drift, that plans dev and prod with fail-fast off", "the plan uses -detailed-exitcode and keeps the exit code instead of failing on 2", "exit code 0 reports No drift, 2 reports drift and keeps the job green, any other code fails the job"; section 2.4; PO checklist | Pass by reading; PO for the live run |
| Exit code 2 opens or updates an issue "Drift detected: <env>" with the account ID masked | `drift-workflow.test.js`: "the issue text is built from the plan with the account ID masked as in ci.yml", "the issue body has the run link, the Plan line, the plan in a details block cut below the limit, and the runbook", "an open issue with exactly the title ... gets a comment, otherwise a new issue is created"; QA tests "the environment name is checked before ...", "the worst-case issue body stays below 65536 characters", "the job token reaches only the step that runs gh ..."; PO checklist | Pass by reading; PO for the live run |
| CloudTrail Event history identifies who made the change | Runbook `:594-608`; QA test "the runbook section has the steps and limits, read-only CloudTrail commands with the Region ..."; PO checklist | PO (R15-02 on the option name) |
| The runbook explains how to handle drift | `docs/runbook.md:567-643`; dev test checks the heading; QA test checks the five steps, the limits, the Region and the marks | Pass |

### 3.2 Backlog `docs/backlog/task-15.md`

| # | Criterion (short) | Check | Result |
|---|---|---|---|
| 1 | Triggers, `vars.AWS_PLAN_ROLE_ARN`, job permissions, both variables in the condition | Dev tests "the only triggers are a daily schedule at 01:00 UTC and a manual run without inputs", "the workflow token reads only; the job adds id-token: write and issues: write", "the job runs only on main and only when both repository variables are set", "the job assumes the read-only plan role with a masked account ID before any Terraform step" | Pass |
| 2 | Matrix `dev` and `prod`; exit code 2 kept; a manual run shows two jobs | Dev tests "the workflow has one job ...", "the plan uses -detailed-exitcode ..."; section 2.4; PO checklist | Pass by reading; PO |
| 3 | Empty state: success, no plan, no issue; "skipped: state is empty" for prod | Dev test "an empty state ends the job with success, a skip message, no plan and no issue"; QA tests "the state step treats an empty list and a missing state object as not deployed ..." and "the messages the PO looks for match drift.yml"; section 2.5 | Pass; the real text differs from the quoted phrase (R15-04) |
| 4 | Masked text, exact title, comment on an open issue, no step closes an issue | Dev tests (3.1, row 2) and "no step closes, reopens or edits an issue, and nothing changes AWS" | Pass |
| 5 | Full SHAs; no `${{ }}` in `run` | Dev tests "every action is pinned to a full commit SHA ...", "no ${{ }} expression is written into a run script" | Pass |
| 6 | Tag change, manual run, issue with the tag change and no account ID, second run comments | PO checklist | PO |
| 7 | CloudTrail shows `CreateTags`, `devop2-admin`, the time | PO checklist | PO |
| 8 | After the revert, "No drift"; the engineer closes the issue | PO checklist | PO |
| 9 | Runbook section with the steps and the limits | QA runbook test | Pass |
| 10 | `scripts/check.ps1` passes; no new `terraform test` expected | 2.1 | Pass |
| 11 | Teardown, then the next scheduled run skips dev | PO checklist | PO |

## 4. Fixes for the Task 14 findings

| ID | Fix | Check | Result |
|---|---|---|---|
| R14-09 | `docs/learning/task-14.md:46` and `:56` say "vòng 2"; `:56` adds that the 7 QA tests of round 2 make 119; three rows of the "Thử phá" table say "vòng 2" | Read the diff; `node --test` gave 137 = 119 + 18 new tests of this task | Fixed |
| R14-10 | `docs/runbook.md:190`: a `deploy-dev` cancelled by the concurrency group `cd-dev` skips `plan-prod` and `deploy-prod` of that run; the newer run plans prod; a manual run plans it for the skipped one | Matches case 13 of `docs/qa/review-task-14.md`, 9.2 | Fixed |
| R14-11 | `bootstrap/main.tf:840-857`: `DenyCostAllocationTagChanges` denies `aws-portal:ModifyBilling` and `ce:UpdateCostAllocationTagsStatus` on `"*"`. Tests: `ci_apply.tftest.hcl`, runs `protect_bootstrap_holds_only_plain_deny_statements` (still 9 statements; one service per statement, with this statement as the only exception; `"*"` only for the account-level actions) and `protect_bootstrap_denies_the_account_level_settings` (both actions in one statement on `"*"`; no match with `aws-portal:ViewBilling` or `ce:GetCostAndUsage`). ADR 0006 `:46` and `:64` | Both runs pass (16 of 16 in the file, 89 in `bootstrap`). Sources below | Fixed |

Sources for R14-11, read 2026-12-22:

- Service Authorization Reference, AWS Cost Explorer Service, operations table: `UpdateCostAllocationTagsStatus` lists two IAM actions, `ce:UpdateCostAllocationTagsStatus` and `aws-portal:ModifyBilling`, both Write. The action table lists no resource type for `ce:UpdateCostAllocationTagsStatus`, so `"*"` is right.
- Billing User Guide, "Using identity-based policies for Billing": the `aws-portal` actions "reached the end of standard support on July 2023"; accounts and organizations created on or after March 6, 2023, 11:00 AM (PDT), already use the fine-grained actions. `aws-portal:ModifyBilling` covers the console page Cost Allocation Tags.
- Mapping reference, "Mapping for aws-portal:ModifyBilling": the list contains `ce:UpdateCostAllocationTagsStatus`.
- The same Cost Explorer reference lists the permission-only action `ce:UpdateConsoleActionSetEnforced`, which switches an account between the older and the fine-grained actions, and `PowerUserAccess` allows it. With both actions denied, such a switch does not open a path, so no further Deny is needed.

The learning note (`docs/learning/task-15.md`, R14-11 paragraph) states the date March 6, 2023 correctly.

## 5. QA tests

| File | Tests | Covers |
|---|---|---|
| `app/test/qa-task15-drift-workflow.test.js` | 9: "QA: the job token reaches only the step that runs gh, through its own env"; "QA: the state step treats an empty list and a missing state object as not deployed, and fails on any other error"; "QA: the environment name is checked before the title and the jq string are built"; "QA: the worst-case issue body stays below 65536 characters"; "QA: every run script has balanced quotes, if/fi, case/esac and braces"; "QA: the runbook section has the steps and limits, read-only CloudTrail commands with the Region, and marks changes"; "QA: the CloudTrail commands of the learning note and the evidence name the Region"; "QA: the messages the PO looks for match drift.yml"; "QA positive control: every checker reports the fault of a broken copy" | `GH_TOKEN` and `github.token` appear in no workflow-level or job-level env and in no step other than the one that runs `gh`; the state script is exactly "list into a variable, stderr to a file / grep for a part of Terraform's `No state file was found!` / empty list / any other error exits non-zero", with no `2>&1`, `|| true` or `set +e`; `case` on `ENVIRONMENT` accepts `dev|prod`, exits non-zero otherwise, comes before the title and before every `gh` call, and the `gh issue list` line expands only `${issue_title}`; every line of the body block is a `printf`, the `head -c` cut or the `if` around the cut note, and the worst case stays below 65536; quotes and `if`/`case`/`{` blocks are balanced in every script (no tool of the repository checks the bash syntax, R15-10); the runbook section has the five steps and the limits, every `lookup-events` has `--region ap-southeast-1` and one documented lookup attribute, no other AWS CLI command, every command that changes AWS carries "changes AWS", closing is manual; the skip, "No drift" and title texts of the learning note, the runbook and the evidence match `drift.yml`. The positive control runs 14 broken copies (token in the job env or the plan step, an ignored state error, merged stderr, a grep text that Terraform never prints, other names accepted, `ENVIRONMENT` in jq, a cut at 65000, an extra command in the body, an apostrophe in a single-quoted format, a missing `fi`, a lookup without the Region, two lookup attributes, an unmarked change) and requires a reported problem for each |

All 9 pass on the current code (`node --test test/qa-task15-drift-workflow.test.js`: 9 pass, 0 fail). A first run failed only in the positive control: the mutation "unmarked change" hit the first "(**changes AWS**)" of the runbook, in another section; the mutation now targets the line of "Handling drift". No code change was needed. No Terraform test was added: this task changes no Terraform code apart from R14-11, which the dev's runs cover.

Scratch files: none.

## 6. Findings

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R15-01 | minor | `.github/workflows/drift.yml:19-21`, `:34`; `docs/adr/0009-drift-detection.md:25`, `:30`; `docs/runbook.md:580`; `docs/learning/task-15.md`, "Lịch chạy của GitHub" | GitHub, `schedule`: "The `schedule` event can be delayed during periods of high loads ... High load times include the start of every hour. If the load is sufficiently high enough, some queued jobs may be dropped. To decrease the chance of delay, schedule your workflow to run at a different time of the hour." The cron runs at minute 0. The documents say only that a run may start late, and ADR 0009 says a console change "shows up within a day". A dropped run leaves a day without a check, and nothing reports it. | Tech lead: move the minute off the hour (for example `17 1 * * *`, still about 01:00 UTC) and update the backlog criterion, the dev test, the learning note and the evidence; or keep `0 1` and state in the workflow comment, ADR 0009 and the runbook that a scheduled run can be dropped. In both cases mention that dropped runs show no failure. |
| R15-02 | minor | `docs/runbook.md:602-603`, `:606`; `docs/learning/task-15.md:79`; `docs/evidence/task-15.md:60` | The `lookup-events` commands use `--max-results 10` or `--max-results 5`. The AWS CLI reference of `lookup-events` lists `--lookup-attributes`, `--start-time`, `--end-time`, `--event-category`, `--starting-token`, `--page-size` and `--max-items`, not `--max-results`; `--max-results` exists only as the API parameter `MaxResults`. The CLI usually still accepts the hidden parameter of a paginated command, but that is not documented and the tester could not run it. Line `:606` says the reference lists the keys, which is true for the lookup attribute keys only. | Dev: use the documented `--max-items 10` (and `--max-items 5`) in the three files. |
| R15-03 | info | `docs/adr/0009-drift-detection.md:29`; `.github/workflows/cd.yml:104`, `:138` | ADR 0009 covers a drift plan that waits up to 5 minutes for a deployment's lock. The other direction is not covered: a drift plan of a deployed environment holds the lock for the whole plan, and `deploy-dev` of `cd.yml` plans and deploys with `-lock-timeout=60s`. A merge whose `deploy-dev` starts during a drift run of dev can fail red with "Error acquiring the state lock". The chance is small (01:00 UTC and manual runs). | Add one sentence to ADR 0009 Consequences and to the "If a job fails" list of the CD runbook: run the CD workflow again. Optional: the same lock timeout in `cd.yml`. |
| R15-04 | info | `docs/evidence/task-15.md:19`, `:91`; `docs/backlog/task-15.md`, Scope steps 2, 3 and 6 and acceptance criterion 3 | The evidence and the backlog quote the summary as "skipped: state is empty"; `drift.yml:133` writes "skipped: <env> has no state (state is empty), so there is nothing to compare. No plan, no issue.", so a search for the quoted phrase finds nothing. The backlog Scope also describes `-out=tfplan`, `terraform show -no-color tfplan` and a matrix key `environment`; the workflow pipes the plan text into `plan.txt`, saves no plan file (ADR 0009 records this) and names the key `env`. | BA: quote the real text in the evidence, and align the backlog Scope with `drift.yml`. |
| R15-05 | info | `docs/runbook.md:580`; `docs/learning/task-15.md`, "Lịch chạy của GitHub" | GitHub: notifications for a scheduled workflow go to the user who created it; after another user changes the cron syntax, to that user; after a disable and re-enable, to the user who re-enabled it. The documents name only the second rule. In this one-person repository the result is the same. Drift itself sends no failure mail: the alert is the new issue, which reaches the PO only through the repository's watch and notification settings. | Optional: complete the sentence. PO: check on the drill that the issue sends a notification (section 8). |
| R15-06 | info | `docs/adr/0009-drift-detection.md:17`; `drift.yml:142-145` | "Only exit code 1 makes the job red" holds for the plan step. `terraform init`, an error of `terraform state list` and a failed `gh` call also make the job red. A failed `gh` call after drift was found means no issue: the red run is then the only signal. This matches the intent ("a red run means the check is broken"). | Optional: "only a failure of the check itself, such as plan exit code 1, makes the job red". |
| R15-07 | info | `docs/adr/0009-drift-detection.md:19` | Issues of a public repository are public. The issue holds the plan: resource IDs, private addresses, names and attribute values (sensitive values are redacted by Terraform, the account ID by `sed`). The job summaries of `ci.yml` already show the same text; ADR 0009 does not say that the drift issue makes it public. | Add one sentence to ADR 0009 Consequences. |
| R15-08 | info | `drift.yml:211` | `head -c 60000` cuts bytes. If the plan text holds multi-byte UTF-8 characters, a cut can split one; the body then ends with an invalid sequence, which at worst shows as a replacement character. The character count stays at or below the byte count, so the limit holds. Whether this plan output holds non-ASCII text was not checked. | None. |
| R15-09 | info | `app/test/drift-workflow.test.js:458` | The assertion message "the search also finds longer titles, so jq keeps only the exact title" still describes `--search`, which the tech lead's commit removed. | Optional: "the list holds every open title, so jq keeps only the exact title". |
| R15-10 | info | `scripts/check.ps1`, `.github/workflows/ci.yml` | No step checks the bash of the workflows (no `shellcheck`, no `actionlint`); PyYAML and Checkov read the YAML only. The QA test adds a quote and block balance check, which catches simple errors only. | Optional, later and with the tech lead's approval of a new tool: `actionlint` pinned by version, which also runs `shellcheck` on `run` scripts. |
| R15-11 | info | `drift.yml:58-61` | `issues: write` applies to the whole job. The QA test shows the token reaches only the issue step through `env`, but every action of the job can still read `github.token` through its default inputs (`actions/checkout` has a `token` input). Two jobs (plan without `issues: write`, issue with it and no AWS role) would narrow this, at the cost of passing the masked plan between jobs. | None now; accepted, as the pinned actions are the same as in `ci.yml` and `cd.yml`. |

## 7. Not checked, and why

- Anything on GitHub or AWS: a real scheduled or manual run, the OIDC exchange for `ref:refs/heads/main` from a schedule, the issue and the comment created by the job token, the notification of the issue, CloudTrail. No credentials, and the tester may not call GitHub or AWS. They are in the PO checklist.
- The bash scripts were not run: `bash` is not on the tester's command list. The exit code handling was checked against the bash manual (2.4), and the QA test checks quotes and blocks.
- Whether `aws cloudtrail lookup-events` accepts `--max-results` (R15-02): `aws` is not on the tester's command list.
- Whether issues and comments created by the drift workflow count as "repository activity" for the 60-day rule of scheduled workflows: GitHub does not define the term on the page read.
- Whether the tag line appears under `tags_all`, `tags` or both: to see on the drill, as the runbook says.
- How long `CreateTags` takes to appear in Event history: to see on the drill.
- `pwsh` 7 and PyYAML: not on the tester's command list (the tech lead parsed `drift.yml` with PyYAML).
- Mutations of `drift.yml`: the tester may not edit it; the positive control of the QA test runs broken copies in memory instead. The dev's mutations are in the learning note ("Thử phá").

## 8. Manual checks for the PO after the merge

These follow `docs/evidence/task-15.md`, `docs/learning/task-15.md` and `docs/runbook.md`, "Handling drift (Task 15)". The schedule and **Run workflow** exist only after the branch is merged into `main`. Every `aws` command here only reads; the steps marked **changes AWS** or **changes GitHub** are the owner's. Mask the account ID in everything you paste.

Before the drill:

- [ ] `scripts/check.ps1` (no `-Skip*`): every step PASS, `node --test (app)` included.
- [ ] Repository variables `TF_STATE_BUCKET` and `AWS_PLAN_ROLE_ARN` exist (Task 13). `aws sts get-caller-identity`: `Arn` ends with `user/devop2-admin`.
- [ ] **Actions** lists **Drift detection** with the daily schedule and **Run workflow**.

First run, dev and prod torn down:

- [ ] **Run workflow** on `main`. Two jobs, `drift (dev)` and `drift (prod)`, both green; each summary says `skipped: <env> has no state (state is empty), so there is nothing to compare. No plan, no issue.` No new issue.
- [ ] If an environment was never deployed (no state object in the bucket), its job is green with the same text. If it is red and the log shows "No state file was found", stop and report.

Deploy dev (**changes AWS**, about 0.128 USD per hour):

- [ ] In `envs/dev`: `terraform init -backend-config=backend.hcl`, `terraform plan -out=tfplan` (`Plan: 43 to add, 0 to change, 0 to destroy.` from an empty state), then deploy the saved plan: `Apply complete! Resources: 43 added, 0 changed, 0 destroyed.`
- [ ] **Run workflow** on `main`: dev green with `No drift: the resources match the code on main.`; prod skipped. If dev reports drift without any console change, read runbook step 3 (code not deployed, newer AMI) and note the cause.

Console change and issue:

- [ ] **changes AWS**: VPC console, `devop2-dev-vpc`, **Tags**, change `Owner` to `drift-test`. Note the time and its time zone.
- [ ] **Run workflow** on `main`. `drift (dev)` is **green**; its summary has the `Plan:` line and `Drift found. New issue: <URL>`. `drift (prod)` skipped.
- [ ] Issue `Drift detected: dev`: the run link, the time in UTC, the `Plan:` line, and under **Plan of envs/dev (account ID masked)** the resource `module.network.aws_vpc.this` with `~` and `"Owner" = "drift-test" -> "<owner>"`; `Plan: 0 to add, 1 to change, 0 to destroy.` Note whether the line is under `tags_all`, `tags` or both.
- [ ] Ctrl+F for your account ID in the issue, the job summary and the job log: not found. Also no 12-digit number in the issue.
- [ ] A notification (web or email) arrived for the new issue (R15-05). If not, check **Watch** and the notification settings.
- [ ] Second **Run workflow** on `main`: a comment with a new plan on the same issue; no second issue; the summary says `Comment added to the open issue #<N>`.

CloudTrail:

- [ ] Console, **CloudTrail**, **Event history**, Region `ap-southeast-1`, **Event name** = `CreateTags`: an event with user `devop2-admin` at the time noted above; the request names the VPC and the tag. Note how long it took to appear.
- [ ] CLI (read-only): `aws cloudtrail lookup-events --region ap-southeast-1 --lookup-attributes AttributeKey=EventName,AttributeValue=CreateTags --max-items 5 --query "Events[].[EventTime,EventName,Username]" --output table`. If the documents still say `--max-results` (R15-02), try that form too and note whether it works.
- [ ] Screenshot of the event record with the account ID masked (`userIdentity`, `recipientAccountId`, ARNs).

Revert and close:

- [ ] In `envs/dev`: `terraform plan -out=tfplan` shows only the tag of the VPC (`Plan: 0 to add, 1 to change, 0 to destroy.`); if it shows more, stop and read it. **changes AWS**: deploy the saved plan, `Resources: 0 added, 1 changed, 0 destroyed.`
- [ ] **Run workflow** on `main`: dev `No drift`. The issue is still open.
- [ ] **changes GitHub**: close the issue by hand with a comment that links the run.

Teardown and the next schedule:

- [ ] **changes AWS**: tear dev down with the "End-of-session checklist" (`Destroy complete! Resources: 43 destroyed.`); no load balancer and no available NAT gateway with `Project = devop2`.
- [ ] The next scheduled run: dev and prod skipped. Note the start time of the run against 01:00 UTC (R15-01); if no scheduled run appears that day, note it too.

Conclusion: the workflow, the tests and the runbook meet the 4 issue criteria and the backlog criteria that can be checked without GitHub and AWS; the R14 fixes are in place; the two minor findings are documentation fixes for the start of the next task. **VERDICT: PASS**
