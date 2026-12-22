# QA review: Task 9 (launch template and Auto Scaling Group) and the part A fixes

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Date | 2026-12-22 |
| Branch | `task-09-compute`, compared with `a13d5c2` |
| Commits reviewed | `git diff a13d5c2..HEAD`: `b3a07e8` (app-iam exclusive lists, R8-06), `d6014ea` (target group health check inputs), `e81b158` (`modules/compute`), `19b03aa` (dev root), `c53cc6c` (`CKV2_AWS_5` reason), `120de1b` (learning note, runbook). HEAD was `120de1b`; `git status --short` was empty before QA started. |
| Reviewed against | `docs/backlog/task-09.md` (Scope, Acceptance criteria); issue "Task 09" in `scripts/create-task-issues.ps1` (4 criteria); `docs/evidence/task-09.md`; `docs/qa/review-task-08.md`, section 6; ADR 0004, ADR 0007; `docs/team.md`, section 5.2; `docs/conventions.md` |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked); archive provider 2.8.1 (real); TFLint 0.66.0 with ruleset AWS 0.50.0; Checkov 3.4.15; Node.js v26.15.1 |

Line numbers refer to the files at `120de1b`, and to the QA test files at the QA commit.

Severity scale, as in `docs/qa/review-task-02.md`:

- **blocker**: wrong or insecure behavior, or a broken quality gate. Fix before the pull request merges or before anything is deployed.
- **major**: a requirement from the backlog, the plan or the conventions is missing or unproven. Fix before Task 9 is marked done.
- **minor**: a gap in code, tests, validation or documentation with low risk. Fix at the start of the next task.
- **info**: an observation or a question. No change required.

## Summary

- No blocker and no major finding. Two minor findings: the Auto Scaling Group does not wait for the private routes, the S3 endpoint, the security group rules or the role policies (R9-01), and the dev root accepts `asg_min_size = 1` although its description says "at least 2" (R9-02). Five info findings.
- Each of the 4 Task 09 criteria in the issue script and each of the 10 test criteria in the backlog has a passing test or a reading check (section 3). The 7 criteria that need AWS are in the PO checklist (section 8).
- `scripts/check.ps1` exits 0 with the QA tests; every Summary line is PASS. Checkov at the repository root: 101 passed, 0 failed, 18 skipped (no new skip).
- The boot script is safe against its inputs: every value that reaches bash or the unit file is validated, and the quoted `'UNIT'` heredoc stops bash from expanding anything in the unit (2.3). The rendered unit file is now compared line by line in a QA test.
- Part A: the exclusive resources use the attribute names of provider 6.75.0 (`role_name`, `policy_arns`, `policy_names`); the health check validation matches the documented ranges; R8-04 and R8-06 are fixed (4.2).
- Plan sizes in the learning note are consistent: 38 from an empty state is 34 (measured in the Task 8 review) plus the 4 new resources; "4 to add, 1 to change" on the Task 8 state is derived, as the note says (2.4).
- No changed file names an internal decision ID or `plan.md` / `handoff.md` (2.5).
- QA added 28 checks: 14 runs in `modules/compute`, 7 in `modules/alb`, 3 in `modules/app-iam`, 4 app tests, all passing on the current code (5.2).

## 1. Commits and files

### 1.1 Commits

From `git log --oneline -10` and `git diff --stat a13d5c2..HEAD` (33 files, 2350 insertions, 32 deletions):

| Commit | Message | Main files |
|---|---|---|
| `b3a07e8` | feat(app-iam): keep only the policies in code on the role and reject wildcard boundary ARNs (task 08) | `modules/app-iam/main.tf`, `variables.tf`, `README.md`, `tests/app_iam.tftest.hcl` |
| `d6014ea` | feat(alb): set the health check interval, timeout and thresholds through validated inputs (task 06) | `modules/alb/main.tf`, `variables.tf`, `README.md`, `tests/alb.tftest.hcl`, `docs/learning/task-06.md` |
| `e81b158` | feat(compute): add the hardened launch template and the Auto Scaling Group behind the load balancer (task 09) | `modules/compute/*` |
| `19b03aa` | feat(dev): launch the app instances from the latest Amazon Linux 2023 AMI behind the load balancer (task 09) | `envs/dev/main.tf`, `providers.tf`, `variables.tf`, `terraform.tfvars`, `outputs.tf`, `tests/*` |
| `c53cc6c` | docs(security): record that the app group stays a false positive after the launch template uses it (task 09) | `modules/security/main.tf`, `README.md`, ADR 0007 |
| `120de1b` | docs: add the learning note for the app tier and the Session Manager runbook section (task 09) | `docs/learning/task-09.md`, `docs/learning/task-08.md`, `docs/runbook.md` |

### 1.2 Files

| File | How reviewed |
|---|---|
| `modules/compute/main.tf`, `variables.tf`, `outputs.tf`, `versions.tf`, `README.md`, `templates/user_data.sh.tftpl`, `tests/compute.tftest.hcl` | Line by line, run |
| `envs/dev/main.tf`, `providers.tf`, `variables.tf`, `terraform.tfvars`, `outputs.tf`, `tests/*` | Diff line by line, run |
| `modules/app-iam/*`, `modules/alb/*` (part A) | Diff line by line, run; provider documentation v6.75.0 |
| `modules/network/outputs.tf`, `modules/security/outputs.tf`, `modules/app-iam/outputs.tf`, `modules/release/outputs.tf` | Read for the dependency order of the group (R9-01) |
| `app/server.js`, `app/src/server.js`, `app/src/stop.js`, `app/src/config.js` | Read for the unit file (shutdown deadline, environment names) |
| ADR 0007, `modules/security/main.tf` | Diff (`CKV2_AWS_5` reason) |
| `docs/learning/task-09.md`, `docs/learning/task-08.md`, `docs/learning/task-06.md`, `docs/runbook.md`, `docs/evidence/task-09.md` | Technical claims (5.3); checklist (section 8) |

## 2. Commands and main output

### 2.1 Quality gate

From the repository root, on the dev's commit and again with the QA tests in place. Both runs exited 0 with `All checks passed.` The per-folder counts below come from `terraform test -no-color` and `node --test` run in each folder with the QA tests in place:

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
...
PASS  terraform init (envs/dev)
PASS  terraform validate (envs/dev)
PASS  terraform test (envs/dev)
PASS  tflint --init
PASS  tflint --recursive
PASS  checkov
PASS  node --test (app)

All checks passed.
(exit code 0)

modules/compute   Success! 45 passed, 0 failed.   (31 dev + 14 QA)
modules/alb       Success! 55 passed, 0 failed.   (33 dev + 15 QA Task 6 + 7 QA Task 9)
modules/app-iam   Success! 38 passed, 0 failed.   (24 dev + 11 QA Task 8 + 3 QA Task 9)
envs/dev          Success! 17 passed, 0 failed.
node --test (app) tests 59, pass 59, fail 0       (55 + 4 QA Task 9)

PS> checkov --config-file .checkov.yaml
Passed checks: 101, Failed checks: 0, Skipped checks: 18
```

The first full run, with the QA files present but not yet formatted, failed at `terraform fmt -check -recursive` on the QA file `modules/compute/tests/compute_edge_cases.tftest.hcl` (an aligned `=` before a multi-line value). QA fixed the alignment; `terraform fmt -check -recursive` then exited 0 and the second full run passed. The transcript of the full script is longer than the tool output limit, so only its head and its Summary tail were captured; the middle lines above are elided.

### 2.2 Provider attributes and ranges (part A)

- `aws_iam_role_policy_attachments_exclusive`: arguments `role_name` and `policy_arns`; `aws_iam_role_policies_exclusive`: `role_name` and `policy_names`. Both documented as "Destruction ... will not detach the configured policies" ([v6.75.0 docs, attachments](https://github.com/hashicorp/terraform-provider-aws/blob/v6.75.0/website/docs/r/iam_role_policy_attachments_exclusive.html.markdown), [inline](https://github.com/hashicorp/terraform-provider-aws/blob/v6.75.0/website/docs/r/iam_role_policies_exclusive.html.markdown), read 2026-12-22). `terraform validate` in `modules/app-iam` passes, so the names exist in the schema of 6.75.0. The README and the comment at `modules/app-iam/main.tf:95-101` match the docs.
- `aws_lb_target_group.health_check` ([v6.75.0 docs](https://github.com/hashicorp/terraform-provider-aws/blob/v6.75.0/website/docs/r/lb_target_group.html.markdown), read 2026-12-22): `interval` 5-300 (default 30), `timeout` 2-120 (HTTP default 6), `healthy_threshold` and `unhealthy_threshold` 2-10 (default 3). The validations at `modules/alb/variables.tf:73-131` use exactly these ranges, whole numbers, and `timeout < interval`. The rule "timeout smaller than interval" is the API's rule for HTTP target groups; the provider page does not state it, the dev cites CreateTargetGroup.
- `aws_autoscaling_group` ([v6.75.0 docs](https://github.com/hashicorp/terraform-provider-aws/blob/v6.75.0/website/docs/r/autoscaling_group.html.markdown), "Waiting for Capacity"): without `min_elb_capacity` or `wait_for_elb_capacity`, Terraform waits up to `wait_for_capacity_timeout` (10 minutes) for `min_size` instances to be healthy in the group, not in the load balancer. See R9-05.

### 2.3 Boot script (`modules/compute/templates/user_data.sh.tftpl`)

| Point | Result | Evidence |
|---|---|---|
| Template variables that could break bash or the unit | None can. `artifacts_bucket_name` (`variables.tf:114-123`, `^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$`), `artifact_key` (`:125-135`, segments of `[A-Za-z0-9._-]`, ends `.zip`), `app_version` (`:137-146`, `[A-Za-z0-9._-]`, no leading `.` or `-`), `app_port` (`:148-159`, whole number 1024-65535). RE2 anchors `^`/`$` match the whole string, so a newline is rejected. `region` comes from `data.aws_region` and is not validated; it is an AWS Region name, not user input (info). | Dev runs `rejects_artifact_key_with_shell_characters`, `rejects_app_version_with_a_space`, `rejects_app_version_with_a_slash`, `rejects_invalid_bucket_name`, `rejects_privileged_app_port`. QA runs `rejects_app_version_with_a_newline`, `rejects_artifact_key_with_command_substitution`, `rejects_artifact_key_with_a_newline`, `rejects_artifact_key_with_a_leading_slash`, `rejects_artifact_key_with_an_empty_segment`, `rejects_bucket_name_with_a_quote`, `rejects_app_port_above_65535`, `accepts_app_port_1024` |
| `set -euo pipefail` stops the script at the right time | Yes. Line 10, before the first command (only the shebang and comments come before it). `trap ... ERR` at line 16 logs `failed at line N`. `if ! id app` (line 25) does not trigger `-e`. Every later command (dnf, useradd, `aws s3 cp`, unzip, chown, systemctl) stops the script on failure, so the unit is never enabled with a missing release. The script has no pipe, so `pipefail` changes nothing today. | QA runs `strict_mode_before_the_first_command`, `boot_steps_in_order` |
| Quoted heredoc `'UNIT'` | Bash expands nothing between `<<'UNIT'` and `UNIT` (lines 46-74). `templatefile()` has already replaced `${app_port}` and `${app_version}`. The rendered unit, compared line by line, is correct and contains no `$`. No leftover `${` or `%{` anywhere in the rendered script. | QA runs `rendered_unit_file_is_exact` (a mutation `RestartSec=3` in the expected text fails it, so the comparison is not vacuous), `no_unrendered_template_expression`; dev run `user_data_follows_the_inputs` |
| `ProtectSystem=strict` vs what the app writes | No conflict. The app writes only to stdout (`app/src/log.js`), which `StandardOutput=journal` sends to the journal. It reads `/opt/app/current` (readable), and calls the metadata service over the network. `PrivateTmp=yes` gives it a private writable `/tmp`, which it does not use. | Reading of `app/src/*.js`, [systemd.exec](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html) |
| `TimeoutStopSec` longer than the app deadline | Yes. `TimeoutStopSec=30` (line 64); the app's shutdown deadline is 10 s (`app/src/server.js`, `SHUTDOWN_TIMEOUT_MS`) and its fallback exit 15 s (`app/src/stop.js`, `FORCE_EXIT_AFTER_MS`). | Dev assertion `TimeoutStopSec=30` in `user_data_installs_downloads_and_starts_the_app`; QA app test `TimeoutStopSec is longer than the fallback exit of the app` reads the template and compares with the app constants, so a later change to either side fails the test |
| Unit environment matches the app | `Environment=PORT` and `Environment=APP_VERSION` are exactly the names `loadConfig` reads; `ExecStart` runs `server.js`, the entry point at the release root. | QA app tests `the unit sets exactly the environment variables that the app reads`, `ExecStart runs server.js, ...` |
| Template rendered with sample values and asserted | Yes, by the dev (`user_data_*` runs) and now also as a full unit comparison by QA. | As above |

### 2.4 Plan sizes in the learning note

Not measured by QA. `terraform test -verbose` prints the whole plan of 38 resources, which is longer than the tool output limit, so the `Plan:` line could not be captured. The numbers follow from the code:

- `git diff a13d5c2..HEAD -- "*.tf"` adds exactly 4 resource blocks, none with `count` or `for_each`: `module.app_iam.aws_iam_role_policy_attachments_exclusive.this`, `module.app_iam.aws_iam_role_policies_exclusive.this`, `module.compute.aws_launch_template.this`, `module.compute.aws_autoscaling_group.this`. The other additions are data sources (`aws_ssm_parameter.ami`, `aws_region`, `aws_ami`), which a plan does not count. The Task 8 review measured `Plan: 34 to add` from an empty state (`docs/qa/review-task-08.md`, 2.3). 34 + 4 = 38, as `docs/learning/task-09.md`, step 1 says.
- On the Task 8 state: the same 4 resources are added. `module.alb.aws_lb_target_group.app` changes in place, because the four health check values change from the provider defaults (30, 6, 3, 3) to 10, 5, 2, 2, and none of these arguments forces a new resource in the provider docs. Nothing else changes: the app files are unchanged (no `app/` file outside `app/test/` in the diff), so the version and the S3 object stay; `default_tags` keep the same values through `local.tags`; the security group change is a comment. So `4 to add, 1 to change, 0 to destroy`. The note says this line is derived and not measured; that is accurate.
- The QA app test file is under `app/test/`, which the release excludes, so the version `1e359c14033f` stays.

### 2.5 Internal references in changed files

```text
PS> git diff --name-only "-GD-[0-9][0-9]" a13d5c2 HEAD
(no output)
PS> git diff --name-only "-G([Dd]ecision [0-9]+|plan\.md|handoff\.md|quyết định [0-9]+)" a13d5c2 HEAD
(no output)
```

No added or removed line in the diff names a decision ID, `plan.md` or `handoff.md`.

## 3. Acceptance criteria

| AC | Source | Criterion | Result | Evidence |
|---|---|---|---|---|
| AC-1 | Backlog AC 1; issue 1 | IMDSv2: `http_endpoint = "enabled"`, `http_tokens = "required"`, hop limit 1 | Pass | `modules/compute/tests/compute.tftest.hcl`, run `imdsv2_required_with_hop_limit_1` |
| AC-2 | Backlog AC 2; issue 1 | `associate_public_ip_address = false`; only the app security group | Pass | Run `no_public_ip_and_only_the_app_security_group` (also no `vpc_security_group_ids`); `envs/dev/tests/compute_wiring.tftest.hcl`, run `compute_uses_private_subnets_app_sg_and_target_group` |
| AC-3 | Backlog AC 3; issue 1 | Root volume gp3, encrypted | Pass | Run `root_volume_gp3_encrypted`; `root_volume_follows_the_ami`, `rejects_volume_smaller_than_the_ami` |
| AC-4 | Backlog AC 4; issue 2 | Exactly the subnets and the target group passed in; ELB health check; `min_size`, `max_size` from inputs | Pass | Run `group_uses_subnets_target_group_and_elb_health_check` (`command = apply`); `custom_sizes_grace_period_and_volume`; dev root `compute_uses_private_subnets_app_sg_and_target_group`, `root_passes_inputs_to_compute_module` |
| AC-5 | Backlog AC 5 | Group uses `latest_version`, not `$Latest` | Pass | Run `group_uses_subnets_target_group_and_elb_health_check` (mock `latest_version = 3`) |
| AC-6 | Backlog AC 6; issue 3 | User data installs `nodejs24`, downloads `s3://<bucket>/<key>`, runs `/usr/bin/node-24 .../server.js` as `User=app` with `Restart=always` and the version, enables `app` | Pass, see R9-04 | Runs `user_data_installs_downloads_and_starts_the_app`, `user_data_follows_the_inputs`. QA: `rendered_unit_file_is_exact`, `boot_steps_in_order`, `strict_mode_before_the_first_command` |
| AC-7 | Backlog AC 7 | `tag_specifications` for `instance` and `volume` carry every tag | Pass | Run `tag_specifications_carry_project_tags`; dev root `dev_compute` (`instance_tags == merge(local.tags, {Name})`). QA: `name_tag_in_inputs_is_overridden`, `empty_tags_still_give_the_name_tag` |
| AC-8 | Backlog AC 8 | A single subnet fails validation | Pass | Runs `rejects_single_subnet`, `rejects_duplicate_subnets` |
| AC-9 | Backlog AC 9 | By reading: no `desired_capacity`, no `key_name` | Pass | `modules/compute/main.tf:121-178` has no `desired_capacity`; `main.tf:46-119` has no `key_name` (also asserted `key_name == null` in `launch_template_basics`). A test cannot assert `desired_capacity == null`: the attribute is optional and computed, so it is unknown under plan and filled by the mock under apply |
| AC-10 | Backlog AC 10 | `envs/dev`: group `devop2-dev-app` with AMI and bucket from `override_data` | Pass | `envs/dev/tests/compute_wiring.tftest.hcl`, run `dev_compute` (also the SSM parameter name, `t3.micro`, 2, 4, `local.tags`) |
| AC-11 | Backlog AC 11; issue 2 | 2 instances in service, one per private subnet; 2 healthy targets | Manual, for the PO | Section 8 |
| AC-12 | Backlog AC 12; issue 1 | Each instance: no public IPv4, IMDSv2 with hop limit 1, gp3 encrypted | Manual, for the PO | Section 8. Supporting: AC-1 to AC-3 |
| AC-13 | Backlog AC 13; issue 3 | Session Manager: service active as `app`, `node-24` 24.x, `/health` ok; proves the download without `kms:Decrypt` | Manual, for the PO | Section 8 (R8-01) |
| AC-14 | Backlog AC 14 | `systemctl restart app` logs the shutdown line, then a new start | Manual, for the PO | Section 8 |
| AC-15 | Backlog AC 15; issue 4 | 10 requests show both AZs; `version` equals `app_version` | Manual, for the PO | Section 8 |
| AC-16 | Backlog AC 16 | Checkov: no failed check; every new skip documented | Pass | 2.1: 101 passed, 0 failed, 18 skipped; no new skip. `CKV2_AWS_5` on the app group keeps its skip with a new reason (`modules/security/main.tf:22`, ADR 0007 row) |
| AC-17 | Backlog AC 17 | Teardown leaves no running instance with `Project = devop2` | Manual, for the PO | Section 8 |

## 4. Scope and part A

### 4.1 Task 9 scope

| # | Requirement | Source | Result | Evidence |
|---|---|---|---|---|
| S-01 | AMI from `/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64`, `insecure_value` | Backlog | Pass | `envs/dev/main.tf:84-86`; run `dev_compute` |
| S-02 | `local.tags` for `default_tags` and for the module | Backlog | Pass | `envs/dev/main.tf:13-19`, `providers.tf:4-8`; run `dev_compute` asserts `local.tags` and `instance_tags`. That the provider block uses the same map is checked by reading (a test cannot read provider configuration) |
| S-03 | Variables for type, min, max; tfvars `t3.micro`, 2, 4 | Backlog | Pass, see R9-02 | `envs/dev/variables.tf:70-83`, `terraform.tfvars` |
| S-04 | `module "compute"` wired to network, security, alb, release, app-iam | Backlog | Pass, see R9-01 | `envs/dev/main.tf:88-105`; runs in `compute_wiring.tftest.hcl` |
| S-05 | Output `asg_name` | Backlog | Pass | `envs/dev/outputs.tf`; run `dev_compute` |
| S-06 | Module inputs | Backlog | Pass, see R9-03 | Names differ from the backlog (`ami_id`, `private_subnet_ids`, `app_sg_id` instead of `image_id`, `subnet_ids`, `security_group_id`); extra `root_volume_size_gib` |
| S-07 | Launch template settings (profile, ENI, IMDS, volume, EBS-optimized, monitoring, tags, no key, user data) | Backlog | Pass | `modules/compute/main.tf:46-119`; runs in section 3 |
| S-08 | Boot script steps 1-6 | Backlog | Pass, see R9-04 | 2.3 |
| S-09 | Group settings (subnets, target group, ELB, grace period, no desired, `latest_version`) | Backlog | Pass | `main.tf:121-178` |
| S-10 | Outputs `asg_name`, `launch_template_id`, `launch_template_latest_version` | Backlog | Pass | `outputs.tf`; run `outputs` |
| S-11 | Module README with the boot sequence | Backlog | Pass | `modules/compute/README.md`, "Boot sequence" |
| S-12 | Learning note topics | Backlog | Pass, see R9-05 | `docs/learning/task-09.md`, "Khái niệm chính" covers every listed topic |
| S-13 | Module layout and versions | Conventions | Pass | `versions.tf`: `>= 1.11`, `aws >= 6.0, < 7.0`; every variable has `type` and `description`; every output has `description` |

### 4.2 Part A

| Item | Status | Evidence |
|---|---|---|
| Exclusive role policies | Done | `modules/app-iam/main.tf:102-110`; runs `exclusive_managed_policies`, `exclusive_inline_policies`. QA: `exclusive_lists_match_the_policy_resources` (the lists equal the attachment ARN and the inline policy name, so the resources never fight), `exclusive_managed_list_follows_the_partition` (`aws-cn`), `exclusive_lists_for_prod` |
| R8-04 (README and counts) | Fixed | `modules/app-iam/README.md`, "Tests", names `app_iam_edge_cases.tftest.hcl`; `docs/learning/task-08.md` rows for the QA files: 30 on the Task 8 branch, 35 on this branch (QA count: 24 + 11 = 35 before the Task 9 QA file) |
| R8-06 (wildcard boundary) | Fixed | `modules/app-iam/variables.tf:45-52`: name and path limited to `[A-Za-z0-9+=,.@_-]`; runs `rejects_boundary_with_a_wildcard`, `rejects_boundary_with_a_wildcard_inside_the_name`, `accepts_boundary_with_a_path`. The QA runs of Task 8 (`accepts_boundary_in_another_partition`, `rejects_boundary_with_short_account_id`) still pass |
| Health check of the target group | Done | `modules/alb/main.tf:49-59`, `variables.tf:73-131`; runs `target_group` (defaults 10, 5, 2, 2), `custom_health_check`, `accepts_health_check_range_ends`, `accepts_shortest_health_check` and 11 `rejects_*` runs. QA: `accepts_timeout_one_below_interval`, `rejects_interval_5_with_the_default_timeout`, `rejects_timeout_above_interval`, fractional timeout and thresholds, `custom_values_keep_path_port_and_matcher` |

## 5. Test design and edge cases

### 5.1 Gaps in the dev's tests, closed by QA

| Gap | Why the dev's tests miss it | QA test |
|---|---|---|
| The heredoc delimiter is quoted, and the whole rendered unit is right | The dev checks single lines with `strcontains`; an extra line (for example `ExecStartPre=`) or an unquoted `<<UNIT` would pass | `rendered_unit_file_is_exact` |
| No template expression left unrendered | Not checked | `no_unrendered_template_expression` |
| Strict mode comes before the first command; the ERR trap exists | `strcontains` finds `set -euo pipefail` anywhere | `strict_mode_before_the_first_command` |
| Order of the boot steps | Each step is checked alone | `boot_steps_in_order` (also the `useradd` options) |
| Newline, `$(...)`, leading `/`, empty segment, quote in bucket name, port 65536, port 1024 | The dev covers `'; rm -rf / #`, space, slash, `*`, port 80 | 8 runs in `compute_edge_cases.tftest.hcl` |
| A `Name` key in `var.tags`; empty tags | Only the standard tag map is used | `name_tag_in_inputs_is_overridden`, `empty_tags_still_give_the_name_tag` |
| `TimeoutStopSec` vs the app constants; unit environment names vs `loadConfig` | The Terraform test checks `TimeoutStopSec=30` but not its relation to the app | `app/test/qa-task09-unit.test.js` (4 tests) |
| Timeout one below the interval; interval 5 with the default timeout; fractional timeout and thresholds | Ends of the ranges and equality only | 7 runs in `alb_health_check_edge_cases.tftest.hcl` |
| Exclusive lists equal the policy resources; partition; prod | Length and `contains` for dev in the commercial partition | 3 runs in `app_iam_exclusive_edge_cases.tftest.hcl` |

### 5.2 Committed QA tests

- `modules/compute/tests/compute_edge_cases.tftest.hcl` (new, 14 runs, `command = plan`, same mock provider as the dev's file).
- `modules/alb/tests/alb_health_check_edge_cases.tftest.hcl` (new, 7 runs, `command = plan`).
- `modules/app-iam/tests/app_iam_exclusive_edge_cases.tftest.hcl` (new, 3 runs, `command = plan`, `override_data` for the partition).
- `app/test/qa-task09-unit.test.js` (new, 4 tests; reads `modules/compute/templates/user_data.sh.tftpl` from the repository and requires `app/src/*`; starts no program and opens no port).

All 28 pass on the current code; none needed a code change.

### 5.3 Claims checked in the learning note, README, runbook and evidence

| Claim | Where | Result | Evidence |
|---|---|---|---|
| `Plan: 38 to add` from an empty state | `task-09.md`, step 1 | Consistent, derived | 2.4 |
| `Plan: 4 to add, 1 to change` on the Task 8 state | step 1 | Consistent, derived (the note says so) | 2.4 |
| 31 runs in `compute.tftest.hcl`; `envs/dev` 17 passed | file table | Confirmed | 2.1 |
| `app_iam` 35 passed on this branch | `task-08.md` | Confirmed before the Task 9 QA file (now 38) | 2.1 |
| "Thử phá" in `envs/dev/main.tf`: 15 passed, 2 failed | `task-09.md`, "Giải thích code" | Not re-run (needs edits outside `tests/`). By reading: public subnets fail the `toset(private_subnet_ids)` comparison; a fixed `t3.micro` fails the `t3.small` assertion of `root_passes_inputs_to_compute_module`. Plausible | |
| AWS CLI v2 is on the standard AL2023 AMI | compute README, step 3 | Cited (AL2023 image comparison); not verifiable without AWS. The PO checklist covers it: the download line in the journal | Section 8 |
| `CKV_AWS_126` evaluates no launch template | compute README, learning note | Not re-run alone; the full scan reports 0 failed, which is consistent | 2.1 |
| `CKV2_AWS_5` still reported for the app group without the skip | ADR 0007; security README | Not re-run (needs an edit outside `tests/`); the reason matches the Task 6 reproduction for the ALB group | |
| "Apply xong ... ASG mới bắt đầu bật máy" | `task-09.md`, step 1 | Imprecise | R9-05 |
| Session Manager commands and plugin path | runbook, learning note step 4 | Match the AWS install page cited by the dev; not run | Section 8 |

## 6. Findings

No blocker or major finding.

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R9-01 | minor | `envs/dev/main.tf:88-105`; `modules/network/outputs.tf:24-27`; `modules/security/outputs.tf:6-9`; `modules/app-iam/outputs.tf:11-14` | The group depends only on the private subnets, the security group, the instance profile, the target group and the S3 object. It does not depend on `aws_route_table_association.private`, `aws_route.private` (NAT), `aws_vpc_endpoint.s3`, the app security group rules (`aws_vpc_security_group_egress_rule.app_https`, `aws_vpc_security_group_ingress_rule.app_from_alb`) or the role policies (`aws_iam_role_policy.artifacts`, the SSM attachment). From an empty state Terraform may create the group, and the first instances may boot, before the private subnets have a route to the S3 endpoint or the NAT gateway, before HTTPS egress is allowed, or before the role may read the release. The boot script then fails (`failed at line N`), and the group replaces the instance after the grace period (about 5 to 6 minutes later). The site still comes up, but the first boot time measured for the evidence and the journal can show a failure that is not a bug in the script. Every session starts from an empty state, so this can happen each time. Not reproducible with the mock provider. | Dev, at the start of Task 10: make the outputs carry the dependency, for example `depends_on = [aws_route_table_association.private, aws_route.private, aws_vpc_endpoint.s3]` on `private_subnet_ids`, `depends_on` on the rules for `app_sg_id`, and on the policy resources for `instance_profile_name`. Avoid `depends_on` on the whole module call, because it defers the data sources inside `modules/compute` to the deployment. Until then the PO checklist asks for the group's activity history (section 8). |
| R9-02 | minor | `envs/dev/variables.tf:75-78` | `asg_min_size` says "At least 2, one per Availability Zone", but the root has no validation, and `modules/compute` accepts `min_size = 1`. A tfvars value of 1 would leave one instance in one AZ, which is problem 1 again. The other new root variables also have no validation (the module validates them). | Dev, at Task 10 or 11: add `validation { condition = var.asg_min_size >= 2 }` in the root (prod reuses the file), or change the description. |
| R9-03 | info | `modules/compute/variables.tf`; `docs/backlog/task-09.md`, Scope | Input names differ from the backlog: `ami_id`, `private_subnet_ids`, `app_sg_id` instead of `image_id`, `subnet_ids`, `security_group_id`; extra input `root_volume_size_gib`. The behavior matches. | TL: accept, or ask BA to update the backlog. |
| R9-04 | info | `modules/compute/templates/user_data.sh.tftpl:43`, `:56`, `:59`; backlog AC 6 | The backlog names `ExecStart=/usr/bin/node-24 /opt/app/server.js`; the code runs `/opt/app/current/server.js`, a symlink to `/opt/app/<version>`. This is a sound refinement (each release in its own folder), tested by the dev and by QA. | TL: accept; no change. |
| R9-05 | info | `docs/learning/task-09.md`, step 1, paragraph after `$dns = ...` | "Apply xong không có nghĩa máy đã chạy app: ASG mới bắt đầu bật máy." The provider waits up to 10 minutes for `min_size` instances that are healthy in the group (2.2), so after the apply the two instances exist and are InService, but the app may still be installing and the target group may still show `initial`. The evidence file says this correctly. The advice to wait 3 to 5 minutes is right. | Dev, next time the note is edited: "Apply xong thì 2 máy đã InService trong ASG, nhưng app có thể chưa chạy xong; target group còn `initial`." |
| R9-06 | info | `docs/evidence/task-09.md`, "Session Manager" | The evidence block has no `journalctl -t devop2-user-data` line and no line that records the download without `kms:Decrypt` (R8-01), and its expected plan numbers only point to the learning note. The learning note and the checklist below have them. | TL or BA: add the boot journal and the R8-01 result to the evidence file before the PO fills it. |
| R9-07 | info | `modules/compute/templates/user_data.sh.tftpl:60-61` | `Restart=always` with `RestartSec=2` and the systemd defaults (`StartLimitBurst=5` in `StartLimitIntervalSec=10s`) means a crash loop ends with the unit in `failed` state after about 5 starts. The instance then fails the health check and the group replaces it, which is the intended outcome. Further sandbox options (`ProtectKernelTunables`, `RestrictAddressFamilies`, an empty `CapabilityBoundingSet`) are possible but not required by the backlog. | No change needed. |

## 7. Not checked, and why

- Anything that needs AWS: the deployment, target health, the instances, Session Manager, the boot journal, the AZ responses, the download of an SSE-KMS object without `kms:Decrypt` (R8-01), the teardown. No credentials, and the tester may not call AWS. They are in the PO checklist.
- The `Plan:` lines: the verbose plan is longer than the tool output limit (2.4). Derived from the diff.
- The dependency race of R9-01: a mock provider creates everything at once, so the order cannot be observed.
- The dev's mutations in `envs/dev/main.tf` and the `CKV2_AWS_5` retry without the skip: both need edits outside `tests/`. Checked by reading (5.3).
- The app on Node.js 24 and the AL2023 packages (`nodejs24`, `node-24`, `awscli-2`, `unzip`, `logger`): only Node 26 is on this machine, and AL2023 is not available here. The checklist covers them.

## 8. Manual checks for the PO after the deployment

These follow `docs/evidence/task-09.md` and `docs/learning/task-09.md`, steps 1 to 5. Every `aws` command here only reads. Do not paste the account ID: target group, group and instance profile ARNs contain it, and so does unfiltered `describe-instances` output.

Local checks:

- [ ] `scripts/check.ps1` (no `-Skip*`): the Summary has PASS lines for `terraform test (modules/compute)`, `terraform test (envs/dev)`, `checkov` and `node --test (app)`.
- [ ] `git status app` prints nothing before the plan.

dev, in `envs/dev`:

- [ ] `aws sts get-caller-identity`: `Arn` ends with `user/devop2-admin`.
- [ ] `terraform init -backend-config=backend.hcl` prints `Terraform has been successfully initialized!` (new module).
- [ ] `terraform plan -out=tfplan` prints `Plan: 38 to add, 0 to change, 0 to destroy.` from an empty state, or `Plan: 4 to add, 1 to change, 0 to destroy.` on the Task 8 state (the change is the health check of `module.alb.aws_lb_target_group.app`).
- [ ] In the plan: the launch template has `http_tokens = "required"`, `http_put_response_hop_limit = 1`, `associate_public_ip_address = "false"`, `volume_type = "gp3"`, `encrypted = "true"`, no `key_name`; the group has `min_size = 2`, `max_size = 4`, `health_check_type = "ELB"`, `health_check_grace_period = 300`.
- [ ] After the deployment: `terraform output asg_name` is `"devop2-dev-app"`, `terraform output app_version` is `"1e359c14033f"`. Note the time.

Group, targets and instances:

- [ ] `aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names devop2-dev-app ...`: 2 instances `InService`, `Healthy`, one in `ap-southeast-1a`, one in `ap-southeast-1b`.
- [ ] `aws elbv2 describe-target-health ...`: 2 targets on port 3000, `healthy`. Record the minutes from the end of the deployment to 2 healthy targets.
- [ ] `aws autoscaling describe-scaling-activities --auto-scaling-group-name devop2-dev-app --max-items 10 --query "Activities[].[StartTime,StatusCode,Description]" --output table`: only the 2 launches. A "Terminating ... unhealthy" activity right after the first deployment points to R9-01; then read the boot journal of the replaced instance's successor and report the result.
- [ ] `aws ec2 describe-instances --instance-ids <id> --query ...`: `PublicIpAddress` is `None`, `HttpTokens` `required`, hop limit `1`, `t3.micro`.
- [ ] `aws ec2 describe-volumes --filters "Name=attachment.instance-id,Values=<id>" ...`: `gp3`, `True`, `8`.
- [ ] EC2 console, instance **Tags**: `Project`, `Environment`, `Owner`, `ManagedBy`, `Repository`, `Name = devop2-dev-app`. Same tags on its volume. No key pair; IAM role `devop2-dev-app`; only the security group `devop2-dev-app`.

Responses from both AZs:

- [ ] `1..10 | ForEach-Object { curl.exe -s "http://$dns/"; "" }`: the lines include both `ap-southeast-1a` and `ap-southeast-1b`, and every `version` is `1e359c14033f`.
- [ ] `curl.exe -s -o NUL -w "%{http_code}" "http://$dns/health"` prints `200`.

Session Manager (plugin installed first; `session-manager-plugin` prints the success line):

- [ ] `aws ssm start-session --target <id> --region ap-southeast-1` opens a session without an SSH key or port 22.
- [ ] `sudo systemctl status app --no-pager`: `active (running)`, command `/usr/bin/node-24 /opt/app/current/server.js`; `systemctl show app -p User` prints `User=app`.
- [ ] `node-24 --version` prints `v24.x.x`.
- [ ] `curl -s http://localhost:3000/health` prints `{"status":"ok"}`.
- [ ] `sudo journalctl -t devop2-user-data --no-pager`: in order `installing Node.js 24 and unzip`, `downloading s3://devop2-artifacts-<hex>/app/dev/app-1e359c14033f.zip`, `unpacking release 1e359c14033f into /opt/app/1e359c14033f`, `writing app.service`, `app.service started`; no `failed at line`.
- [ ] R8-01: the `unpacking` line follows the `downloading` line, so the role downloaded the SSE-KMS object with `s3:GetObject` only, without `kms:Decrypt` in its own policies. Write this result into the evidence file. If an `AccessDenied` that names `kms:Decrypt` appears instead, tear the environment down and report it.
- [ ] `sudo journalctl -u app --no-pager`: one `"event":"started"` line with `"port":3000`, `"version":"1e359c14033f"` and this instance's ID and AZ.
- [ ] `sudo systemctl restart app`, then `sudo journalctl -u app -n 3 --no-pager`: `"event":"stopped","forced":false`, then a new `"event":"started"`.
- [ ] Optional: `ls -l /opt/app` shows `current -> /opt/app/1e359c14033f`, owned by root.

Teardown:

- [ ] `terraform destroy` in `envs/dev` prints `Destroy complete! Resources: 38 destroyed.`
- [ ] `aws ec2 describe-instances --filters "Name=tag:Project,Values=devop2" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query "Reservations[].Instances[].InstanceId" --output text` prints nothing.
- [ ] EC2 console: no `devop2-dev-alb`; VPC console: no NAT gateway in the Available state and no Elastic IP with `Project = devop2`.
- [ ] Pull request: job `checks` green, description has `Closes #<issue of Task 9>`.
