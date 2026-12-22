# QA review: Task 16 (documentation, evidence and cleanup) and the fixes for R15-01 to R15-09 and R13-03

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Date | 2026-12-22 |
| Branch | `task-16-wrap-up`, compared with `38e5aff` |
| Commits reviewed | `git log --oneline 38e5aff..HEAD`: 20 commits, `git diff --stat 38e5aff..HEAD`: 25 files, 1348 insertions, 204 deletions (section 1.1). HEAD was `6dbd4c4`; `git status --short` was empty before QA started. |
| Reviewed against | `docs/backlog/task-16.md` (Scope, 14 acceptance criteria, Definition of Done); issue "Task 16" in `scripts/create-task-issues.ps1` (4 criteria); `docs/evidence/task-16.md`; `docs/qa/review-task-15.md`, section 6 (R15-01 to R15-11); `docs/qa/review-task-13.md`, R13-03; `docs/conventions.md`; the tech lead's assignment (owner steps on the final code of `main`, branch `task-16-evidence`) |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked); TFLint 0.66.0 with ruleset AWS 0.50.0; Checkov 3.4.15; Node.js v26.15.1; Windows PowerShell 5.1. GitHub Actions, GitHub and AWS were not used (no push, no credentials for the tester). |

Line numbers refer to the files at `6dbd4c4`, and to the QA test file at the QA commit.

Severity scale, as in `docs/qa/review-task-02.md`:

- **blocker**: wrong or insecure behavior, or a broken quality gate. Fix before the pull request merges or before anything is deployed.
- **major**: a requirement from the backlog, the plan or the conventions is missing or unproven. Fix before Task 16 is marked done.
- **minor**: a gap in code, tests, validation or documentation with low risk. Fix at the start of the next round.
- **info**: an observation or a question. No change required.

## Summary

- No blocker and no major finding. Four minor findings (R16-01, R16-02, R16-03, R16-06) and five info findings (section 6).
- **R16-01:** the runbook says the CI deployment roles "cannot schedule or cancel anything" on the alerts key. `protect-bootstrap` denies `kms:ScheduleKeyDeletion` but not `kms:CancelKeyDeletion` or `kms:EnableKey`, and `PowerUserAccess` allows both through the key policy statement `AccountManagesTheKey`. Cancelling is harmless, but the sentence is wrong.
- **R16-02:** the `markdown links` step does not check the result of `git ls-files`. If Git fails (not a checkout, "dubious ownership"), the list is empty and the step prints `PASS` after checking nothing.
- **R16-03:** evidence 10 and evidence 03 to 07, 09, 11 and 13 still expect the plan counts of their own task branch; on the final code of `main` the first plans are 43 (dev) and 45 (prod). Evidence 13 also expects one inline policy on `devop2-ci-plan`; the final code has two.
- **R16-06:** three learning notes, older than Task 16, still name `docs/plan.md`, `D-11`, `D-06` and "quyet dinh 16" (Vietnamese for "decision 16").
- `scripts/check.ps1` (full, no `-Skip*`) exits 0 with every step PASS, before and after the QA test, including `PASS  markdown links`. `node --test`: 146 passed before QA, 163 after. Checkov: 179 passed, 0 failed, 28 skipped. No new Checkov skip.
- The `markdown links` step was tested from outside with a staged file of 30 link cases (section 2.3): it reported exactly the 14 lines it should report, in the form `<file>:<line>: <target>`, ended with `FAIL  markdown links` and exit code 1. The tech lead's demo is confirmed. The cases also showed link forms that the step does not read (R16-04); none of them occurs in the repository, and a QA test now guards that.
- README: every one of the 10 problem rows links the evidence files of the backlog mapping (14 links), and every anchor of a relative link in the published Markdown files names a real heading (QA test, section 5). Tool versions, job names, the cron `17 1 * * *`, the NAT layout and the ports match the code.
- `docs/architecture.md` matches the code on every claim checked (section 2.4), its dev and prod table matches `envs/*/terraform.tfvars` and the backend keys, it is ASCII with LF, and its 8 Mermaid diagrams avoid the known syntax pitfalls (not rendered; read and checked by a QA test).
- Every ADR has its six parts, except ADR 0001 and ADR 0007 as decided. The ADR 0007 register and the 19 inline `checkov:skip` comments match in both directions.
- `docs/cost-estimate.md`: every hourly line, total, 730-hour total and session estimate adds up (QA test); every unit price has a source and a date.
- R15-01, R15-02, R15-03, R15-05, R15-06, R15-07, R15-09 and R13-03 are fixed (section 4).
- Counted from the code: a full plan of the final code creates 43 resources in `bootstrap/`, 43 in `envs/dev` and 45 in `envs/prod`, as `docs/evidence/task-16.md`, "Resource counts", says (section 2.4).
- QA added one JavaScript file with 17 tests, all passing, with a positive control for every checker (section 5).

## 1. Commits and files

### 1.1 Commits

| Commit | Message (shortened) | Main files |
|---|---|---|
| `e71de5f` | ci(check): add markdown link check step | `scripts/check.ps1:10-11`, `:240-338` (tech lead) |
| `62cc0f3` | docs(backlog): align backlogs 10, 13, 15 and evidence 15 with code | `docs/backlog/task-10.md`, `task-13.md`, `task-15.md`, `docs/evidence/task-15.md` (R15-04) |
| `8c76fa0` | ci(drift): run the daily drift check at 01:17 UTC ... and fix a test message | `.github/workflows/drift.yml:19-25`, `:38`, `:146-149`; `app/test/drift-workflow.test.js:214-222`, `:460` (R15-01, R15-06, R15-09) |
| `6e7f71c` | docs(drift): explain the 01:17 schedule, dropped runs, notifications, lock waits and public issues, and use --max-items | ADR 0009, `docs/runbook.md`, "Handling drift (Task 15)", "CD deployments (Task 14)", `docs/learning/task-15.md` (R15-01, R15-02, R15-03, R15-05, R15-07) |
| `2d718f8` | docs(learning): add the CloudTrail step for the AssumeRoleWithWebIdentity event ... | `docs/learning/task-13.md`, step 6 (R13-03) |
| `c7fb44d` | docs(evidence): fix the region note and console button in task 10 ... | `docs/evidence/task-10.md`, `docs/backlog/task-10.md` |
| `63698a8` | docs(evidence): rewrite the task 16 evidence ... | `docs/evidence/task-16.md` |
| `813707e` | docs(tasks): track the agent work of tasks 6 to 16 | `docs/tasks.md`, `AGENTS.md` |
| `111078d` | docs(runbook): add the rollback cases and the alerts key deletion, and name the Region in every AWS CLI command | `docs/runbook.md` |
| `9489bc5` | docs(backlog): describe the markdown links step as built and the single owner run on main | `docs/backlog/task-16.md` |
| `42be184`, `c289c06` | docs(cost): fill in sections 2 to 7; mark the Cost Explorer filter names as to verify | `docs/cost-estimate.md` |
| `853ed66` | docs(evidence): record the broken link demo of the markdown links step | `docs/evidence/task-16.md`, "Links step fails on a broken link" (tech lead) |
| `06b0d56` | docs(readme): link the evidence of every problem and update the status, diagram, modules, pipelines, tools and roadmap | `README.md` |
| `ec8b133` | docs(architecture): describe the components by layer, the six flows, the security layers and the dev and prod differences | `docs/architecture.md` (new, 383 lines) |
| `82e2541` | docs(learning): add the task 16 note ... | `docs/learning/task-16.md` (new) |
| `48e0e67` | docs(evidence): match evidence 08, 12, 14 and 16 to the final code ... | `docs/evidence/task-08.md`, `task-12.md`, `task-14.md`, `task-16.md`, ADR 0008 |
| `b26de68`, `6dbd4c4` | docs(runbook): keep account IDs out of read command output; remind to mask the account ID in local output | `docs/runbook.md` |
| `1424b29` | docs(learning): note the permissions boundary on the final code | `docs/learning/task-08.md` |

### 1.2 Files

| File | How reviewed |
|---|---|
| `scripts/check.ps1:240-338` (`Get-BrokenMarkdownLink` and the step) | Read line by line; black-box run with 30 staged link cases (2.3); QA test on the source patterns and a JavaScript copy of the parser (section 5) |
| `README.md` | Problem table, anchors, status line, roadmap, Documentation, Pipelines, Tools, Mermaid; claims against `ci.yml`, `cd.yml`, `drift.yml`, the lock files, `.tflint.hcl`, `envs/*/terraform.tfvars` (QA tests) |
| `docs/architecture.md` (383 lines) | The claims of sections 3 to 7 that name code, against the module, root, app and workflow code (2.4); dev and prod table, ADR links, ASCII and Mermaid by QA test |
| `docs/adr/0001` to `0009` | Parts by QA test; ADR 0007 register against the code by QA test; the ADR 0008 and 0009 diffs read (section 4) |
| `docs/runbook.md` | Read in full (797 lines). Rollback and key deletion against the AWS CLI reference, the KMS pricing page and the provider source (2.2); headings, Region and write marks by QA test |
| `docs/cost-estimate.md` | Arithmetic by hand and by QA test (2.5) |
| `docs/evidence/task-08.md`, `task-10.md`, `task-12.md`, `task-13.md`, `task-14.md`, `task-15.md`, `task-16.md`; heads of `task-03.md`, `task-04.md`, `task-09.md`, `task-11.md` | Counts, boundary, teardown order, commands (2.4, R16-03) |
| `docs/learning/task-13.md`, `task-15.md`, `task-16.md`, `docs/backlog/task-16.md`, `docs/tasks.md`, `AGENTS.md` | Diff read; internal references by QA test |

## 2. Commands and main output

### 2.1 Quality gate

From the repository root, before and after the QA test was added:

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
Repository: C:\Users\a\Downloads\New folder\devop2-aws-terraform

==> compare envs (dev, prod)

==> markdown links
...
PASS  terraform test (envs/prod)
PASS  tflint --init
PASS  tflint --recursive
PASS  checkov
PASS  node --test (app)

All checks passed.
(exit code 0 at 6dbd4c4, and again with the QA test and this review file staged)

PS> checkov --config-file .checkov.yaml --compact --quiet
Passed checks: 179, Failed checks: 0, Skipped checks: 28   (as Task 15)

PS app> node --test
tests 163
pass 163
fail 0                                  (146 before QA, + 17 in qa-task16-docs.test.js)
```

### 2.2 Sources read on 2026-12-22

- AWS CLI reference: [`kms cancel-key-deletion`](https://docs.aws.amazon.com/cli/latest/reference/kms/cancel-key-deletion.html) (the key is `Disabled` after a cancel; use `enable-key`; `--key-id` takes the key ID or key ARN); [`kms schedule-key-deletion`](https://docs.aws.amazon.com/cli/latest/reference/kms/schedule-key-deletion.html) (`--pending-window-in-days` 7 to 30, default 30; `PendingDeletion`; aliases deleted with the key); [`autoscaling cancel-instance-refresh`](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/cancel-instance-refresh.html) (`ActiveInstanceRefreshNotFound`; no roll back of changes; `--wait-for-transitioning-instances` default true).
- [AWS KMS pricing](https://aws.amazon.com/kms/pricing/): 1 USD per key-month prorated hourly; the first and second rotation add 1 USD each; no charge while scheduled for deletion; a cancelled deletion is billed "as though it was never scheduled for deletion"; 20,000 free requests per month across all Regions.
- Terraform AWS provider v6.75.0 source, `internal/service/kms/key.go`, `findKeyByID`: a key in `PendingDeletion` or `PendingReplicaDeletion` returns `NotFoundError`, so Terraform treats it as deleted (runbook, "What stops working").

### 2.3 The markdown links step, from outside

The step was run on a file that Git tracks: QA staged a scratch version of this file with `git add`, ran `powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1 -SkipTflint -SkipCheckov`, then replaced the scratch content with this review. The cases, by line of the scratch file:

| Lines | Case | Expected by the backlog | Result |
|---|---|---|---|
| 3-10 | A tracked file; a folder (`../adr/`); `/README.md`; a missing anchor; a `?query`; a title in quotes; an `https:` URL; `<link>` | pass or skip | Not reported |
| 11-14 | A link in inline code; a link in a fenced block | skip | Not reported |
| 15 | `missing-file.md` | fail | `docs/qa/review-task-16.md:15: missing-file.md` |
| 16 | `../../../outside.md` (outside the repository) | fail | reported, line 16 |
| 17 | `../plan.md` (exists on disk, ignored by Git) | fail | reported, line 17 |
| 18 | `Review-Task-15.md` (wrong case) | fail on GitHub | reported, line 18 (the comparison is ordinal) |
| 19 | a backslash path | fail on GitHub | reported, line 19 |
| 20 | `test%20dir` | fail | reported, line 20, with the undecoded target |
| 21 | `/../README.md` | fail | reported, line 21 |
| 22 | an image `![...](missing.png)` | fail | reported, line 22 |
| 23 | `../../envs/dev/build/x.zip` (ignored folder) | fail | reported, line 23 |
| 24 | a drive letter `C:/Users/...` | fail | **not reported**: the scheme rule takes `C:` for a URL scheme (R16-04) |
| 25 | `/` (repository root) | pass | Not reported |
| 26-28 | a reference link and its definition `[r]: missing-ref.md` | fail | **not reported**: definitions are not read (R16-04) |
| 30 | `<a href="missing-html.md">` | fail | **not reported**: HTML is not read (R16-04) |
| 31 | a target with parentheses | fail | reported as `../evidence/task-(1`, cut at the first `)` |
| 32-33 | a link in an HTML comment; escaped brackets | not a link on GitHub | reported (stricter than GitHub; harmless) |
| 34 | `docs%2Frunbook.md` | pass | Not reported |
| 35-41 | a four-backtick fence around a three-backtick line, then links after it | inside the fence: skip; after it: check | **inverted**: the inner line closes the fence for the step, so line 37 inside the fence was reported and line 39 after the fence was skipped (R16-04) |

Output, then the Summary:

```text
==> markdown links
  docs/qa/review-task-16.md:15: missing-file.md
  docs/qa/review-task-16.md:16: ../../../outside.md
  docs/qa/review-task-16.md:17: ../plan.md
  docs/qa/review-task-16.md:18: Review-Task-15.md
  docs/qa/review-task-16.md:19: ..\runbook.md
  docs/qa/review-task-16.md:20: ../../app/test%20dir/x.md
  docs/qa/review-task-16.md:21: /../README.md
  docs/qa/review-task-16.md:22: missing.png
  docs/qa/review-task-16.md:23: ../../envs/dev/build/x.zip
  docs/qa/review-task-16.md:31: ../evidence/task-(1
  docs/qa/review-task-16.md:32: missing-comment.md
  docs/qa/review-task-16.md:33: missing-escaped.md
  docs/qa/review-task-16.md:37: missing-after-inner.md
  docs/qa/review-task-16.md:41: missing-last.md

================ Summary ================
PASS  compare envs (dev, prod)
FAIL  markdown links

A relative link points to a file that Git does not track. Fix the path, or link to a tracked file.
(exit code 1)
```

Every case that the backlog names behaves as described: missing file, path outside the repository, ignored file, anchors and queries removed, `%XX` decoded, a leading `/` from the root, folders that hold a tracked file, URLs, anchors, placeholders, fences and inline code skipped. The step runs before the Terraform steps (`scripts/check.ps1:322-338`, before `# 1-2.`), so a broken link fails in a few seconds. Not run: `pwsh` 7 (not on the tester's command list); CI runs the step with `pwsh` on Ubuntu (owner checklist).

### 2.4 Documents against the code

| Claim | Where | Code | Result |
|---|---|---|---|
| Health check every 10 s, timeout 5 s, 2 and 2 checks; deregistration delay 30 s | architecture 5.1, 5.3; runbook drill 1 | `modules/alb/variables.tf` defaults | Pass |
| Idle timeout 60 s vs keep-alive 65 s; shutdown deadline 10 s; 404 and 405 bodies | architecture 3.4, 5.1 | `app/src/server.js` (`KEEP_ALIVE_TIMEOUT_MS`, `SHUTDOWN_TIMEOUT_MS`), `app/src/handler.js` | Pass |
| Boot: `dnf install -y nodejs24 unzip`, user `app`, `/opt/app/<version>` and `current`, `TimeoutStopSec=30`, journal tag | architecture 5.2 | `modules/compute/templates/user_data.sh.tftpl` | Pass |
| IMDSv2 hop limit 1, gp3 encrypted, no public IP, `update_default_version`, `latest_version`, grace 300, warmup 240, 100/200, basic monitoring, group metrics at 1 minute | architecture 4, 5.2, 5.3, 6; cost 5 | `modules/compute/main.tf`, `variables.tf` | Pass |
| `max_size` at least twice `min_size` | architecture 7 | `modules/compute/main.tf`, second `precondition` of the group | Pass |
| Single NAT in `azs[0]`, both private route tables to it; one per AZ in prod; endpoint on every private route table; default SG without rules | README diagram, architecture 4 | `modules/network/main.tf` (`local.nat_azs`, `aws_route.private`, `aws_vpc_endpoint.s3`) | Pass |
| Key rotation on, deletion window 7 days, key policy for `cloudwatch.amazonaws.com` with `aws:SourceAccount` and `aws:SourceArn` | architecture 3.1, 5.5; runbook key section | `bootstrap/main.tf`, `aws_kms_key.alerts`, `local.cloudwatch_alarm_condition` | Pass |
| CI roles: 3600 s sessions; plan role `ReadOnlyAccess` plus the lock objects and a Deny on the bootstrap state; deployment roles with the boundary, Deny on the other environment and on bootstrap | architecture 6 | `bootstrap/main.tf` (`ci_plan_*`, `ci_apply_*`, `workload_boundary`) | Pass |
| CI cannot schedule or cancel the key deletion | runbook `:750` | `bootstrap/main.tf`, `DenyAlertKeyChanges` lists `kms:ScheduleKeyDeletion` only | **Fail** for "cancel" (R16-01) |
| Boundary in evidence 08 (`envs/dev/main.tf:79-81`, `:89`; `modules/app-iam/main.tf:41`; statement `ReadAppReleases`) | evidence 08 | the cited lines | Pass |
| Resource counts 43 / 43 / 45 | evidence 08, 12, 14, 16; architecture 7 | Counted from the code: `envs/dev` network 20 (prod 22), security 6, alb 3, release 1, app-iam 6, compute 3, monitoring 4; `bootstrap/` random 1, two secure buckets 14, SSM parameter, key, alias, topic, subscription, budget, OIDC provider (7), plan role 6, boundary 1, two deployment roles 14 | Pass (43, 45, 43) |
| prod teardown: protection off through a saved plan, check `false`, then teardown with the same `-var`, 45 destroyed | runbook "Tear down prod (Task 11)", evidence 11, 14, 16 | `envs/prod/terraform.tfvars` (`alb_deletion_protection = true`), `modules/alb/main.tf` | Pass |
| Cleanup order: `DEV_AUTO_APPLY` off, prod, then dev; keep bootstrap and the key | evidence 14, 16; runbook "End-of-session checklist" | backlog Scope | Pass |

### 2.5 Cost arithmetic

- dev: 0.0590 + 0.0050 + 0.0252 + 0.0100 + 0.0264 + 16 x 0.096 / 730 (0.0021) = 0.1277 USD per hour; x 730 = 93.22; with the alarms 93.62.
- prod: 0.1180 + 0.0100 + 0.0252 + 0.0100 + 0.0528 + 0.0021 = 0.2181; x 730 = 159.22; with the alarms 159.62.
- Sessions: 0.0640 x 2 = 0.13; 0.0992 x 2 = 0.20; 0.1277 x 8 = 1.02; 0.2181 x 2 = 0.44. Example of section 4: 10 x 1.02 + 3 x 0.44 + 2 x 1.01 = 13.54.
- One more instance: t3.micro 0.0132 + 8 x 0.096 / 730 = 0.0143; t3.small 0.0275.
- KMS: 1 USD per month the first year, 2 the second, 3 from the third (rotation every 365 days, the default of `enable_key_rotation = true`), as the pricing page says (2.2).

All match the document. Sections 4 and 7 have empty tables for the owner's numbers, and the status stays "draft" until they are filled, as the backlog says.

### 2.6 Secrets, account IDs and internal references

| Check | Command or test | Result |
|---|---|---|
| Internal decision codes and local-only files in the diff | `git diff 38e5aff..HEAD --stat "-G(D-[0-9]{2}\|plan[.]md\|handoff[.]md\|[Dd]ecision [0-9]\|quy.t .nh [0-9])"` | `AGENTS.md` and `docs/tasks.md` only: the team files, Vietnamese; `docs/tasks.md` removed its reference to the plan |
| 12-digit numbers in the diff | `git diff 38e5aff..HEAD --stat "-G[0-9]{12}"` | None |
| Non-ASCII outside the learning notes in the diff | `git diff 38e5aff..HEAD --stat "-G[^ -~]" -- . ":(exclude)docs/learning"` | `AGENTS.md` and `docs/tasks.md` only (Vietnamese team files) |
| The whole published set (README, docs except the team files and QA, module READMEs, Terraform, `.github`, `scripts`, `app/src`) | QA test "the published files hold ..." | Nothing new. Older: R16-06, R16-07; the runbook has no final newline (R16-09) |

## 3. Acceptance criteria and their checks

### 3.1 Issue "Task 16" in `scripts/create-task-issues.ps1`

| Criterion | Check | Result |
|---|---|---|
| README links evidence for all 10 problems | QA tests "every row of the README problem table links the evidence that the backlog maps to it" and "every anchor of a relative link names a heading of its target" | Pass |
| docs/architecture.md, ADRs and the runbook are reviewed | QA tests on architecture (3), ADRs (2), runbook (2); section 2.4 | Pass, with R16-01 |
| Every relative link in README and docs points to an existing file | `PASS  markdown links` (2.1); black-box run (2.3); QA tests on the fence rule and on link forms the step does not read | Pass, with R16-02 and R16-04 |
| dev and prod are destroyed; only bootstrap remains | Owner, not verifiable now (section 8) | Owner |

### 3.2 Backlog `docs/backlog/task-16.md`

| # | Criterion (short) | Check | Result |
|---|---|---|---|
| 1 | README links evidence for all 10 problems, as mapped | QA test "every row of the README problem table ..." (mapping copied from the backlog); the anchors of the 14 links by the anchor test | Pass |
| 2 | Status line, roadmap, Documentation; Task 17 optional and not done | QA test "the README status line, roadmap and Documentation section ..." | Pass (R16-05 on the roadmap rule) |
| 3 | `docs/architecture.md`: components, six flows, security layers, dev and prod, ADR links, English, ASCII | QA tests "docs/architecture.md has the layers ...", "the dev and prod table ...", "the Mermaid diagrams ..."; 2.4 | Pass |
| 4 | ADR parts; ADR 0007 rows true and inline skips exist; runbook "(Task NN)" sections have content | QA tests "every ADR has its parts ...", "the ADR 0007 register and the inline checkov:skip comments match in both directions", "every runbook section of a task has content ..." | Pass. Whether each row is still true was read, not re-run: QA cannot remove a skip outside `tests/` (section 7) |
| 5 | Rollback: app release, infrastructure change, failed instance refresh, state, with risks | QA test (four subsections, `**Risk:**`); read against the CLI reference (2.2) | Pass |
| 6 | KMS key stays; schedule, cancel, what stops working | QA test (subsections, `--pending-window-in-days 7`, `cancel-key-deletion`, `enable-key`); 2.2 | Pass, with R16-01 |
| 7 | Cost sections 2-7; prices with source and date; sections 4 and 7 with real numbers | QA test "the sums ... add up"; 2.5 | Pass for 2-7 and the sources; the real numbers are the owner's (section 8) |
| 8 | `markdown links` checks every tracked `.md` file; Summary `PASS  markdown links` | 2.1; source read (`git -C $RepoRoot ls-files`, `scripts/check.ps1:325`) | Pass, with R16-02 |
| 9 | The step fails on a broken link; the tech lead shows it once | Tech lead's run (`docs/evidence/task-16.md`, boxes ticked); QA black-box run (2.3) | Pass |
| 10 | No committed file links to an ignored or untracked file | 2.1, 2.3 (cases 17 and 23) | Pass |
| 11 | Owner's checklist outside the repository; summary table in the evidence | `docs/evidence/task-16.md`, "Owner's checklist: main steps in order" (9 steps). The full list is kept outside the repository, so QA cannot cite it here | Pass for the table |
| 12 | dev and prod destroyed; tag search shows only `Environment = bootstrap` | Owner (section 8); commands in `docs/evidence/task-16.md`, "Final cleanup" | Owner |
| 13 | No NAT gateway, load balancer, running instance or Elastic IP; `DEV_AUTO_APPLY` is `false` | Owner (section 8) | Owner |
| 14 | `scripts/check.ps1` passes | 2.1 | Pass |

Definition of Done: tests first cannot be shown from the history; the only code change with a test is the cron (`8c76fa0` changes the workflow and its test in one commit). CI on the pull request, the merge and the cleanup are the owner's. No ADR was needed: ADR 0008 and 0009 got factual corrections, not new decisions (section 4).

## 4. Fixes for the earlier findings

| ID | Fix | Check | Result |
|---|---|---|---|
| R15-01 | Cron `17 1 * * *` (`drift.yml:38`); the comment names the high-load start of the hour and dropped runs (`:19-25`); ADR 0009 Decision (`:14`) and Consequences (`:31`); runbook `:584`; dev test renamed and updated | `drift-workflow.test.js` "the only triggers are a daily schedule at 01:17 UTC ..."; QA test on the README cron | Fixed |
| R15-02 | `--max-items` in the runbook (two `lookup-events` commands), the learning note and evidence 15 (`:60`) | QA test: no `aws cloudtrail lookup-events` command with `--max-results` in any published file (the two sentences that name the old option are prose) | Fixed |
| R15-03 | ADR 0009 Consequences `:30` and runbook `:198`: a `deploy-dev` during a drift run can fail on the lock; run CD again | Read | Fixed (R16-08 on how to run it again) |
| R15-04 | Evidence 15 quotes the real summary texts; backlog 15 aligned | Read; `qa-task15-drift-workflow.test.js` "the messages the PO looks for match drift.yml" passes | Fixed |
| R15-05 | Runbook `:586`: the three notification rules, no failure mail on drift, the issue and the Watch setting | Read against the review of Task 15 | Fixed |
| R15-06 | `drift.yml:146-149` and ADR 0009 `:17`: "only a failure of the check itself, such as plan exit code 1" | Read | Fixed |
| R15-07 | ADR 0009 `:26`: drift issues of a public repository are public | Read | Fixed |
| R15-09 | `drift-workflow.test.js:460`: "the list holds every open title, so jq keeps only the exact title" | Read; test passes | Fixed |
| R13-03 | `docs/evidence/task-13.md`, "CloudTrail: the role assumption of a plan run" (table of fields, masking, the `credentials` block removed); `docs/learning/task-13.md`, step 6 and "Bao lai cho agent" | Read | Fixed |
| R15-08, R15-10, R15-11 | No change required | | Accepted |

## 5. QA tests

| File | Tests | Covers |
|---|---|---|
| `app/test/qa-task16-docs.test.js` | 17 | (1) `scripts/check.ps1` still holds the fence, inline code, link, scheme, anchor and query patterns, the ordinal comparison, `git -C $RepoRoot ls-files`, the red output and `Stop-WithFailure -Name 'markdown links' -ExitCode 1`, runs the step before the Terraform steps and stays ASCII; (2) the fence rule of the step agrees with CommonMark in every published Markdown file, so no nested fence makes it skip or misread lines; (3) no published file uses a reference definition, an HTML `href`/`src` or a drive-letter target that points to a local path (R16-04); (4) every anchor of a relative link to a Markdown file, or within the file, is the GitHub anchor of a heading of the target (lowercase, punctuation removed, spaces to hyphens, `-1` for repeats); (5) the README problem rows 1 to 10 link the evidence files of the backlog mapping; (6) status line, 16 ticked items and an unticked optional Task 17, Documentation links; (7) README versions, job names and cron against `ci.yml`, `cd.yml`, `drift.yml`, `.tflint.hcl` and the lock files; (8) the ten rows of the dev and prod table of `docs/architecture.md` against `envs/*/terraform.tfvars` and the backend keys; (9) its layer headings, a diagram in each of the six flows, the six security layers, a link to every ADR, ASCII and LF; (10) Mermaid: known diagram type, no `end` node ID, no unquoted label with brackets or quotes, no `;` or `#` in a sequence message; (11) ADR title, Date, Status and non-empty parts, Alternatives considered except ADR 0001 and 0007; (12) ADR 0007 register rows and the 19 inline `checkov:skip` comments (check, root or module, resource address) are equal, every skip has a reason, no global skip; (13) every runbook "(Task NN)" section has content, Rollback has the four cases and a `**Risk:**`, the key section has its parts and commands; (14) every AWS CLI command of the runbook (code and inline) names `--region ap-southeast-1` (IAM excepted) and every write command has "changes AWS" in the lines before it; (15) the cost sums, the 730-hour totals and the session estimates, and a source and date for every unit price; (16) the published files hold no internal reference, 12-digit number other than the AWS examples, email other than the placeholders, secret pattern, CRLF, missing final newline, `lookup-events` with `--max-results`, or non-ASCII outside the learning notes, with the older findings R16-06, R16-07 and R16-09 listed by name; (17) positive control |

All 17 pass on the current code (`node --test test/qa-task16-docs.test.js`: 17 pass, 0 fail). The positive control feeds each checker a broken input: a nested fence, the three unread link forms, a wrong anchor and a missing target, three Mermaid faults, a register with two resources in one row, a command without the Region and an unmarked write command, a wrong total, a wrong 730-hour value and a wrong session value, and each kind of published-file problem; each must be reported. The first runs found the older problems that test 16 lists (R16-06, R16-07, R16-09); test 16 fails on any other problem, and also when one of them is fixed and its entry is not removed. No code change was needed. No Terraform test was added: this task changes no Terraform code.

Scratch files: none. The scratch cases of section 2.3 were staged as this file and then overwritten by this review in the same path before the commit.

## 6. Findings

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R16-01 | minor | `docs/runbook.md:750`; `bootstrap/main.tf`, `aws_iam_role_policy.ci_apply_protect_bootstrap`, statement `DenyAlertKeyChanges` | "The deployment roles of CI cannot schedule or cancel anything here". The statement denies `kms:ScheduleKeyDeletion`, `DisableKey` and others, but not `kms:CancelKeyDeletion` or `kms:EnableKey`. `PowerUserAccess` allows every KMS action, and the key policy statement `AccountManagesTheKey` hands the key to IAM, so a deployment role can cancel a scheduled deletion and enable the key. That keeps the alerts working, so it is not a risk, but an engineer who relies on the sentence is misled. | Dev: "cannot schedule the deletion (`protect-bootstrap` denies `kms:ScheduleKeyDeletion`); cancelling is not denied, which only keeps the key". No code change needed. |
| R16-02 | minor | `scripts/check.ps1:325` | `$trackedFiles = @(git -C $RepoRoot ls-files)` does not check `$LASTEXITCODE`. When Git fails, for example outside a checkout or with "detected dubious ownership" after a change of Windows user, it prints an error, the list is empty, no file is checked, and the step adds `PASS  markdown links`. Also, Git quotes paths with non-ASCII characters by default (`core.quotePath`), so such a file would be skipped silently and links to it would fail; no tracked file has such a name today. Seen by reading; not reproduced, because the tester cannot make Git fail. | Tech lead: fail the step when `git ls-files` exits non-zero or lists no `.md` file (the repository always has `README.md`); optionally use `git -c core.quotePath=false ls-files`. |
| R16-03 | minor | `docs/evidence/task-10.md:38`; `task-03.md:37`, `task-04.md:19`, `task-05.md`, `task-06.md`, `task-07.md`, `task-09.md:27`, `task-11.md:41`, `task-13.md:27` ("Expected numbers: see docs/learning/task-NN.md" or the counts of the task branch); `docs/evidence/task-13.md:36` | All AWS work runs once on the final code of `main`, where the first plan from an empty state is 43 (dev) and 45 (prod). Evidence 08, 12 and 14 now say so; evidence 10, which the tech lead listed, and the others still point to the numbers of their own branch (for example `Plan: 9 to add` in evidence 03, `Plan: 38 to add` in evidence 09). `docs/evidence/task-16.md` explains the difference once. Evidence 13 also expects "`ReadOnlyAccess` and the inline lock policy, nothing else" on `devop2-ci-plan`; the final code has two inline policies, `terraform-state-lock` and `deny-bootstrap-state` (`bootstrap/main.tf`, `aws_iam_role_policy.ci_plan_state`, `aws_iam_role_policy.ci_plan_deny_bootstrap_state` and `aws_iam_role_policies_exclusive.ci_plan`). | Dev or tech lead: add the sentence of evidence 08 to each plan block ("Expected on the final code of main: `Plan: 43 to add` ... while the state is empty"), and name both inline policies in evidence 13. |
| R16-04 | info | `scripts/check.ps1:268`, `:277`, `:281` | Link forms that the step does not read (2.3): a reference definition (`[r]: path`), an HTML `href` or `src`, and a drive-letter target (`C:/...`, taken for a URL scheme). A four-backtick fence around a three-backtick line inverts the fence state, so the step checks lines inside the fence and skips lines after it. A target with parentheses is cut at the first `)`. None of these occurs in the repository now. | None now: QA tests 2 and 3 fail when a published file starts to use one of them. Optional: count the fence length, and treat a single letter before `:` as a path. |
| R16-05 | info | `README.md`, "Roadmap"; `docs/backlog/task-16.md`, Scope; `docs/tasks.md`, items 23-25 | The backlog says the roadmap "ticks the tasks that are merged". The README ticks the tasks that are done in code and says so in the line above the list. Both read the same once the owner has merged every branch. In `docs/tasks.md`, items 23 to 25 of Task 16 are still unticked. | None for the README. Tech lead: tick items 23 to 25 after this review. |
| R16-06 | minor | `docs/learning/task-01.md:29` (`docs/plan.md`), `task-02.md:56` and `:133` (`D-11`), `task-06.md:136` (`D-06`) and `:155` ("quyet dinh 16") | Committed documents should not point to the local-only plan or use internal decision codes; the repository is public and the reader cannot see them. The lines are older than Task 16 (Tasks 1, 2 and 6). Task 16 cleaned the other files. | Dev: write the reason instead, for example "QA R2-02" for the budget name, "keep-alive longer than the ALB idle timeout" for `D-06`, "a false positive of a module scanned on its own" for decision 16; describe `docs/plan.md` in `task-01.md` without the path, or keep it if the tech lead accepts a learning note as a team file. Remove the entries from `knownProblems` in the QA test with the fix. |
| R16-07 | info | `docs/evidence/task-04.md:19` | The English evidence file quotes the Vietnamese heading "Buoc 1. Plan va apply" with its diacritics, the only non-ASCII text outside the learning notes and the team files. | Dev: "step 1 of docs/learning/task-04.md". Remove the entries from `knownProblems` with the fix. |
| R16-08 | info | `docs/runbook.md:198`; ADR 0009 `:30` | After a lock error of `deploy-dev`, the runbook says to run CD again with **Run workflow**. A manual run is also the signal that plans prod from an empty state (`cd.yml:9-12`, step "Check whether prod is deployed"), so while prod is torn down this retry also plans a full prod build and leaves `deploy-prod` waiting for an approval. **Re-run failed jobs** on the failed run keeps the `push` event, so `plan-prod` skips on an empty state (to verify on GitHub). | Optional: "Re-run failed jobs on the failed run; a new manual run also plans prod, so reject `deploy-prod` if prod is torn down". |
| R16-09 | info | `docs/runbook.md`, last line | The file has no final newline (`git diff` shows "No newline at end of file"); `.editorconfig` sets `insert_final_newline = true`. | Dev: add the newline. Remove the entry from `knownProblems` with the fix. |

## 7. Not checked, and why

- Anything on GitHub or AWS: the CI run of the step with `pwsh` on Ubuntu, the GitHub rendering of the anchors and of the 9 Mermaid diagrams (1 in the README, 8 in `docs/architecture.md`), the AWS CLI commands of the rollback and key sections, the Cost Explorer filters, the tag search, the teardown. No credentials, and the tester may not call GitHub or AWS. They are in the PO checklist.
- Mermaid was read and checked by a QA test for known pitfalls, not rendered.
- Whether each ADR 0007 row is still true was checked by reading the code and the reasons. Re-running Checkov with a skip removed, as the register does for `CKV2_AWS_5` and `CKV2_AWS_19`, needs an edit of a `.tf` file outside `tests/`, which the tester may not make.
- The `markdown links` step with `pwsh` 7 and with a failing Git (R16-02): not on the tester's command list.
- Whether **Re-run failed jobs** re-runs the skipped `plan-prod` after a failed `deploy-dev` (R16-08).
- The owner's full checklist, which is kept outside the repository.
- The resource counts were counted from the code, not from a mock plan run.

## 8. Manual checks for the PO after the merge

These follow `docs/evidence/task-16.md` and `docs/runbook.md`. Every `aws` and `gh` command here only reads, except the steps marked **changes AWS** or **changes GitHub**, which are the owner's. Mask the account ID in everything you paste.

On GitHub, after the pull request of Task 16 is open:

- [ ] Job `checks`: the Summary of `scripts/check.ps1` in the log has `PASS  markdown links` (the step under `pwsh` on Linux).
- [ ] On the rendered README, click each evidence link of the problem table (14 links): each opens the evidence file at the right heading.
- [ ] The README diagram and the 8 diagrams of `docs/architecture.md` render without "Syntax error in text".
- [ ] Optional, R16-02: on a clone with no `.git` folder the step would pass without checking; nothing to do unless the tech lead changes the step.

At the end, on the final code of `main` (`docs/evidence/task-16.md`, "Owner's checklist: main steps in order"):

- [ ] Each `Plan:` line of the first deployments is filled into "Resource counts": expected 43 (`bootstrap/`), 43 (`envs/dev`), 45 (`envs/prod`). Where an evidence file still expects another number (R16-03), write the real line and note "final code".
- [ ] `devop2-ci-plan`, **Permissions**: `ReadOnlyAccess`, `terraform-state-lock` and `deny-bootstrap-state` (R16-03).
- [ ] State encryption check: `ServerSideEncryption` of `bootstrap/terraform.tfstate` is `aws:kms`.

Cleanup, in this order (**changes AWS**, **changes GitHub**):

- [ ] `DEV_AUTO_APPLY` is `false`: `gh variable get DEV_AUTO_APPLY` prints `false`.
- [ ] prod: `terraform state list` first; then the plan with `-var="alb_deletion_protection=false"` shows `Plan: 0 to add, 1 to change, 0 to destroy.`; after it, `describe-load-balancer-attributes` prints `false`; then the teardown with the same `-var` ends with `Destroy complete! Resources: 45 destroyed.`
- [ ] dev: `Destroy complete! Resources: 43 destroyed.`
- [ ] `terraform state list` prints nothing in `envs/prod` and `envs/dev`.
- [ ] The tag search of "Final cleanup", step 4, prints only `bootstrap`. If it lists `dev` or `prod` for a deleted resource, note how long it stays.
- [ ] No NAT gateway (pending, available, deleting), Elastic IP, instance or load balancer with `Project = devop2`; both `describe-load-balancers --names` commands fail with `LoadBalancerNotFound`.
- [ ] KMS console: `alias/devop2-alerts` exists and is **Enabled**.
- [ ] The next day: Billing shows no new hourly NAT gateway, load balancer or EC2 charges.

Cost:

- [ ] Cost Explorer, monthly, grouped by tag `Environment`, credits excluded: fill the tables of `docs/cost-estimate.md`, sections 4 and 7, and `docs/evidence/task-16.md`, "Real cost"; note the real names of the filters marked "to verify"; then change the status line of the cost estimate from "draft".

Only if you close the project for good (runbook, "Delete the alerts key (Task 16)"):

- [ ] **changes AWS**: schedule the deletion with a 7-day window; `describe-key` shows `PendingDeletion` and the date. To undo: `cancel-key-deletion`, then `enable-key`, then the alarm drill.

Conclusion: the README, the architecture document, the ADRs, the runbook, the cost estimate and the evidence meet the backlog criteria that can be checked without GitHub and AWS; the `markdown links` step works as specified and fails on every broken link that the backlog names; the R15 and R13-03 fixes are in place. The four minor findings are documentation and gate fixes for the next round; the criteria that need AWS, GitHub or Cost Explorer are the owner's and are listed above.

VERDICT: PASS
