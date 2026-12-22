# QA review: Task 6 (Application Load Balancer) and the R5-02 fix

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Date | 2026-12-22 |
| Branch | `task-06-load-balancer`, compared with `bda3b00` |
| Commits reviewed | `git diff bda3b00..HEAD`: `57ecd02`, `51001a6`, `5608ce3`, `1f52db3`, `6ebedf8` (section 1). HEAD was `6ebedf8` and `git status --short` printed nothing when the review started. |
| Reviewed against | `docs/backlog/task-06.md` (Scope, Acceptance criteria); issue "Task 06" in `scripts/create-task-issues.ps1:84-95` (criteria at lines 89-93); `docs/evidence/task-06.md`; `docs/conventions.md`; `docs/qa/review-task-05.md` (R5-02, R5-05); `docs/adr/0007-checkov-exceptions.md`; PO decisions 6, 7 and 16 and D-15 |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked); TFLint 0.66.0 with ruleset AWS 0.50.0; Checkov 3.4.15 |

Line numbers refer to the files at `6ebedf8`, and to the QA test file at the QA commit.

Severity scale, as in `docs/qa/review-task-02.md`:

- **blocker**: wrong or insecure behavior, or a broken quality gate. Fix before the pull request merges or before anything is deployed.
- **major**: a requirement from the backlog, the plan or the conventions is missing or unproven. Fix before Task 6 is marked done.
- **minor**: a gap in tests, validation or documentation with low risk. Under D-13, fix at the start of the next task.
- **info**: an observation or a question. No change required.

## Summary

- No blocker and no major finding. Each of the 5 Task 06 criteria in the issue script and the 7 test criteria in the backlog has a passing run. The manual criteria (curl 503, console, teardown) are in the PO checklist (section 8). Checkov reports 0 failed.
- `scripts/check.ps1` exits 0 before and after the QA tests: 22 PASS and 1 SKIP (no app yet). Checkov at the repository root: 63 passed, 0 failed, 14 skipped (7 before this task, plus 7 new on `modules/alb`).
- The 7 new skips match their ADR 0007 rows and each falls in an allowed group (2.3). The dev's claim about `CKV2_AWS_5` holds: QA reproduced the false positive in a scratch configuration (2.4). The wording "Checkov does not follow the group ID through module inputs" is too broad (R6-03).
- The plan sizes in the learning note are right: `29 to add` from an empty state and `3 to add` on top of the 26 Task 3 to 5 resources (2.2).
- R5-02 is fixed (`security_groups_use_the_dev_vpc`) and R5-05 is fixed (two inline reasons, ADR row rewritten). The dev's change to the QA file `envs/dev/tests/security_wiring.tftest.hcl` adds only two `mock_resource` blocks; the run and its assert are unchanged (1.2).
- QA added 15 runs in `modules/alb/tests/alb_edge_cases.tftest.hcl` (5.2).
- Open items: 2 minor and 6 info findings (section 6). R6-01: `deletion_protection = null` is accepted and gives a load balancer without deletion protection. R6-02: no test shows that the dev root passes the dev VPC ID to the alb module.

## 1. Commits and files

### 1.1 Commits

From `git log --oneline -8` and `git show --stat`:

| Commit | Message | Files |
|---|---|---|
| `57ecd02` | test(security): prove the security groups land in the dev VPC (task 05) | `modules/security/outputs.tf`, `README.md`, `tests/security.tftest.hcl`; `envs/dev/tests/dev.tftest.hcl` |
| `51001a6` | feat(alb): add the public load balancer, target group and HTTP listener (task 06) | `modules/alb/*` (7 files); `docs/adr/0007-checkov-exceptions.md` |
| `5608ce3` | feat(dev): wire the load balancer into the dev root (task 06) | `envs/dev/main.tf`, `variables.tf`, `outputs.tf`, `terraform.tfvars`, `tests/dev.tftest.hcl`, `tests/security_wiring.tftest.hcl` |
| `1f52db3` | fix(checkov): record the deletion protection skip and correct the security group reasons (task 06) | `modules/alb/main.tf`, `README.md`; `modules/security/main.tf`, `README.md`; ADR 0007 |
| `6ebedf8` | docs(learning): explain the load balancer, the 503 check and the dev plan size (task 06) | `docs/learning/task-06.md`, `docs/runbook.md` |

`git diff --stat bda3b00..HEAD`: 19 files, 1009 insertions, 4 deletions. No lock file changed, which fits a task without a new provider.

### 1.2 Files

| File | How reviewed |
|---|---|
| `modules/alb/main.tf` (76 lines), `variables.tf` (77), `outputs.tf` (53), `versions.tf` (10) | Line by line |
| `modules/alb/README.md` | Against the code |
| `modules/alb/tests/alb.tftest.hcl` (317 lines) | Line by line, run |
| `envs/dev/main.tf`, `variables.tf`, `outputs.tf`, `terraform.tfvars`, `tests/dev.tftest.hcl` | Diff line by line, run |
| `envs/dev/tests/security_wiring.tftest.hcl` (QA file from Task 5) | Diff: lines 12-25 added (two `mock_resource` blocks with ARNs); the run `root_outputs_follow_security_module` and its assert (lines 31-43) are byte for byte the Task 5 text |
| `modules/security/main.tf`, `outputs.tf`, `README.md`, `tests/security.tftest.hcl` | Diff, run |
| `docs/adr/0007-checkov-exceptions.md` | Against the inline skips (2.3) |
| `docs/learning/task-06.md`, `docs/runbook.md` | Technical claims (5.4) |
| `docs/evidence/task-06.md` | Against the backlog and this checklist (section 8) |

## 2. Commands and main output

### 2.1 Quality gate

From the repository root at `6ebedf8`, before any QA change (Summary complete, test lines shortened to counts):

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
==> terraform test (bootstrap)              Success! 20 passed, 0 failed.
==> terraform test (modules/alb)            Success! 18 passed, 0 failed.
==> terraform test (modules/network)        Success! 44 passed, 0 failed.
==> terraform test (modules/secure-bucket)  Success! 23 passed, 0 failed.
==> terraform test (modules/security)       Success! 18 passed, 0 failed.
==> terraform test (envs/dev)               Success! 9 passed, 0 failed.
==> checkov
File association not found for extension .py
Passed checks: 63, Failed checks: 0, Skipped checks: 14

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

With the QA tests in place, the same command printed the same Summary with exit code 0: `modules/alb` `33 passed` (18 + 15 QA runs); every other count and Checkov unchanged.

### 2.2 Plan size in envs/dev

A scratch test file in a Git-ignored folder, `envs/dev/tests/build/qa_tmp_task06_plan.tftest.hcl`, with the same `mock_provider` as `dev.tftest.hcl`. `terraform test -test-directory=tests/build -verbose -no-color`:

```text
# run 1: command = plan, empty state
  # module.alb.aws_lb.this will be created
      + drop_invalid_header_fields = true
      + enable_deletion_protection = false
      + internal                   = false
      + load_balancer_type         = "application"
      + name                       = "devop2-dev-alb"
  # module.alb.aws_lb_listener.http will be created
      + port = 80
      + protocol = "HTTP"
      + default_action { + type = "forward" }
  # module.alb.aws_lb_target_group.app will be created
      + deregistration_delay = "30"
      + name                 = "devop2-dev-app"
      + port                 = 3000
      + protocol             = "HTTP"
      + target_type          = "instance"
      + health_check { enabled = true, matcher = "200", path = "/health", port = "traffic-port", protocol = "HTTP", timeout = (known after apply) }
  (plus the 20 module.network and 6 module.security addresses of Tasks 3 to 5)
Plan: 29 to add, 0 to change, 0 to destroy.

# run 2: command = apply with plan_options { target = [module.network, module.security] }
# run 3: command = plan on that state
  (only the 3 module.alb addresses)
Plan: 3 to add, 0 to change, 0 to destroy.
Changes to Outputs:
  + alb_dns_name            = (known after apply)
```

Both numbers in `docs/learning/task-06.md`, Bước 1, are confirmed. The Task 6 code changes and replaces none of the 26 earlier resources; the comment edits in `modules/security/main.tf` and the new `vpc_id` output do not reach the plan.

### 2.3 Checkov, check by check

Inside the module folder Checkov does not read `.checkov.yaml` and lists every check:

```text
PS modules\alb> checkov -d . --framework terraform --compact
Passed checks: 5, Failed checks: 0, Skipped checks: 7
CKV_AWS_328, CKV_AWS_131 (aws_lb.this), CKV_AWS_261 (aws_lb_target_group.app), CKV2_AWS_76 (aws_lb.this), CKV2_AWS_74 (aws_lb_listener.http) ... PASSED
CKV_AWS_91  SKIPPED aws_lb.this                 main.tf:8-34
CKV_AWS_150 SKIPPED aws_lb.this                 main.tf:8-34
CKV_AWS_2   SKIPPED aws_lb_listener.http        main.tf:61-76
CKV2_AWS_20 SKIPPED aws_lb.this                 main.tf:8-34
CKV2_AWS_28 SKIPPED aws_lb.this                 main.tf:8-34
CKV_AWS_103 SKIPPED aws_lb_listener.http        main.tf:61-76
CKV_AWS_378 SKIPPED aws_lb_target_group.app     main.tf:36-59
```

| Skip | Inline comment | ADR 0007 row | Match | Allowed by |
|---|---|---|---|---|
| `CKV_AWS_2` | `modules/alb/main.tf:62` | line 29, `aws_lb_listener.http`, remove when Task 17 | Yes: same resource, plain HTTP until HTTPS with ACM | Decision 7; 16 (a), feature in a later task |
| `CKV_AWS_103` | `main.tf:63` | line 30, remove when Task 17 | Yes: TLS policy needs an HTTPS listener | Decision 7; 16 (a) |
| `CKV2_AWS_20` | `main.tf:11` | line 31, `aws_lb.this`, remove when Task 17 | Yes: the redirect needs a certificate and a domain | Decision 7; 16 (a) |
| `CKV_AWS_91` | `main.tf:10` | line 32 | Yes: second bucket, grows with every request; CloudWatch metrics and Task 12 alarms | Decision 7 (access logs); 16 (b), cost |
| `CKV2_AWS_28` | `main.tf:12` | line 33 | Yes: monthly charge of a web ACL. The ADR price matches the AWS WAF pricing page read on 2026-12-22 (5 USD per web ACL and 1 USD per rule per month through 2027-01-31; from 2027-02-01, 0.01 USD per hour per protected resource, about 7.30 USD per month, plus 0.60 USD per million requests) | 16 (b), cost |
| `CKV_AWS_150` | `main.tf:9` | line 34 | Yes: dev off on purpose, prod on (Task 11) | 16 (d), dev and prod differ on purpose |
| `CKV_AWS_378` | `main.tf:37` | line 35, "Not planned, even after Task 17" | Yes: TLS ends at the load balancer; the hop stays in the VPC | D-15, target group with HTTP |

The three plain HTTP rows say "Task 17" in "Remove when", as the backlog acceptance criterion asks. The root scan went from 7 to 14 skipped; no other skip was added. The learning note's figure before the skips (5 passed, 6 failed in the module, plus `CKV_AWS_150` at the root) is consistent with 5 passed and 7 skipped now; QA cannot repeat it without removing inline skips (section 7).

### 2.4 CKV2_AWS_5: does the false positive hold?

The tester may not edit `modules/security/main.tf`, so QA rebuilt the two paths in a Git-ignored scratch folder, `modules/alb/tests/build/qa_ckv2_aws_5/`, with groups that have no skip comment, and ran `checkov -d . --framework terraform --compact --check CKV2_AWS_5`:

| Case | Path of the group ID | Result |
|---|---|---|
| 1 | `aws_security_group` in the root, passed to `module "alb"` (`source = modules/alb`) as `security_group_id` | `PASSED for resource: aws_security_group.via_module` |
| 2 | `aws_security_group` in a child module `./sg`, its output `id` passed to `module "alb"` as `security_group_id` (the `envs/dev` pattern) | `FAILED for resource: module.sg.aws_security_group.in_module` |
| 3 (control) | `aws_security_group` and `aws_lb` in the same module | `PASSED for resource: aws_security_group.direct` |

So Checkov 3.4.15 follows a group ID from a resource into a module input, but not from one module's output into another module's input. `envs/dev` uses the second path, so `CKV2_AWS_5` on `module.security.aws_security_group.alb` is a false positive under decision 16 (c), and the skip must stay. The dev's conclusion is right; the stated reason is broader than the observed behavior (R6-03). The app group will use the same path at Task 9 (`module.security` output into the launch template module), so its skip will most likely stay too.

### 2.5 Other read-only checks

- `envs/dev/tests/security_wiring.tftest.hcl`: `git diff bda3b00..HEAD` shows 15 added lines (12-25 and one blank) and no removed line.
- `docs/evidence/task-02.md:35` and `:51` now show `-backend-config=backend.hcl` and `devop2-bootstrap-monthly-budget`, so R5-01 is closed (fixed before `bda3b00`). The scratch file of R5-09 is gone (`git status --short` clean).
- TFLint `terraform_documented_variables` and `terraform_documented_outputs` pass for `modules/alb` (2.1).

## 3. Acceptance criteria

| AC | Source | Criterion | Result | Evidence |
|---|---|---|---|---|
| AC-1 | Backlog AC 1; issue criterion 1 | Type `application`, internet-facing, exactly the subnets passed in, only the load balancer group | Pass | `modules/alb/tests/alb.tftest.hcl`, run `load_balancer` (lines 33-65): asserts at 36-39, 41-44, 46-49 (`toset` of both IDs), 51-54. Root: `envs/dev/tests/dev.tftest.hcl`, run `alb_uses_public_subnets_and_alb_security_group` (lines 200-217, `command = apply`): the subnets are the public subnets of `module.network`, the only group is `module.security.alb_sg_id`. QA: `accepts_three_subnets`, `accepts_two_different_subnets_with_a_repeat` (5.2) |
| AC-2 | Backlog AC 2; issue criterion 1 | `drop_invalid_header_fields` is true | Pass | Run `load_balancer`, assert at lines 56-59; Checkov `CKV_AWS_131` passes (2.3) |
| AC-3 | Backlog AC 3; issue criterion 2 | Listener on port 80 and HTTP; its only default action forwards to the module's target group | Pass | Run `listener_forwards_to_the_target_group` (lines 106-126, `command = apply`, so ARNs are known): listener belongs to the load balancer, port 80, HTTP (109-116); exactly one default action, type `forward`, `target_group_arn` equal to the target group ARN (118-125). QA run `app_port_equal_to_listener_port` keeps the listener on 80 |
| AC-4 | Backlog AC 4; issue criterion 3 | Target group HTTP, `app_port` (3000 default), type `instance`; health check `/health`, matcher `200` | Pass | Run `target_group` (lines 67-104): 70-77 (HTTP, 3000, instance), 89-98 (one health check block, HTTP, `/health`, `traffic-port`, `200`). Run `custom_port_and_delay` (185-202): 8080 reaches the target group. QA runs for ports 1, 65535, 65536 and 80 (5.2). Root: `dev_alb` (lines 144-163) and `root_passes_inputs_to_alb_module` (167-184): the target group port equals the security group port |
| AC-5 | Backlog AC 5; issue criterion 4 | `enable_deletion_protection` follows `deletion_protection`, one run `true`, one `false` | Pass, see R6-01 | Runs `deletion_protection_on` (159-170) and `deletion_protection_off` (172-183), each checking the resource and the output |
| AC-6 | Backlog AC 6 | A single subnet fails validation | Pass | Run `rejects_single_subnet` (219-227), `expect_failures = [var.subnet_ids]`; also `rejects_duplicate_subnets`; QA `rejects_empty_subnet_list` |
| AC-7 | Backlog AC 7 | In `envs/dev`, the `deletion_protection` output of `module.alb` is `false` | Pass | `dev.tftest.hcl`, run `dev_alb`, asserts at 147-150 (tfvars) and 154-157 (read from the load balancer); `root_passes_inputs_to_alb_module` (175-178) proves the value is passed, not hard-coded |
| AC-8 | Backlog AC 8; issue criterion 5 | `curl.exe -i http://<alb_dns_name>/` returns 503 while no target is registered | Manual, for the PO | `docs/evidence/task-06.md`, "HTTP check"; section 8 |
| AC-9 | Backlog AC 9 | Console: active, internet-facing in both AZs, load balancer group, deletion protection off, drop invalid header fields on | Manual, for the PO | Evidence "Console checks"; section 8 |
| AC-10 | Backlog AC 10 | Checkov 0 failed; every new skip inline and in ADR 0007; plain HTTP rows say Task 17 | Pass | 2.1 and 2.3 |
| AC-11 | Backlog AC 11 | Teardown leaves no load balancer and no available NAT gateway | Manual, for the PO | Evidence "Destroy at the end of the session"; runbook, end-of-session checklist (new paragraph); section 8 |

## 4. Scope, decisions and conventions

### 4.1 Task 6 scope

| # | Requirement | Source | Result | Evidence |
|---|---|---|---|---|
| S-01 | Inputs `name_prefix`, `vpc_id`, `subnet_ids` (at least 2), `security_group_id`, `app_port` (default 3000), `deletion_protection` (no default), `deregistration_delay_seconds` (default 30) | Backlog Scope | Pass, see R6-01 | `modules/alb/variables.tf:1-77`. Extra validation beyond the backlog: prefix length 28, characters, no `internal-` (9-23); 2 different subnets (37-40); whole port 1-65535 (53-56); whole delay 0-3600 (69-76) |
| S-02 | `aws_lb.this` settings and name `<name_prefix>-alb` | Backlog Scope | Pass | `main.tf:8-34`; `idle_timeout` not set (comment 26-29), as the backlog asks |
| S-03 | `aws_lb_target_group.app`: HTTP, `app_port`, instance, `vpc_id`, delay, health check, name `<name_prefix>-app` | Backlog Scope | Pass, see R6-04 | `main.tf:36-59`; plan in 2.2 |
| S-04 | `aws_lb_listener.http`: port 80, HTTP, one `forward` action | Backlog Scope | Pass | `main.tf:61-76` |
| S-05 | Outputs `alb_dns_name`, `alb_arn_suffix`, `target_group_arn`, `target_group_arn_suffix`, `deletion_protection` (from the resource) | Backlog Scope | Pass | `outputs.tf`; run `outputs` (128-157). Extra outputs `alb_arn`, `alb_zone_id`, `subnet_ids`, `security_group_ids`, `app_port`; the `alb_arn` description warns about the account ID |
| S-06 | Module README: purpose, inputs, outputs, example | Backlog; conventions | Pass, see R6-05 | `modules/alb/README.md`; inputs, outputs and limits match the code; the section "Changes that replace the target group" covers the fixed-name replacement the backlog mentions |
| S-07 | Root `module "alb"` with network, security, `app_port` and `deletion_protection` | Backlog Scope | Pass, see R6-02 | `envs/dev/main.tf:28-37` |
| S-08 | One root `app_port` for both modules | Backlog Scope | Pass | `envs/dev/main.tf:25`, `:35`; run `root_passes_inputs_to_alb_module` sets 8080 and checks both modules |
| S-09 | `alb_deletion_protection` without default; tfvars `false`; output `alb_dns_name` | Backlog Scope | Pass | `envs/dev/variables.tf:56-59`; `terraform.tfvars:21-23`; `outputs.tf:46-49`; `dev_alb`, `alb_uses_public_subnets_and_alb_security_group` |
| S-10 | Checkov findings handled; any other skip approved | Backlog Scope | Pass | 2.3. `CKV_AWS_378` is the "HTTP protocol of the target group" example in the backlog and is approved by D-15 |
| S-11 | Learning note: request flow, 503 on an empty target group, deregistration delay and idle timeout | Backlog Scope | Pass | `docs/learning/task-06.md`, "Khái niệm chính" |
| S-12 | Module files, version constraints, documented variables and outputs | Conventions | Pass | `versions.tf:2` (`>= 1.11`), `:7` (`>= 6.0, < 7.0`); TFLint passes |
| S-13 | Names `devop2-<env>-<component>`; labels `this`, `app`, `http` | Conventions | Pass | Plan in 2.2: `devop2-dev-alb`, `devop2-dev-app`; listener tag `devop2-dev-http` |

### 4.2 R5-02 and R5-05 from the Task 5 review

| ID | Status | Evidence |
|---|---|---|
| R5-02 | Fixed | `modules/security/outputs.tf:16-19` outputs `aws_security_group.alb.vpc_id`; `security.tftest.hcl`, run `security_groups`, asserts both groups use the input VPC (lines 28-31) and the output (63-66); `dev.tftest.hcl`, run `security_groups_use_the_dev_vpc` (189-196, `command = apply`) compares it with `module.network.vpc_id`. The learning note's mutation (`vpc_id = "vpc-0wrong000"`) would break this assert, by reading. |
| R5-05 | Fixed | `modules/security/main.tf:11` (alb: used by `modules/alb`, Checkov does not see it) and `:22` (app: used by the Task 9 launch template). ADR 0007 line 28 now names decision 16 (c). Wording: R6-03 |

## 5. Test design and edge cases

### 5.1 Gaps in the dev's tests, closed by QA runs

| Gap | Why the dev's runs miss it | QA run |
|---|---|---|
| Upper end of the delay range | The dev's runs test 0 (accepted), -1 and 3601 (rejected), not 3600 | `accepts_deregistration_delay_of_3600` |
| Fractional delay | Only `app_port` has a fractional run | `rejects_fractional_deregistration_delay` |
| Port range ends | The dev's runs test 0 and 3000.5 (rejected), 3000 and 8080 (accepted) | `accepts_lowest_app_port` (1), `accepts_highest_app_port` (65535), `rejects_app_port_above_65535` |
| `app_port` equal to the listener port | A mix-up between `var.app_port` and the listener port would pass with 3000 and 8080 | `app_port_equal_to_listener_port` |
| Short and malformed prefixes | The dev's runs test 28 and 29 characters, `_`, a leading hyphen and `internal-` | `accepts_single_character_name_prefix`, `rejects_empty_name_prefix`, `rejects_name_prefix_ending_with_hyphen` (the learning note's exercise 2), `rejects_name_prefix_with_period`, `rejects_name_prefix_internal`, `accepts_name_prefix_starting_with_internal_word` |
| Subnet lists other than 1 or 2 equal | The rule is `length(distinct(...)) >= 2` | `accepts_three_subnets`, `accepts_two_different_subnets_with_a_repeat`, `rejects_empty_subnet_list` |

### 5.2 Committed QA runs

`modules/alb/tests/alb_edge_cases.tftest.hcl` (new, 15 runs, all `command = plan`, `mock_provider "aws" {}`):

| Run | Input | Checks |
|---|---|---|
| `accepts_deregistration_delay_of_3600` | `3600` | Accepted; target group delay 3600 |
| `rejects_fractional_deregistration_delay` | `30.5` | Rejected by `var.deregistration_delay_seconds` |
| `accepts_lowest_app_port` | `1` | Target group and `app_port` output 1 |
| `accepts_highest_app_port` | `65535` | Target group and output 65535 |
| `rejects_app_port_above_65535` | `65536` | Rejected by `var.app_port` |
| `app_port_equal_to_listener_port` | `80` | Target group 80, listener still 80 |
| `accepts_single_character_name_prefix` | `"a"` | Names `a-alb`, `a-app` |
| `rejects_empty_name_prefix` | `""` | Rejected by `var.name_prefix` |
| `rejects_name_prefix_ending_with_hyphen` | `"devop2-dev-"` | Rejected |
| `rejects_name_prefix_with_period` | `"devop2.dev"` | Rejected |
| `rejects_name_prefix_internal` | `"internal"` | Rejected (name would be `internal-alb`) |
| `accepts_name_prefix_starting_with_internal_word` | `"internalshop"` | Accepted; name `internalshop-alb` |
| `accepts_three_subnets` | 3 IDs | The load balancer uses all 3 |
| `accepts_two_different_subnets_with_a_repeat` | `[a, b, a]` | Accepted; set of 2 |
| `rejects_empty_subnet_list` | `[]` | Rejected by `var.subnet_ids` |

### 5.3 Edge cases tried with scratch runs

Scratch file `modules/alb/tests/build/qa_tmp_null.tftest.hcl`, run with `terraform test -test-directory=tests/build -no-color`:

| Case | Input | Observed | Stopped by | Kept? |
|---|---|---|---|---|
| Null deletion protection | `deletion_protection = null` | Plan passes; `aws_lb.this.enable_deletion_protection` is `null` (assert diff `- null`, `+ true`). AWS then uses its default, off | Nothing | No; R6-01 |
| Null delay | `deregistration_delay_seconds = null` | Three `argument must not be null` errors at `variables.tf:71-73` instead of the validation message | Terraform, during the plan | No; same behavior as R5-03, accepted |
| Upper-case reserved prefix | `"INTERNAL-dev"` | Rejected with the `internal-` message (`variables.tf:20`), because the rule lowercases the name | Module validation | No; stricter than needed, harmless |
| Name over 32 characters through the root | not possible | `envs/dev/variables.tf:10-13` allows only `dev` and `prod`, so the root prefix is at most `devop2-prod` (11 characters) | Root validation | No |

### 5.4 Claims checked in the learning note and README

| Claim | Where | Result | Evidence |
|---|---|---|---|
| `Plan: 29 to add` from an empty state; `Plan: 3 to add` on the Task 3 to 5 state | `task-06.md`, Bước 1 | Confirmed | 2.2 |
| `Destroy complete! Resources: 29 destroyed.` | `task-06.md`, Bước 4 | Consistent with 29 resources | 2.2 (not run against AWS) |
| `alb.tftest.hcl` has 18 runs: 8 accept, 10 reject | `task-06.md`, file table | Confirmed | 2.1 |
| Module scan before the skips: 5 passed, 6 failed; `CKV_AWS_150` also at the root | `task-06.md`, Checkov | Consistent, not repeated | 2.3 |
| Removing the `CKV2_AWS_5` skip on the alb group still fails at the root | `task-06.md`; ADR line 28 | Confirmed by an equivalent configuration | 2.4; R6-03 |
| Health check defaults 30 s interval, 6 s timeout, 3 and 3 checks | `main.tf:46-47`; README; backlog | Partly unverified | R6-04 |
| All targets unhealthy: the load balancer fails open | `task-06.md`, Khái niệm chính | Matches AWS, [Health checks for ALB target groups](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html), read 2026-12-22 | |
| A port, protocol or VPC change replaces the target group, and the old one cannot go while the listener uses it | README, "Changes that replace the target group" | Matches the provider documentation of v6.75.0 (`port`, `protocol`, `vpc_id` "Forces new resource"); the AWS side not run | R6-06 |
| The dev's four code mutations each fail a test | `task-06.md`, "Thử phá" | Not re-run (section 7). By reading: `drop_invalid_header_fields = false` breaks `alb.tftest.hcl:56-59`; a hard-coded `false` breaks `deletion_protection_on`; `path = "/"` breaks 89-98; `fixed-response` breaks 118-125; private subnets break `dev.tftest.hcl:203-206`; a wrong VPC breaks 192-195 | |

## 6. Findings

No blocker or major finding.

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R6-01 | minor | `modules/alb/variables.tf:59-62`; `envs/dev/variables.tf:56-59` | `deletion_protection` has no default so that every environment must choose, but an explicit `null` is accepted: the plan shows `enable_deletion_protection = null` and AWS then leaves protection off (5.3). The root variable passes `null` through. The prod root test of Task 11 would catch `null` in prod tfvars, so the risk today is low. | Add `nullable = false` to both variables (with no default, `null` then fails as a missing value), and a run with `expect_failures = [var.deletion_protection]` in `modules/alb/tests/`. |
| R6-02 | minor | `envs/dev/main.tf:32`; `modules/alb/outputs.tf` | No test shows that the dev root passes the dev VPC ID to the alb module, the same gap as R5-02. The module outputs no VPC ID, and a root test cannot read resources inside a module. The verbose plan has `vpc_id = (known after apply)` on the target group, so the wiring cannot be seen under plan. By reading, the line is right today. | Add an output `vpc_id` (from `aws_lb_target_group.app.vpc_id`) and an assert `module.alb.vpc_id == module.network.vpc_id` in a dev run with `command = apply`. |
| R6-03 | info | `modules/security/main.tf:11`, `:22`; `docs/adr/0007-checkov-exceptions.md:28`; `modules/security/README.md` | The `CKV2_AWS_5` reason says Checkov "does not follow the group ID through module inputs", and the ADR "Remove when" says "Checkov follows security group IDs through module inputs". Checkov 3.4.15 does follow an ID into a module input (2.4, case 1). It does not follow an ID from one module's output into another module's input (case 2), which is the `envs/dev` path. The skip and decision 16 (c) are right. | Reword to "through the output of one module into the input of another". The app group will most likely keep its skip after Task 9 for the same reason; the ADR can say so now. |
| R6-04 | info | `modules/alb/main.tf:46-47`; `modules/alb/README.md` (health check row); `docs/backlog/task-06.md` | The code and README say the health check timeout defaults to 6 seconds. The provider documentation of v6.75.0 says 6 for HTTP, but the AWS documentation says 5 for target type `instance` (read 2026-12-22), and the plan shows `timeout = (known after apply)`, so AWS picks it. The 3 and 3 thresholds are provider defaults (AWS API defaults are 5 and 2); the mock does not show provider defaults, so neither value is visible in the test plan. | PO: read the timeout and thresholds on the target group page after the deployment (section 8) and send them to the team; the dev corrects the comment if needed. Or set the values explicitly at Task 10. |
| R6-05 | info | `modules/alb/README.md`, "Tests" | The test list names only `alb.tftest.hcl`. The QA file `alb_edge_cases.tftest.hcl` is not listed (same as R4-09). The tester may not edit the README. | Dev: add one line for the QA file. |
| R6-06 | info | `modules/alb/main.tf:38`; README "Changes that replace the target group" | A change of `app_port` replaces the target group with the same fixed name, and the listener still forwards to the old one, so the change would fail in AWS. The README explains it, and the backlog accepted it. | No change now. If the port must change later, Task 10 or 11 can switch to `name_prefix` with `create_before_destroy`. |
| R6-07 | info | `modules/alb/tests/build/`, `envs/dev/tests/build/` (Git-ignored, untracked) | QA scratch files from 2.2, 2.4 and 5.3: `modules/alb/tests/build/qa_tmp_null.tftest.hcl`, `modules/alb/tests/build/qa_ckv2_aws_5/{main,variables,outputs}.tf`, `modules/alb/tests/build/qa_ckv2_aws_5/sg/{main,variables,outputs}.tf`, `envs/dev/tests/build/qa_tmp_task06_plan.tftest.hcl`. The tester has no delete command. They now hold only comments and an empty `terraform` block, so TFLint, Checkov and `terraform test` pass with them. `build/` is in `.gitignore`, so they are not committed. | TL: delete both `build/` folders. |
| R6-08 | info | `docs/learning/task-06.md`, Bước 2 and Bước 3 | The note says the 503 status line and the `Server: awselb/2.0` header are not verified, and the evidence says the number of public IPv4 addresses must be read in the console. Both are correct statements of what is open. | PO: record both in the evidence (section 8). |

## 7. Not checked, and why

- Anything that needs AWS: no credentials, and the tester may not call AWS. The 503 answer, the load balancer in the console, the number of public addresses, the health check defaults (R6-04), the listener failure on a target group replacement (R6-06) and the teardown are in the PO checklist or marked as not verified.
- The module Checkov run without inline skips (learning note figures): it needs edits to `modules/alb/main.tf`. 2.4 checks the `CKV2_AWS_5` claim with an equivalent configuration instead.
- The dev's code mutations: repeating them needs edits outside `tests/`. Checked by reading (5.4).
- `default_tags` on the load balancer and target group: the mock provider does not merge them. The PO checks the tags in the console.
- The CI `checks` job: the branch is not pushed yet.
- The cause of `File association not found for extension .py` before the Checkov results (seen since Task 4); the Checkov step passes.

## 8. Manual checks for the PO after the dev deployment

These follow `docs/evidence/task-06.md` and `docs/learning/task-06.md`, steps 1 to 4. Every `aws` command here only reads. Do not paste the account ID: `aws sts get-caller-identity` prints it, and the ARNs of the load balancer, the listener and the target group contain it.

Before the deployment, in `envs/dev`:

- [ ] `envs/dev/backend.hcl` exists with one line, `bucket = "<state bucket name>"`; `git status` does not list it.
- [ ] `aws sts get-caller-identity`: `Arn` ends with `user/devop2-admin`.
- [ ] `terraform init -backend-config=backend.hcl` prints `Terraform has been successfully initialized!` (needed again, because the root has a new module).
- [ ] `terraform plan -out=tfplan` prints `Plan: 29 to add, 0 to change, 0 to destroy.` (empty state) or `Plan: 3 to add, 0 to change, 0 to destroy.` (the 26 resources of Tasks 3 to 5 still exist). Any change or destroy: stop and send the plan to the team.
- [ ] In the plan: `module.alb.aws_lb.this` with `name = "devop2-dev-alb"`, `internal = false`, `drop_invalid_header_fields = true`, `enable_deletion_protection = false`; `module.alb.aws_lb_target_group.app` with `name = "devop2-dev-app"`, `port = 3000`, `deregistration_delay = "30"`, health check `path = "/health"`, `matcher = "200"`; `module.alb.aws_lb_listener.http` with `port = 80` and `type = "forward"`.

After the deployment from `tfplan`:

- [ ] `terraform output alb_dns_name` has the form `devop2-dev-alb-<number>.ap-southeast-1.elb.amazonaws.com`.
- [ ] `curl.exe -i "http://<alb_dns_name>/"` returns status `503`. Record the status line and the `Server` header (R6-08). If the host does not resolve, wait a minute and try again.

Console checks (the same list as "Console checks" in the evidence file), EC2 console, **Load balancers**, `devop2-dev-alb`:

- [ ] Type Application, scheme Internet-facing, state Active, IP address type IPv4.
- [ ] **Network mapping**: `ap-southeast-1a` with `devop2-dev-public-ap-southeast-1a`, `ap-southeast-1b` with `devop2-dev-public-ap-southeast-1b`.
- [ ] **Security**: only the group `devop2-dev-alb`.
- [ ] **Attributes**: deletion protection Off, drop invalid header fields On, idle timeout 60 seconds.
- [ ] **Listeners and rules**: one listener HTTP:80, default action Forward to `devop2-dev-app`.

EC2 console, **Target groups**, `devop2-dev-app`:

- [ ] Target type Instance, protocol HTTP, port 3000, VPC `devop2-dev-vpc` (R6-02).
- [ ] **Health checks**: HTTP, path `/health`, port Traffic port, success codes 200. Record interval, timeout, healthy and unhealthy thresholds (R6-04).
- [ ] **Attributes**: deregistration delay 30 seconds.
- [ ] **Targets**: no registered targets.
- [ ] Both resources: tags include `Project = devop2`, `Environment = dev` and `ManagedBy = terraform`.

The same with the CLI. Expected: the values above, and `VpcId` equal to `terraform output vpc_id`:

```powershell
aws elbv2 describe-load-balancers --region ap-southeast-1 --names devop2-dev-alb --query "LoadBalancers[].[Scheme,State.Code,Type,VpcId,AvailabilityZones[].ZoneName,SecurityGroups]" --output json
aws elbv2 describe-target-groups --region ap-southeast-1 --names devop2-dev-app --query "TargetGroups[].[Protocol,Port,TargetType,VpcId,HealthCheckPath,HealthCheckIntervalSeconds,HealthCheckTimeoutSeconds,HealthyThresholdCount,UnhealthyThresholdCount,Matcher.HttpCode]" --output json
```

- [ ] VPC console, **Network interfaces**, Description starting with `ELB app/devop2-dev-alb`: one interface per AZ, each with a public IPv4 address. Record the number (it sets the cost line in the evidence).

Teardown at the end of the session (the same list as "Destroy at the end of the session" in the evidence file):

- [ ] The teardown command in `envs/dev` (`docs/runbook.md`, "End-of-session checklist") prints `Destroy complete! Resources: 29 destroyed.`
- [ ] EC2 console, **Load balancers**: no `devop2-dev-alb`. **Target groups**: no `devop2-dev-app`.
- [ ] VPC console, **NAT gateways**: no NAT gateway in the Available state.
- [ ] VPC console, **Elastic IPs**: no address with the tag `Project = devop2`.
