# QA review: Task 5 (security groups) and the clean-up that comes with it

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Date | 2026-12-22 |
| Branch | `task-05-security-groups`, compared with `0682826` |
| Commits reviewed | `git diff 0682826..HEAD`: `c48cfe6`, `4d50a30`, `ddd5b1d`, `efdf967`, `0e36ac5`, `4993ff0`, `cfc4cca` (section 1). HEAD was `cfc4cca` and `git status --short` printed nothing when the review started. |
| Reviewed against | `docs/backlog/task-05.md` (Scope, Acceptance criteria); issue "Task 05" in `scripts/create-task-issues.ps1:73-83` (criteria at lines 78-81); `docs/plan.md` section 4 (D-01, D-11, D-13); `docs/conventions.md`; `docs/evidence/task-05.md`; findings R2-02, R2-13, R4-07, R4-09 and R4-10 from the earlier reviews |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked); TFLint 0.66.0 with ruleset AWS 0.50.0; Checkov 3.4.15 |

Line numbers refer to the files at `cfc4cca`, and to the QA test files at `c508632`.

Severity scale, as in `docs/qa/review-task-02.md`:

- **blocker**: wrong or insecure behavior, or a broken quality gate. Fix before the pull request merges or before anything is deployed.
- **major**: a requirement from the backlog, the plan or the conventions is missing or unproven. Fix before Task 5 is marked done.
- **minor**: a gap in tests, validation or documentation with low risk. Under D-13, fix at the start of the next task.
- **info**: an observation or a question. No change required.

## Summary

- No blocker and no major finding. Each of the four Task 05 criteria in the issue script and the three test criteria in the backlog has a passing run. The two manual criteria (console check, Checkov) are covered: Checkov reports 0 failed, and the console check is in the PO checklist (section 8).
- `scripts/check.ps1` exits 0 before and after the QA tests: 19 PASS and 1 SKIP (no app yet). Checkov at the repository root reports 58 passed, 0 failed, 7 skipped (4 before this task, plus `CKV_AWS_260` and two `CKV2_AWS_5`).
- D-01 is done in code: no `backend "s3"` block holds a `bucket` line, and the runbook and learning notes 02 to 05 describe `backend.hcl`. D-11 is done: the budget is `devop2-bootstrap-monthly-budget`, and the amount rule matches the Budgets API pattern. R4-07, R4-09 and R4-10 are fixed.
- The plan sizes in the learning note are right: `26 to add` from an empty state, and `6 to add` on top of the 20 Task 3 and 4 resources (the note says the 6 was not run; QA ran it, 2.2).
- QA added 16 runs in 3 files: 6 for `app_port` edge cases, 9 for budget amounts, 1 for the dev root outputs.
- Open items: 2 minor and 7 info findings (section 6). R5-01: `docs/evidence/task-02.md` still names the old budget and the old state migration command. R5-02: no test shows that the security groups land in the dev VPC.

## 1. Commits and files

### 1.1 Commits

From `git log --oneline -10`:

| Commit | Message | Files |
|---|---|---|
| `c48cfe6` | refactor(backend): pass the state bucket name at init time (task 02) | `bootstrap/terraform.tf`, `envs/dev/terraform.tf`, `docs/runbook.md`, `docs/learning/task-02.md`, `task-03.md`, `task-04.md` |
| `4d50a30` | fix(bootstrap): rename the budget and match the Budgets amount format (task 02) | `bootstrap/main.tf`, `bootstrap/variables.tf`, `bootstrap/tests/bootstrap.tftest.hcl`, `docs/runbook.md`, `docs/learning/task-02.md` |
| `ddd5b1d` | feat(network): accept subnet blocks from /16 to /28 only (task 04) | `modules/network/variables.tf`, `README.md`, `tests/network.tftest.hcl` |
| `efdf967` | docs(learning): list the QA CIDR tests and explain the size rule (task 04) | `docs/learning/task-04.md`, `modules/network/README.md` |
| `0e36ac5` | feat(security): add load balancer and app security groups (task 05) | `modules/security/*`, `docs/adr/0007-checkov-exceptions.md` |
| `4993ff0` | feat(dev): wire the security groups into the dev root (task 05) | `envs/dev/main.tf`, `variables.tf`, `outputs.tf`, `terraform.tfvars`, `tests/dev.tftest.hcl` |
| `cfc4cca` | docs(learning): explain security groups and the dev plan size (task 05) | `docs/learning/task-05.md` |

`git diff --stat 0682826..HEAD`: 25 files, 1017 insertions, 36 deletions. No lock file changed, which fits a task without a new provider.

### 1.2 Files

| File | How reviewed |
|---|---|
| `modules/security/main.tf` (67 lines), `variables.tf` (27), `outputs.tf` (14), `versions.tf` (10) | Line by line |
| `modules/security/README.md` | Against the code |
| `modules/security/tests/security.tftest.hcl` (307 lines) | Line by line, run |
| `envs/dev/main.tf`, `variables.tf`, `outputs.tf`, `terraform.tfvars`, `terraform.tf`, `tests/dev.tftest.hcl` | Line by line, run |
| `bootstrap/main.tf`, `variables.tf`, `terraform.tf`, `tests/bootstrap.tftest.hcl` | Line by line, run |
| `modules/network/variables.tf`, `README.md`, `tests/network.tftest.hcl` (R4-07 part) | Diff, run |
| `docs/adr/0007-checkov-exceptions.md` | Against the inline skips (2.3) |
| `docs/runbook.md`, `docs/learning/task-02.md` to `task-05.md` | Backend and budget text (4.2); technical claims of `task-05.md` (5.4) |
| `docs/evidence/task-05.md` | Against the backlog and this checklist (section 8) |

## 2. Commands and main output

### 2.1 Quality gate

From the repository root at `cfc4cca`, before any QA change (Summary complete, test lines shortened to counts):

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
==> terraform test (bootstrap)         Success! 11 passed, 0 failed.
==> terraform test (modules/network)   Success! 44 passed, 0 failed.
==> terraform test (modules/secure-bucket) Success! 23 passed, 0 failed.
==> terraform test (modules/security)  Success! 12 passed, 0 failed.
==> terraform test (envs/dev)          Success! 4 passed, 0 failed.
==> checkov
File association not found for extension .py
Passed checks: 58, Failed checks: 0, Skipped checks: 7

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
PASS  terraform init (modules/security)
PASS  terraform validate (modules/security)
PASS  terraform test (modules/security)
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

With the QA tests in place, the same command printed the same Summary with exit code 0: bootstrap `20 passed` (11 + 9 QA runs), `modules/security` `18 passed` (12 + 6), `envs/dev` `5 passed` (4 + 1), Checkov unchanged at 58 / 0 / 7.

### 2.2 Plan size in envs/dev

A temporary test file in `envs/dev/tests/` (not committed; see R5-09) with the same `mock_provider` as `dev.tftest.hcl`. `terraform test "-filter=tests\<file>.tftest.hcl" -verbose -no-color`:

```text
# one run, command = plan, empty state
  # module.security.aws_security_group.alb will be created
      + name        = "devop2-dev-alb"
  # module.security.aws_security_group.app will be created
      + name        = "devop2-dev-app"
  # module.security.aws_vpc_security_group_egress_rule.alb_to_app will be created
      + from_port                    = 3000
      + referenced_security_group_id = (known after apply)
  # module.security.aws_vpc_security_group_egress_rule.app_https will be created
      + cidr_ipv4              = "0.0.0.0/0"
      + from_port              = 443
  # module.security.aws_vpc_security_group_ingress_rule.alb_http will be created
      + cidr_ipv4              = "0.0.0.0/0"
      + from_port              = 80
  # module.security.aws_vpc_security_group_ingress_rule.app_from_alb will be created
      + from_port                    = 3000
      + referenced_security_group_id = (known after apply)
  (plus the 20 module.network addresses of Tasks 3 and 4)
Plan: 26 to add, 0 to change, 0 to destroy.

# run 1: command = apply with plan_options { target = [module.network] }
# run 2: command = plan on that state
  run "qa_tmp_task05_plan"... pass
  (the same 6 module.security addresses, nothing else)
      + vpc_id      = "4kzken5t"        (both groups; aws_vpc.this has id "4kzken5t" in run 1)
Plan: 6 to add, 0 to change, 0 to destroy.
Changes to Outputs:
  + alb_sg_id               = (known after apply)
  + app_sg_id               = (known after apply)
```

Both numbers in `docs/learning/task-05.md`, Bước 1, are confirmed. The Task 5 code changes and replaces none of the 20 network resources. No rule has port 22 or `ip_protocol = "-1"`.

### 2.3 Checkov, check by check

`.checkov.yaml` sets `quiet: true`; inside the module folder Checkov does not read it and lists every check:

```text
PS modules\security> checkov -d . --framework terraform --compact
Passed checks: 25, Failed checks: 0, Skipped checks: 3
CKV_AWS_23, CKV_AWS_24, CKV_AWS_25, CKV_AWS_260, CKV_AWS_277, CKV_AWS_382 ... PASSED (groups and rules, where they apply)
Check: CKV_AWS_260 ... SKIPPED for resource: aws_vpc_security_group_ingress_rule.alb_http
    Suppress comment:  The public load balancer serves plain HTTP on port 80 until HTTPS arrives in Task 17.
    File: \main.tf:32-40
Check: CKV2_AWS_5 ... SKIPPED for resource: aws_security_group.alb
    Suppress comment:  The group is attached by the load balancer (Task 6) and the launch template (Task 9).
    File: \main.tf:10-19
Check: CKV2_AWS_5 ... SKIPPED for resource: aws_security_group.app
    Suppress comment:  The group is attached by the load balancer (Task 6) and the launch template (Task 9).
    File: \main.tf:21-30
```

| Skip | Inline comment | ADR 0007 row | Match |
|---|---|---|---|
| `CKV_AWS_260` | `modules/security/main.tf:33` | line 27: resource `aws_vpc_security_group_ingress_rule.alb_http`, reason "plain HTTP on port 80 until HTTPS arrives", remove when Task 17 | Yes: same resource, same reason, same removal condition. Allowed by decision 6 and decision 16 (a). |
| `CKV2_AWS_5` | `main.tf:11` (alb), `main.tf:22` (app) | line 28: both groups, "Task 5 creates the groups before the resources that use them", remove when Task 6 and Task 9 | Yes in substance. The inline text is the same on both groups, although each group is attached by one of the two resources (R5-05). Allowed by D-15 and decision 16 (a). |

The learning note's figure (25 passed, 3 failed before the skips) matches 25 passed and 3 skipped now. No other skip was added: the root scan went from 4 to 7 skipped.

### 2.4 Other read-only checks

- `git log --oneline --name-only -S"REPLACE-WITH-STATE-BUCKET-NAME"`: the placeholder was added in `2da6d5f` (4 files) and removed in `c48cfe6` from `bootstrap/terraform.tf`, `envs/dev/terraform.tf` and `docs/learning/task-03.md`. The only file left with it is `docs/qa/review-task-02.md`, a historical record.
- `git log --oneline --name-only -S"devop2-monthly-cost"`: still present in `docs/evidence/task-02.md` (R5-01), in `docs/learning/task-02.md` and `docs/runbook.md` (only as the name of a possible old budget, on purpose) and in `docs/qa/review-task-02.md`.
- `git log --oneline --name-only -S"terraform.tf:14"`: no commit, so no tracked file cites the old backend line. `docs/plan.md` (not tracked) still does (R5-06).

## 3. Acceptance criteria

| AC | Source | Criterion | Result | Evidence |
|---|---|---|---|---|
| AC-1 | Backlog AC 1; issue criterion 1 | The only ingress rule of the app group references the load balancer group and uses `app_port` | Pass | `modules/security/tests/security.tftest.hcl`, run `app_accepts_only_the_load_balancer` (lines 62-99): exactly one ingress rule on the app group (67-73); `referenced_security_group_id` is the load balancer group and no CIDR or prefix list (75-84); TCP 3000 (86-93). Run `custom_app_port` (215-240) shows that the port follows `app_port`. QA: `security_edge_cases.tftest.hcl`, runs `app_port_equal_to_http_port` and `app_port_equal_to_https_port` (5.2). |
| AC-2 | Backlog AC 2; issue criterion 2 | No rule has `from_port` or `to_port` 22 | Pass | Run `no_ssh_and_no_all_traffic_rule` (lines 170-213): every one of the 4 rules avoids 22 and any range that contains it (177-187); no `ip_protocol = "-1"` (190-200). Run `rejects_ssh_app_port` (273-281): `app_port = 22` fails validation. QA runs `accepts_app_port_below_ssh` and `accepts_app_port_above_ssh` prove that only 22 is reserved. |
| AC-3 | Backlog AC 3; issue criterion 3 | The only ingress rule of the load balancer group opens port 80 (from the internet) | Pass | Run `load_balancer_accepts_only_http` (lines 101-124): exactly one ingress rule on the load balancer group (106-112), TCP 80 from `0.0.0.0/0` (114-123). |
| AC-4 | Issue criterion 4 | Every rule is its own resource with a description | Pass | Run `security_groups`, assert at lines 46-54 (no inline `ingress` or `egress` on either group); run `no_ssh_and_no_all_traffic_rule`, assert at 202-212 (every rule has a description); group descriptions at 33-41. Checkov `CKV_AWS_23` passes for every group and rule (2.3). |
| AC-5 | Backlog AC 4 | The engineer deploys `envs/dev` and checks the inbound rules of both groups in the console | Manual, for the PO | `docs/evidence/task-05.md`, "Console checks"; section 8 |
| AC-6 | Backlog AC 5 | Checkov reports no failed check; `CKV_AWS_260` is skipped inline with a reason and listed in ADR 0007 | Pass | 2.1 (0 failed) and 2.3 (inline reason and ADR row match) |

Every "only" assert works by filtering a hand-written list of the 4 rule resources. A test cannot list every resource of a type, so a fifth rule resource would not be seen until someone adds it to the lists. The comment at `security.tftest.hcl:5-6` says so. Accepted as a test design limit (R5-08).

## 4. Scope, decisions and conventions

### 4.1 Task 5 scope

| # | Requirement | Source | Result | Evidence |
|---|---|---|---|---|
| S-01 | Inputs `name_prefix`, `vpc_id`, `app_port` (number, default 3000) | Backlog Scope | Pass | `modules/security/variables.tf:1-27`; `app_port` also rejects values outside 1-65535, fractions and 22 (lines 16-26) |
| S-02 | `aws_security_group.alb` and `.app`, each with a description, no inline rules | Backlog Scope | Pass | `main.tf:10-30`; AC-4 |
| S-03 | The four rule resources with the given ports and peers | Backlog Scope | Pass | `main.tf:32-67`; AC-1 to AC-3; run `egress_is_limited` (lines 126-168) for the two egress rules |
| S-04 | Outputs `alb_sg_id`, `app_sg_id` | Backlog Scope | Pass | `outputs.tf:1-9`; `security.tftest.hcl:56-59`. An extra output `app_port` (`outputs.tf:11-14`) exists only for root tests; harmless |
| S-05 | Module README: purpose, inputs, outputs, example | Backlog Scope; conventions | Pass | `modules/security/README.md`; inputs, outputs and test list match the code |
| S-06 | Wired into `envs/dev` | Backlog Scope | Pass, see R5-02 | `envs/dev/main.tf:20-26`; `variables.tf:51-54` (no default, so prod can reuse the file); `terraform.tfvars:19`; `outputs.tf:36-44`. Runs `dev_security` and `root_passes_app_port_to_security_module` (`dev.tftest.hcl:95-125`); QA run `root_outputs_follow_security_module` (5.2) |
| S-07 | `CKV_AWS_260` skipped inline and listed in ADR 0007 | Backlog Scope | Pass | 2.3 |
| S-08 | Learning note explains statefulness and why a console rule is not drift | Backlog Scope | Pass | `docs/learning/task-05.md`, "Khái niệm chính" |
| S-09 | Module files and version constraints | Conventions, "Module layout" | Pass | `versions.tf:2` (`>= 1.11`), `versions.tf:7` (`>= 6.0, < 7.0`); `main.tf`, `variables.tf`, `outputs.tf`, `README.md`, `tests/` present |
| S-10 | Names `devop2-<env>-<component>`; labels `alb`, `app`, `alb_http`, `alb_to_app`, `app_from_alb`, `app_https` | Conventions, "Naming"; backlog | Pass | Plan in 2.2: `devop2-dev-alb`, `devop2-dev-app`. Labels follow the backlog; two groups of the same type, so `this` does not apply |
| S-11 | Every variable has `type` and `description`; every output has `description` | Conventions | Pass | TFLint passes with `terraform_documented_variables` and `terraform_documented_outputs` on |

### 4.2 D-01: partial backend configuration

| Check | Result | Evidence |
|---|---|---|
| No `bucket` in any `backend` block | Pass | `envs/dev/terraform.tf:18-23` (`key`, `region`, `use_lockfile`, `encrypt`). The commented block in `bootstrap/terraform.tf:24-29` has no `bucket` line; `bucket = "<state bucket>"` at line 19 is part of the explanation of `backend.hcl`. No other root has a backend block yet. |
| `backend.hcl` is ignored by Git | Pass | `.gitignore:28` |
| Runbook describes `backend.hcl` | Pass | `docs/runbook.md`, "Bootstrap and state migration" steps 4, 5 and 7, and the new section "Backend configuration file": one line `bucket = "..."`, a PowerShell command that writes it, `init -backend-config=backend.hcl`, the CI form, and that `check.ps1` needs no file |
| Learning notes 02 to 05 | Pass | `task-02.md` Bước 2 (create `bootstrap/backend.hcl`, uncomment the block, init with `-backend-config`); `task-03.md` Bước 1 ("Không sửa `envs/dev/terraform.tf`") and Bước 2; `task-04.md` and `task-05.md` Bước 1 (`init -backend-config=backend.hcl`) |
| No tracked text tells the PO to edit `terraform.tf` to fill in the bucket | Pass for the runbook, the learning notes and the code; see R5-01, R5-06 and R5-07 | Remaining old text: `docs/evidence/task-02.md:35` (init command without `-backend-config`), `docs/backlog/task-02.md:42` ("add `backend "s3"` with the real bucket name"), and the untracked `docs/plan.md` |

Not checked: the `-backend-config` behavior against a real S3 backend (needs AWS). The Terraform documentation describes this file form for partial configuration ([S3 backend](https://developer.hashicorp.com/terraform/language/backend/s3), [partial configuration](https://developer.hashicorp.com/terraform/language/backend#partial-configuration)).

### 4.3 D-11: budget name and amount rule

| Check | Result | Evidence |
|---|---|---|
| Budget name `devop2-bootstrap-monthly-budget` | Pass | `bootstrap/main.tf:18`; run `creates_state_bucket_and_budget`, assert at `bootstrap.tftest.hcl:15-18` |
| Amount matches `([0-9]*\.)?[0-9]+` and is greater than zero (R2-13) | Pass | `bootstrap/variables.tf:22-33`. The pattern is anchored with `^` and `$` and the dot is escaped. Runs `rejects_exponent_budget`, `rejects_plus_sign_budget`, `rejects_trailing_dot_budget`, `rejects_infinite_budget`, `rejects_zero_decimal_budget`, `accepts_leading_dot_budget`; QA runs in 5.2 |
| Runbook and learning note mention the possible old budget | Pass | `docs/runbook.md`, step 3; `docs/learning/task-02.md`, Bước 1 point 6 |
| Evidence updated | Fail, minor | `docs/evidence/task-02.md:51` still says `devop2-monthly-cost` (R5-01). Plan row R2-02 says to update learning note and evidence. |

### 4.4 R4-07, R4-09, R4-10

| ID | Status | Evidence |
|---|---|---|
| R4-07 | Fixed | `modules/network/variables.tf`: size rule for public (new lines after the IPv4 rule, condition `16 <= prefix <= 28`) and private subnet lists. Runs `rejects_public_cidr_smaller_than_28`, `rejects_private_cidr_smaller_than_28`, `rejects_private_cidr_with_32_bits`, `accepts_smallest_subnets` (end of `network.tftest.hcl`). The /28 run uses `10.10.11.240/28`, the last /28 of a /24, which also checks the upper edge of the range. |
| R4-09 | Fixed | `modules/network/README.md` test list names `subnet_cidr_edge_cases.tftest.hcl`; `docs/learning/task-04.md` says "Tester thêm 3 file test" and lists it |
| R4-10 | Fixed | `docs/learning/task-04.md`: heading now "QA vòng 2" |

R4-08 (the `vpc_cidr` size message) was optional and is not changed; the provider still stops a /8 VPC during the plan.

## 5. Test design and edge cases

### 5.1 Gaps in the dev's tests, closed by QA runs

| Gap | Why the dev's runs miss it | QA run |
|---|---|---|
| Ports next to 22 | The dev's runs test 22 (rejected) and 1, 3000, 8080, 65535 (accepted). A rule written as a range around 22 would pass all of them | `accepts_app_port_below_ssh` (21), `accepts_app_port_above_ssh` (23) |
| `app_port` equal to another rule's port | With 80 or 443 the app rules share a port with `alb_http` or `app_https`; a filter by port instead of by group would mix them up | `app_port_equal_to_http_port`, `app_port_equal_to_https_port` (`command = apply`, so group IDs are known) |
| Root outputs swapped | `dev_security` reads `module.security.app_port` only. Under `command = plan` the group IDs are unknown, so `alb_sg_id = module.security.app_sg_id` would pass every dev run | `envs/dev/tests/security_wiring.tftest.hcl`, run `root_outputs_follow_security_module` (`command = apply`). Test-side mutation: comparing `output.alb_sg_id` with `module.security.app_sg_id` failed with `output.alb_sg_id is "t979z08v"`, `module.security.app_sg_id is "i1twcvc0"`; written back before the commit |
| Budget amounts at the pattern edges | The dev's runs cover the R2-13 values; none covers two decimal places, one cent, zero written as `00` or `.0`, spaces, a newline, an empty string, a thousands separator or `-0` | 9 runs in `bootstrap/tests/budget_amount_edge_cases.tftest.hcl` (5.2) |

### 5.2 Committed QA runs

`modules/security/tests/security_edge_cases.tftest.hcl` (new):

| Run | Input | Checks |
|---|---|---|
| `accepts_app_port_below_ssh` | `app_port = 21` | Accepted; both rules between the groups use 21 |
| `accepts_app_port_above_ssh` | `app_port = 23` | Accepted; both rules use 23 |
| `rejects_negative_app_port` | `-1` | Rejected by `var.app_port` |
| `accepts_numeric_string_app_port` | `"8080"` | Converted to a number; both rules use 8080 |
| `app_port_equal_to_http_port` | `80` | `alb_http` stays on the load balancer group with `0.0.0.0/0`; `app_from_alb` stays on the app group, from the load balancer group, no CIDR |
| `app_port_equal_to_https_port` | `443` | The rules between the groups still reference the other group with no CIDR; only `app_https` uses `0.0.0.0/0` |

`bootstrap/tests/budget_amount_edge_cases.tftest.hcl` (9 runs added after `accepts_decimal_budget`): accepts `"20.50"` and `"0.01"` unchanged; rejects `"00"`, `".0"`, `" 20"`, `"20\n"`, `""`, `"1,000"` and `"-0"`. `"00"` and `".0"` match the pattern, so only the "greater than zero" part can reject them; `"20\n"` shows that `$` matches only at the end of the text (RE2 without the `m` flag).

`envs/dev/tests/security_wiring.tftest.hcl` (new): run `root_outputs_follow_security_module` (5.1).

### 5.3 Edge cases tried with temporary runs

| Case | Input | Observed | Stopped by | Kept? |
|---|---|---|---|---|
| `app_port = null` | `null` | `Error: Operation failed ... var.app_port is null ... argument must not be null` at `variables.tf:17`, three times, instead of the validation message | Terraform, during the plan | No; R5-03 |
| Name starting with `sg-` | `name_prefix = "sg-test"` | `invalid value for name (cannot begin with sg-)` at `main.tf:12` and `main.tf:23` | AWS provider, during the plan | No; R5-04 |
| Empty `name_prefix` | `""` | Plan passes; names `-alb` and `-app` | Nothing (AWS allows these names) | No; R5-04 |
| `name_prefix` of 260 characters | 260 letters | Plan passes; group names of 264 characters | Nothing during the plan. AWS allows up to 255 characters ([CreateSecurityGroup](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/API_CreateSecurityGroup.html), read 2026-12-22), so only AWS would reject it (not run against AWS) | No; R5-04 |
| Plan on top of the Task 4 state | targeted state, then full plan | `6 to add` (2.2) | | No (needs `-target`) |

The dev's own runs for 0, 65536, 3000.5, 22, 1 and 65535 pass (2.1).

### 5.4 Claims checked in the learning note and README

| Claim | Where | Result | Evidence |
|---|---|---|---|
| `Plan: 26 to add` from an empty state | `task-05.md`, Bước 1 | Confirmed | 2.2 |
| `Plan: 6 to add` on the Task 3 and 4 state ("agent chưa chạy riêng") | `task-05.md`, Bước 1 | Confirmed by QA | 2.2; R5-08 |
| `Destroy complete! Resources: 26 destroyed.` | `task-05.md`, Bước 4 | Consistent with 26 resources in state | 2.2 (not run against AWS) |
| `security.tftest.hcl` has 12 runs: 8 accept, 4 reject | `task-05.md`, file table | Confirmed | 2.1 |
| Checkov on the module before the skips: 25 passed, 3 failed | `task-05.md`, Checkov section | Consistent: 25 passed, 3 skipped now | 2.3 |
| Terraform removes the allow-all egress rule that AWS adds | `main.tf:4-5`; README; note | Matches the provider documentation for `aws_security_group`, "NOTE on Egress rules" (v6.75.0) | Not observable under the mock; PO checks it (section 8) |
| A rule added in the console gives `No changes` | Note, Bước 3; README "Limits" | Not run (needs AWS). By the provider documentation, the group does not manage `ingress` when the configuration sets no inline rule | PO checks it (section 8, optional) |
| The dev's four code mutations each fail a test | Note, "Thử phá" | Not re-run (section 7). By reading: `cidr_ipv4` on `app_from_alb` breaks `security.tftest.hcl:75-84`; `ip_protocol = "-1"` breaks 158-167 and 190-200; an inline `ingress` block breaks 46-54; removing `app_port = var.app_port` breaks `dev.tftest.hcl:114-125` | |

## 6. Findings

No blocker or major finding.

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R5-01 | minor | `docs/evidence/task-02.md:35`, `:51` | The Task 2 evidence template still names the old budget (`devop2-monthly-cost`) and shows the state migration command without `-backend-config=backend.hcl`. The runbook and the learning note were updated, the evidence was not, although plan row R2-02 asks for it. The PO would look for a budget name that the code no longer creates. The tester and the dev cannot write to `docs/evidence/`. | BA or TL: change line 51 to `devop2-bootstrap-monthly-budget`, and line 35 to the command from `docs/runbook.md` step 5. |
| R5-02 | minor | `envs/dev/main.tf:24`; `modules/security/outputs.tf:1-14` | No test shows that the dev root passes the dev VPC ID to the security module. The module outputs no VPC ID, and a root test cannot read resources inside a module (R4-01). If the line passed another VPC ID, every test would pass; AWS would create the groups in that VPC, and the load balancer in Task 6 would fail to use them. The verbose plan in 2.2 shows `vpc_id = "4kzken5t"` on both groups, equal to the mock ID of `aws_vpc.this`, so the wiring is right today. | Cheap, same pattern as R4-01: add an output `vpc_id` (from `aws_security_group.alb.vpc_id`) to the module and assert `module.security.vpc_id == module.network.vpc_id` in a dev run with `command = apply`. Or accept and keep the console check in section 8. |
| R5-03 | info | `modules/security/variables.tf:16-19` | `app_port = null` stops the plan with three `argument must not be null` errors at line 17 instead of the validation message. Nothing is created. The same behavior was accepted for `single_nat_gateway` in the Task 4 review (5.3). | No change. `nullable = false` would turn `null` into 3000 without a warning, which hides a mistake in tfvars. |
| R5-04 | info | `modules/security/variables.tf:1-4`; `main.tf:12`, `:23` | `name_prefix` has no validation. The provider rejects a prefix starting with `sg-` during the plan, but a name longer than 255 characters passes the plan and would fail only in AWS. The roots pass `devop2-<env>`, so no current input is affected. | Optional: a length rule, or a shared rule for `name_prefix` in every module. |
| R5-05 | info | `modules/security/main.tf:11`, `:22`; `docs/adr/0007-checkov-exceptions.md:28` | The `CKV2_AWS_5` reason is the same text on both groups ("attached by the load balancer (Task 6) and the launch template (Task 9)"), but each group is attached by one of them. Also to verify at Task 6: the root scan also reads `modules/security` on its own, where no resource attaches the groups. If Checkov reports `CKV2_AWS_5` there after Task 6 and 9, the skip cannot be removed and its reason becomes decision 16 (c), "Checkov reports wrongly because it evaluates a module on its own". | At Task 6 and Task 9, remove one skip at a time and run Checkov at the repository root and in the module folder. If the module scan still fails, keep the skip, change its reason and the ADR row. Optionally make the two inline reasons name their own task. |
| R5-06 | info | `docs/plan.md` (untracked): section 4, Task 2 and Task 3 bullets "Bạn làm"; section 5.5 item 4; section 5.6 row 3; section 5.7, Task 2 | The plan still says to fill the bucket name into `envs/dev/terraform.tf:14` or let the agent do it, and lists the migration command without `-backend-config`. D-01 in the same file replaced this, and the plan says the D table wins. | TL: align those lines with D-01, or point them to `docs/runbook.md`, "Backend configuration file". |
| R5-07 | info | `docs/backlog/task-02.md:42` | The Task 2 backlog Scope says "add `backend "s3"` with the real bucket name". This is the issue text for Task 2. | TL or BA: one sentence pointing to D-01, before the issues are created from the backlog. |
| R5-08 | info | `docs/learning/task-05.md`, Bước 1; `modules/security/tests/security.tftest.hcl:5-6` | (a) The note says the `6 to add` number was not run; QA ran it (2.2), so the sentence can say it was checked. (b) The "only rule" asserts filter a fixed list of 4 rule resources; a fifth rule resource is not seen until it is added to the lists. The file comment says so. | (a) Optional wording change. (b) No change; keep the comment and review new rule resources in the diff. |
| R5-09 | info | `envs/dev/tests/qa_tmp_plan.tftest.hcl` (untracked) | QA created this file for the plan-size runs in 2.2. The tester has no command that deletes files, so it now holds only a comment and no runs; `terraform test` reports it as passing with no runs. It is not committed. | TL: delete the file. |

## 7. Not checked, and why

- Anything that needs AWS: no credentials, and the tester may not call AWS. The real groups and rules, the removal of the default egress rule, the `No changes` plan after a console rule, `init -backend-config=backend.hcl` against the state bucket, and AWS rejecting a 264-character group name (R5-04) are in the PO checklist or marked as not verified.
- The dev's four code mutations in the learning note: repeating them needs edits to `modules/security/main.tf` and `envs/dev/main.tf`, which the tester may not edit. Checked by reading (5.4). The new QA asserts were checked with a test-side mutation (5.1).
- `default_tags`: the mock provider does not merge them (`tags_all` is unknown in the plan). The PO checks the tags in the console.
- A text search of every tracked file for the old migration command: the shell guard blocks a command that contains that command's wording. The pickaxe searches in 2.4 and reading the runbook, the learning notes, the evidence templates for Tasks 2, 3 and 5, and the README cover it.
- The CI `checks` job: the branch is not pushed yet.
- Line endings and ASCII by bytes: no allowed command reads bytes. `.gitattributes` normalizes text files to LF.
- The cause of `File association not found for extension .py` before the Checkov results (seen in Task 4 too); the Checkov step passes.

## 8. Manual checks for the PO after the dev deployment

These follow `docs/evidence/task-05.md` and `docs/learning/task-05.md`, steps 1 to 4. Every `aws` command here only reads. Do not paste the account ID: `aws sts get-caller-identity` prints it, and the console shows it in the top bar and in the **Owner** field of each security group.

Before the deployment, in `envs/dev`:

- [ ] `envs/dev/backend.hcl` exists and has one line, `bucket = "<state bucket name>"` (`docs/runbook.md`, "Backend configuration file"). `git status` does not list it.
- [ ] `aws sts get-caller-identity`: `Arn` ends with `user/devop2-admin`.
- [ ] `terraform init -backend-config=backend.hcl` prints `Terraform has been successfully initialized!`.
- [ ] `terraform plan -out=tfplan` prints `Plan: 26 to add, 0 to change, 0 to destroy.` (empty state) or `Plan: 6 to add, 0 to change, 0 to destroy.` (the 20 resources of Tasks 3 and 4 still exist). Any change or destroy: stop and send the plan to the team.
- [ ] In the plan: `module.security.aws_security_group.alb` with `name = "devop2-dev-alb"` and `module.security.aws_security_group.app` with `name = "devop2-dev-app"`; no `from_port = 22`, no `ip_protocol = "-1"`.

After the deployment from `tfplan`:

- [ ] `terraform output`: `alb_sg_id` and `app_sg_id` are two different `sg-...` IDs.

Console checks (the same list as "Console checks" in the evidence file), VPC console, **Security groups**, filtered by the VPC `devop2-dev-vpc`:

- [ ] Both groups are in `devop2-dev-vpc`, not in the default VPC (R5-02).
- [ ] `devop2-dev-alb`, **Inbound rules**: exactly one rule, TCP 80 from `0.0.0.0/0`, description "HTTP from the internet".
- [ ] `devop2-dev-alb`, **Outbound rules**: exactly one rule, TCP 3000 to the `sg-...` of `devop2-dev-app`, description "App port to the app instances".
- [ ] `devop2-dev-app`, **Inbound rules**: exactly one rule, TCP 3000 from the `sg-...` of `devop2-dev-alb`, description "App port from the load balancer".
- [ ] `devop2-dev-app`, **Outbound rules**: exactly one rule, TCP 443 to `0.0.0.0/0`, description "HTTPS out for SSM, S3 and dnf". No "All traffic" rule remains (Terraform removed the one that AWS adds).
- [ ] No rule in either group uses port 22, and no rule allows all ports or all protocols.
- [ ] The default security group of the VPC (`devop2-dev-default-do-not-use`) still has no inbound and no outbound rules.
- [ ] Tags on both groups include `Project = devop2`, `Environment = dev` and `ManagedBy = terraform`.

The same rules with the CLI. Expected: 4 rows that match the list above, and nothing else:

```powershell
aws ec2 describe-security-group-rules --region ap-southeast-1 --filters "Name=group-id,Values=<alb_sg_id>,<app_sg_id>" --query "SecurityGroupRules[].[GroupId,IsEgress,IpProtocol,FromPort,ToPort,CidrIpv4,ReferencedGroupInfo.GroupId,Description]" --output table
aws ec2 describe-security-groups --region ap-southeast-1 --group-ids <alb_sg_id> <app_sg_id> --query "SecurityGroups[].[GroupName,VpcId]" --output table
```

The second command must show the same `vpc-...` as `terraform output vpc_id`.

Optional drift test (learning note, Bước 3), before the teardown:

- [ ] Add an inbound rule TCP 22 from your own IP to `devop2-dev-app` in the console; `terraform plan` prints `No changes.`; delete the rule in the console right away and check that the inbound list is back to one rule.

Teardown at the end of the session (the same list as "Destroy at the end of the session" in the evidence file):

- [ ] The teardown command in `envs/dev` (`docs/runbook.md`, "End-of-session checklist") prints `Destroy complete! Resources: 26 destroyed.`
- [ ] VPC console, **NAT gateways**: no NAT gateway in the Available state.
- [ ] VPC console, **Elastic IPs**: no address with the tag `Project = devop2`.
- [ ] VPC console, **Security groups**: no group named `devop2-dev-alb` or `devop2-dev-app`.

Also for Task 2 (R5-01): the Budgets console shows `devop2-bootstrap-monthly-budget`, not `devop2-monthly-cost`, after the bootstrap deployment.
