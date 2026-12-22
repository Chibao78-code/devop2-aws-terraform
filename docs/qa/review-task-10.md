# QA review: Task 10 (scaling, self-healing, zero-downtime deploys) and the Task 9 fixes

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Date | 2026-12-22 |
| Branch | `task-10-scaling`, compared with `9188086` |
| Commits reviewed | `git diff 9188086..HEAD`: `85c6051` (BA, backlog and evidence only), `ffa455f` (R9-01), `0af65fd` (R9-02), `1383398` (R9-05), `67a7a39` (scaling policy and instance refresh), `90a50ee` (k6 script), `ce13e8e` (runbook drills), `6b7d0a7` (learning note). HEAD was `6b7d0a7`; `git status --short` was empty before QA started. |
| Reviewed against | `docs/backlog/task-10.md` (Scope, Acceptance criteria); issue "Task 10" in `scripts/create-task-issues.ps1` (6 criteria); `docs/evidence/task-10.md`; `docs/qa/review-task-09.md`, section 6; `docs/team.md`, section 5.2; `docs/conventions.md` |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked); archive provider 2.8.1 (real); TFLint 0.66.0 with ruleset AWS 0.50.0; Checkov 3.4.15; Node.js v26.15.1. k6 is not installed and was not run. |

Line numbers refer to the files at `6b7d0a7`, and to the QA test files at the QA commit.

Severity scale, as in `docs/qa/review-task-02.md`:

- **blocker**: wrong or insecure behavior, or a broken quality gate. Fix before the pull request merges or before anything is deployed.
- **major**: a requirement from the backlog, the plan or the conventions is missing or unproven. Fix before Task 10 is marked done.
- **minor**: a gap in code, tests, validation or documentation with low risk. Fix at the start of the next task.
- **info**: an observation or a question. No change required.

## Summary

- No blocker, no major and no minor finding. Six info findings (section 6).
- Each of the 6 Task 10 criteria in the issue script and each of the 12 backlog criteria has a passing test, a reading check or a step in the PO checklist (section 3). The 3 drills, the postmortem and the teardown need AWS and are in the PO checklist (section 8).
- `scripts/check.ps1` exits 0 on the dev's commit; every Summary line is PASS. Checkov at the repository root: 101 passed, 0 failed, 18 skipped (no new skip).
- Scaling and refresh match the provider documentation v6.75.0: a change of `launch_template` always starts a refresh, `$Latest` starts none, the resource does not wait, and an update cancels a running refresh. `skip_matching = false` is right for code deployed by user data (2.2).
- R9-01, R9-02 and R9-05 are fixed (4.2). The `depends_on` lists name resources that exist in each module; `terraform validate` and every plan with the mock provider still run, so there is no dependency cycle.
- The dev's two QA file edits change no assertion: `compute_edge_cases.tftest.hcl` only gains 3 input values in the file-level `variables` block, and `security_wiring.tftest.hcl` only gains `arn_suffix` in two mock defaults (`git diff 9188086..HEAD` on both files).
- Plan size measured: `Plan: 39 to add, 0 to change, 0 to destroy.` from an empty state, as the learning note says. The two other plan lines in the note are derived and consistent with the diff (2.4).
- The gap the dev named is closed: a new QA file in `envs/dev` gives the load balancer and the target group other ARN suffixes per run through `override_resource`, so a suffix written into `envs/dev/main.tf` by hand fails (5.1).
- QA added 25 checks: 15 runs in `modules/compute`, 2 runs in `envs/dev`, 8 app tests on `scripts/loadtest.js`, all passing on the current code (5.2).

## 1. Commits and files

### 1.1 Commits

From `git log --oneline -12` and `git diff --stat 9188086..HEAD` (25 files, 1215 insertions, 95 deletions):

| Commit | Message | Main files |
|---|---|---|
| `85c6051` | docs(backlog): align task 09 with the code and skip the prod plan when prod is empty (task 10) | `docs/backlog/task-09.md`, `task-14.md`, `docs/evidence/task-09.md`, `task-14.md` |
| `ffa455f` | fix(network,security,app-iam): make the subnet, group and profile outputs wait for routes, rules and policies, so the first instances can boot (task 09) | `modules/network/outputs.tf`, `modules/security/outputs.tf`, `modules/app-iam/outputs.tf`, READMEs |
| `0af65fd` | fix(compute,dev): require at least 2 instances, one per Availability Zone, in the module and the root (task 09) | `modules/compute/variables.tf`, `envs/dev/variables.tf`, tests |
| `1383398` | docs(learning): say that the provider waits for min_size instances in service, not for healthy targets (task 09) | `docs/learning/task-09.md` |
| `67a7a39` | feat(compute,dev): scale on requests per target and replace instances with a launch-before-terminate instance refresh (task 10) | `modules/compute/*`, `envs/dev/*` |
| `90a50ee` | feat(scripts): add a k6 load test with a scale profile and a zero-failure deploy profile (task 10) | `scripts/loadtest.js` |
| `ce13e8e` | docs(runbook): add the instance failure, scaling and deploy-under-load drills and a postmortem template (task 10) | `docs/runbook.md` |
| `6b7d0a7` | docs(learning): explain target tracking, warmup, the 100/200 instance refresh and the drills (task 10) | `docs/learning/task-10.md` |

### 1.2 Files

| File | How reviewed |
|---|---|
| `modules/compute/main.tf`, `variables.tf`, `outputs.tf`, `README.md`, `tests/compute.tftest.hcl` | Diff line by line, run; provider documentation v6.75.0 |
| `modules/compute/tests/compute_edge_cases.tftest.hcl`, `envs/dev/tests/security_wiring.tftest.hcl` (QA files edited by the dev) | Diff: no assertion changed |
| `envs/dev/main.tf`, `variables.tf`, `terraform.tfvars`, `tests/compute_wiring.tftest.hcl` | Diff line by line, run |
| `modules/network/outputs.tf`, `modules/security/outputs.tf`, `modules/app-iam/outputs.tf` with each `main.tf` | Every name in `depends_on` checked against the resources of the module (R9-01) |
| `scripts/loadtest.js` | Line by line; k6 documentation and k6 source (2.3); QA app tests |
| `docs/runbook.md`, `docs/learning/task-10.md`, `docs/learning/task-09.md`, `docs/evidence/task-10.md` | Commands and claims (2.5, 5.3); checklist (section 8) |
| `docs/backlog/*`, `docs/evidence/task-09.md`, `task-14.md` (BA commit) | Read; documentation only |

## 2. Commands and main output

### 2.1 Quality gate

From the repository root, on the dev's commit:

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

PS> checkov --config-file .checkov.yaml
Passed checks: 101, Failed checks: 0, Skipped checks: 18
```

With the QA tests in place (`terraform test -no-color` and `node --test` in each folder):

```text
modules/compute   Success! 75 passed, 0 failed.   (46 dev + 14 QA Task 9 + 15 QA Task 10)
envs/dev          Success! 20 passed, 0 failed.   (18 dev + 2 QA Task 10)
node --test (app) tests 67, pass 67, fail 0       (59 + 8 QA Task 10)
```

The transcript of the full script is longer than the tool output limit, so only its head and its Summary tail were captured.

### 2.2 Scaling and instance refresh against provider v6.75.0

Source: [`aws_autoscaling_group`, v6.75.0](https://github.com/hashicorp/terraform-provider-aws/blob/v6.75.0/website/docs/r/autoscaling_group.html.markdown), "instance_refresh Block" and its notes, read 2026-12-22.

| Point | Documentation | Code | Result |
|---|---|---|---|
| What starts a refresh | "A refresh will always be triggered by a change in any of `launch_configuration`, `launch_template`, or `mixed_instances_policy`." | `launch_template { version = aws_launch_template.this.latest_version }` (`modules/compute/main.tf:161-164`); no `triggers` | Correct. A new release changes the user data, so a new template version, so the group's `launch_template` |
| `$Latest` | "A refresh will not start when `version = "$Latest"` is configured" | Version number used | Correct |
| Waiting | "This resource does not wait for the instance refresh to complete." | Comment `main.tf:166-169`; runbook drill 3, step 4 | Correct |
| Running refresh | "When this resource is updated, any existing refresh is cancelled." | Not mentioned | Info, R10-05 |
| `strategy` | "The only allowed value is `Rolling`." | `main.tf:178` | Correct |
| `min_healthy_percentage`, `max_healthy_percentage` | Max 100-200, default 100; min default 90 | 100 and 200 from locals (`main.tf:46-54`), used at `main.tf:181-182` | Correct |
| `instance_warmup` | Optional; default is the health check grace period | `tostring(var.instance_warmup_seconds)` (`main.tf:183`); `default_instance_warmup` on the group (`main.tf:150`) | Correct; the schema type is a string |
| `skip_matching` | Default `false` | Set `false` explicitly (`main.tf:184`) | Correct. AWS: "Skip matching doesn't check for code changes that are deployed from a user data script ... we recommend that you turn off skip matching" ([How an instance refresh works](https://docs.aws.amazon.com/autoscaling/ec2/userguide/instance-refresh-overview.html), "Limitations", read 2026-12-22) |
| Gap between min and max | "The difference between the minimum and maximum cannot be greater than 100" (same AWS page) | Precondition `main.tf:225-233` | Correct, see R10-01 |
| Target tracking metric | `ALBRequestCountPerTarget` with `resource_label` `<alb suffix>/<tg suffix>` | `main.tf:249-265`, label from `local.scaling_resource_label` | Correct; `terraform validate` passes with these names |

The precondition `max_size >= ceil(min_size * 200 / 100)` (`main.tf:236-239`) stops a group without room for a full set of new instances at the normal size. Runs `rejects_max_size_without_room_for_the_refresh` (2 and 3), QA `rejects_max_size_one_below_200_percent` (3 and 5), QA `rejects_max_size_equal_to_min_size` (2 and 2) fail it; `accepts_max_size_twice_min_size` (3 and 6) and QA `accepts_dev_sizes_at_exactly_200_percent` (2 and 4) pass.

### 2.3 `scripts/loadtest.js` against the k6 documentation

| Point | Source (read 2026-12-22) | Result |
|---|---|---|
| `ramping-arrival-rate`: `stages` (required), `preAllocatedVUs` (required), `startRate`, `timeUnit`, `maxVUs` | [ramping-arrival-rate](https://grafana.com/docs/k6/latest/using-k6/scenarios/executors/ramping-arrival-rate/), "Options" | Names and types match (`loadtest.js:57-68`) |
| `constant-arrival-rate`: `duration`, `rate`, `preAllocatedVUs` (required), `timeUnit`, `maxVUs` | [constant-arrival-rate](https://grafana.com/docs/k6/latest/using-k6/scenarios/executors/constant-arrival-rate/), "Options" | Names match (`loadtest.js:69-76`). `rate` is an integer in the docs; see R10-03 |
| Threshold `rate==0`, `rate==1`, `rate<0.01` | [Thresholds](https://grafana.com/docs/k6/latest/using-k6/thresholds/): `<aggregation_method> <operator> <value>`; `rate` is the method of a Rate metric. The page lists no operators; the k6 parser does: `">" \| ">=" \| "<=" \| "<" \| "==" \| "===" \| "!="` ([`metrics/thresholds_parser.go`](https://github.com/grafana/k6/blob/master/metrics/thresholds_parser.go), master) | Valid syntax |
| Environment variables with `-e`, read through `__ENV` | [Environment variables](https://grafana.com/docs/k6/latest/using-k6/environment-variables/) | Matches; `BASE_URL` is required and checked against `^https?://<host>/?$` (`loadtest.js:40-42`) |
| No sleep in arrival-rate iterations | Both executor pages: "Don't put sleep at the end of an iteration" | No `sleep()` |
| ASCII only, LF, no hard-coded target or secret | QA app tests (5.2) | Pass. The only URL outside comments is the example in the error message at `loadtest.js:41` |

The script has not been run: k6 is not installed and it needs a live load balancer. A syntax error would show before the first request, as the learning note says.

### 2.4 Plan size

Measured with a temporary test file with one `command = plan` run and the same mocks and `override_data` as `compute_wiring.tftest.hcl`, in `envs/dev`:

```text
PS envs/dev> terraform test -verbose -no-color "-filter=tests\qa_tmp_plan_count.tftest.hcl" > build\qa-plan-count.txt
(the file was then read; the relevant lines:)
Plan: 39 to add, 0 to change, 0 to destroy.
...
Success! 1 passed, 0 failed.
```

The output went to a file under `envs/dev/build/` (ignored by Git) because the verbose plan is longer than the tool output limit. Neither temporary file is committed.

The other numbers in `docs/learning/task-10.md` cannot be measured with a mock: they need the state of Task 9 or a change in `app/`.

- On the Task 9 state, `Plan: 1 to add, 1 to change, 0 to destroy.`: derived and consistent. The diff adds exactly one resource block without `count` or `for_each` (`aws_autoscaling_policy.this`); the group changes in place (`default_instance_warmup` and the new `instance_refresh` block); no file under `app/` outside `app/test/` changes, so the release version, the user data and the launch template stay. Adding an `instance_refresh` block does not start a refresh, because only `launch_template` changes do (2.2). `depends_on` on outputs changes no resource.
- Drill 3, `Plan: 1 to add, 2 to change, 1 to destroy.`: derived and consistent. The S3 object key changes, which replaces the object (`create_before_destroy`: 1 add, 1 destroy); the launch template user data changes in place; the group's `launch_template.version` changes in place.
- `Destroy complete! Resources: 39 destroyed.`: consistent with the measured 39.

### 2.5 Runbook commands

- `aws autoscaling terminate-instance-in-auto-scaling-group --instance-id <id> --no-should-decrement-desired-capacity`: both flag names match the [AWS CLI reference](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/terminate-instance-in-auto-scaling-group.html) (read 2026-12-22). The boolean is required; `--no-should-decrement-desired-capacity` keeps the desired capacity, and the reference example uses the same form. Marked **changes AWS** for the PO.
- `terraform apply tfplan` in drill 3 is marked **changes AWS**. `git restore app/package.json` restores one named file, which the PO runs. Every other command in the section only reads (`describe-*`, `get-service-quota`, `terraform output`, `terraform plan`, `curl.exe`, `k6 run` sends HTTP requests only).
- `describe-instance-refreshes --max-records 1`: flag present in the [CLI reference](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/describe-instance-refreshes.html) cited by the dev; not re-fetched.

### 2.6 Internal references in changed files

```text
PS> git diff --name-only "-GD-[0-9][0-9]" 9188086 HEAD
(no output)
PS> git diff --name-only "-G([Dd]ecision [0-9]+|plan\.md|handoff\.md|quyết định [0-9]+)" 9188086 HEAD
(no output)
```

The QA files of this review name no decision ID, `plan.md` or `handoff.md` either.

## 3. Acceptance criteria

| AC | Source | Criterion | Result | Evidence |
|---|---|---|---|---|
| AC-1 | Backlog AC 1; issue 1 | One `TargetTrackingScaling` policy, `ALBRequestCountPerTarget`, `resource_label` from the two suffixes, `target_value` from the input | Pass | `modules/compute/tests/compute.tftest.hcl`, runs `scaling_policy_tracks_requests_per_target`, `scaling_follows_the_inputs`. QA `scaling_edge_cases.tftest.hcl`: `policy_is_enabled_without_step_settings`, `resource_label_has_six_parts_in_order`, `policy_targets_the_group_of_the_module` |
| AC-2 | Backlog AC 2; issue 2 | `instance_refresh` with `Rolling`, 100, 200; `skip_matching` not `true` | Pass | Runs `instance_refresh_launches_before_terminating`, `warmup_follows_the_input`; QA `refresh_has_no_rollback_alarms_or_checkpoints`, `accepts_warmup_of_30_seconds`, `accepts_warmup_of_900_seconds` |
| AC-3 | Backlog AC 3 | A different `artifact_key` gives different user data | Pass | Run `new_artifact_key_changes_the_user_data` (compares with the output of run `user_data_installs_downloads_and_starts_the_app`) |
| AC-4 | Backlog AC 4 | `envs/dev`: scaling target 60 | Pass | `envs/dev/tests/compute_wiring.tftest.hcl`, run `dev_compute`; QA `qa_scaling_label_wiring.tftest.hcl`, run `label_follows_other_suffixes` |
| AC-4a | Backlog Scope, root | The root passes the two ARN suffixes of `module.alb` | Pass | `compute_wiring.tftest.hcl`, run `compute_uses_private_subnets_app_sg_and_target_group`; QA `qa_scaling_label_wiring.tftest.hcl`, runs `label_follows_the_load_balancer_suffixes`, `label_follows_other_suffixes` (different suffixes per run, so a fixed value fails) |
| AC-5 | Backlog AC 5 | `loadtest.js` ASCII only, LF, base URL from an environment variable | Pass | `app/test/qa-task10-loadtest.test.js`: `loadtest.js is ASCII only and has no byte order mark`, `loadtest.js uses LF line endings and ends with a newline`, `the base URL comes only from the BASE_URL environment variable`, `no hard-coded URL outside comments, ...` |
| AC-6 | Backlog AC 6 | Runbook section with quota check, three drills, postmortem template | Pass | `docs/runbook.md`, "Incident drills (Task 10)": "Before the drills", "Drill 1" to "Drill 3", "Postmortem template" with every heading of the backlog |
| AC-7 | Backlog AC 7; issue 3 | Drill 1: site keeps answering, replacement launched, 2 healthy targets; failed requests recorded | Manual, for the PO | Section 8 |
| AC-8 | Backlog AC 8; issue 4 | Drill 2: desired capacity above 2, then back to 2; activity history shows both | Manual, for the PO | Section 8 |
| AC-9 | Backlog AC 9; issue 5 | Drill 3: `http_req_failed` 0.00%, every instance reports the new version | Manual, for the PO | Section 8. Supporting: deploy threshold `rate==0` checked by QA test `the deploy profile fails on any failed request or check` |
| AC-10 | Backlog AC 10; issue 6 | Postmortem for drill 1 in `docs/evidence/task-10.md` with the runbook template | Manual, for the PO | Section 8. The evidence file has the template headings |
| AC-11 | Backlog AC 11 | Checkov: no failed check | Pass | 2.1: 101 passed, 0 failed, 18 skipped; no new skip |
| AC-12 | Backlog AC 12 | Teardown leaves no running instance with `Project = devop2` | Manual, for the PO | Section 8 |

## 4. Scope and the Task 9 fixes

### 4.1 Task 10 scope

| # | Requirement | Source | Result | Evidence |
|---|---|---|---|---|
| S-01 | New inputs `alb_arn_suffix`, `target_group_arn_suffix`, a scaling target with its unit | Backlog | Pass | `modules/compute/variables.tf`: `alb_arn_suffix`, `target_group_arn_suffix` (suffix forms validated), `requests_per_target` (unit in the description, as in the backlog's own example; the name carries no unit word, see R10-06) |
| S-02 | Default instance warmup, same value for scaling and refresh | Backlog | Pass | `main.tf:150`, `:183`; no `estimated_instance_warmup` on the policy (asserted). 240 seconds instead of the backlog's assumption of 60; the README and the note call it an assumption to measure |
| S-03 | Deploy through a new template version; Terraform does not wait | Backlog | Pass | 2.2 |
| S-04 | Deregistration delay before termination | Backlog ("to verify") | Partly documented, see R10-04 | The lifecycle page documents it for scale-in events |
| S-05 | dev root: target 60 in `terraform.tfvars`, suffixes from `module.alb` | Backlog | Pass | `envs/dev/terraform.tfvars`, `envs/dev/main.tf:100-104`; AC-4, AC-4a |
| S-06 | `loadtest.js`: two profiles, fixed rate, check 200, threshold that fails on any failure, not in `check.ps1` | Backlog | Pass | 2.3; `scripts/check.ps1` unchanged in the diff |
| S-07 | Runbook drills and blameless postmortem template | Backlog | Pass | AC-6; postmortem headings: Summary, Impact, Timeline with time zone (UTC), Detection, Root cause, Resolution and recovery, What went well, What went wrong, Action items with owner and due date |
| S-08 | Learning note topics | Backlog | Pass | `docs/learning/task-10.md`, "Khái niệm chính": target tracking and its alarms, warmup vs grace period, 100/200 refresh, draining plus graceful shutdown plus keep-alive, reading a k6 summary |
| S-09 | Module layout and conventions | Conventions | Pass | Every new variable has `type` and `description`; every new output has `description`; numbers carry units where the conventions apply (`instance_warmup_seconds`) |

### 4.2 Task 9 fixes

| ID | Status | Evidence |
|---|---|---|
| R9-01 | Fixed | `modules/network/outputs.tf`: `private_subnet_ids` depends on `aws_route_table_association.private`, `aws_route.private`, `aws_vpc_endpoint.s3`, all defined in `modules/network/main.tf` (the route references the NAT gateway, so the NAT gateway is covered too). `modules/security/outputs.tf`: `app_sg_id` depends on `aws_vpc_security_group_ingress_rule.app_from_alb` and `aws_vpc_security_group_egress_rule.app_https`, both in `modules/security/main.tf`. `modules/app-iam/outputs.tf`: `instance_profile_name` depends on `aws_iam_role_policy_attachment.ssm`, `aws_iam_role_policy.artifacts`, `aws_iam_role_policy_attachments_exclusive.this`, `aws_iam_role_policies_exclusive.this`, all in `modules/app-iam/main.tf`. None of these modules takes an input from `modules/compute`, so no cycle is possible; `terraform validate` passes in every folder and the plan from an empty state runs (2.4). The module call has no `depends_on`, so the data sources in `modules/compute` stay in the plan. The ordering itself cannot be observed with a mock; the PO checklist keeps the activity history check |
| R9-02 | Fixed | `envs/dev/variables.tf:79-82` (`asg_min_size >= 2`), `modules/compute/variables.tf` (`min_size >= 2`); runs `rejects_asg_min_size_of_1` (root) and `rejects_min_size_of_1` (module) |
| R9-05 | Fixed | `docs/learning/task-09.md`, step 1: the instances are `InService` after the deployment, the target group may still be `initial` |
| R9-03, R9-06 | Addressed by the BA commit `85c6051` | `docs/backlog/task-09.md` uses the code's input names and release path; `docs/evidence/task-09.md` asks for the boot journal and the R8-01 result |

## 5. Test design and edge cases

### 5.1 Gaps in the dev's tests, closed by QA

| Gap | Why the dev's tests miss it | QA test |
|---|---|---|
| The dev root could write a fixed `alb_arn_suffix` equal to the mock value | `compute_wiring.tftest.hcl` compares the label with the mock value, which is also the value of `module.alb` | `envs/dev/tests/qa_scaling_label_wiring.tftest.hcl`: two `command = apply` runs, each with `override_resource` on `module.alb.aws_lb.this` and `module.alb.aws_lb_target_group.app` and its own suffixes; the second run uses its own `state_key`. A first draft without `state_key` failed the second run with the diff `actual: .../a1b2c3d4e5f60718/... expected: .../1122334455667788/...`, which shows that the assertion tells two labels apart |
| 200% boundaries | Only 2/3 (reject) and 3/6 (accept) | `rejects_max_size_one_below_200_percent` (3/5), `rejects_max_size_equal_to_min_size` (2/2), `accepts_dev_sizes_at_exactly_200_percent` (2/4) |
| Range ends of the new inputs | Only the values outside | `accepts_requests_per_target_of_1`, `rejects_negative_requests_per_target`, `accepts_warmup_of_30_seconds`, `accepts_warmup_of_900_seconds`, `rejects_fractional_warmup` |
| Suffix forms | Full ARNs and swapped suffixes only | `rejects_alb_suffix_with_a_trailing_slash`, `rejects_empty_target_group_suffix`, `rejects_network_load_balancer_suffix` (`net/...`), `resource_label_has_six_parts_in_order` |
| Policy enabled, no step or predictive settings; policy on the module's group for another prefix | Not checked | `policy_is_enabled_without_step_settings`, `policy_targets_the_group_of_the_module` |
| The refresh has no rollback, alarm or checkpoint that could stop a deploy (alarms come in Task 12) | Not checked | `refresh_has_no_rollback_alarms_or_checkpoints` |
| The k6 script rules | Not testable with Terraform; k6 not installed | `app/test/qa-task10-loadtest.test.js` (8 tests, text checks) |

### 5.2 Committed QA tests

- `modules/compute/tests/scaling_edge_cases.tftest.hcl` (new, 15 runs, `command = plan`, same mock provider as the dev's file).
- `envs/dev/tests/qa_scaling_label_wiring.tftest.hcl` (new, 2 runs, `command = apply` with the mock provider).
- `app/test/qa-task10-loadtest.test.js` (new, 8 tests; reads `scripts/loadtest.js` as text; starts no program and opens no port). The release excludes `app/test/`, so the app version stays `1e359c14033f`.

All 25 pass on the current code; none needed a code change.

### 5.3 Claims checked in the learning note, README and runbook

| Claim | Where | Result | Evidence |
|---|---|---|---|
| `Plan: 39 to add` from an empty state | `task-10.md`, step 1 | Confirmed, measured | 2.4 |
| `1 to add, 1 to change` on the Task 9 state; `1 to add, 2 to change, 1 to destroy` in drill 3 | `task-10.md`; runbook drill 3 | Consistent, derived (the note says so) | 2.4 |
| `modules/compute` 60 passed (46 + 14), `envs/dev` 18 passed | file table | Confirmed before the QA files of this review | 2.1 |
| Checkov 101 / 0 / 18 | `task-10.md`, "Checkov" | Confirmed | 2.1 |
| "Thử phá" results (precondition stops run 1; 34 passed, 4 failed; root 2 failed) | `task-10.md` | Not re-run (needs edits outside `tests/`). By reading: min 90 with max 200 gives a gap of 110, so the first precondition fails at the first run that plans the group; the second row breaks four named runs that assert these values. Plausible | |
| `instance_warmup` is a string in the schema | `task-10.md`, "Giải thích code" | Consistent: the run asserts `tonumber(...)`, `terraform validate` accepts `tostring(...)` | |
| Terminate through the API waits for the deregistration delay | runbook, drill 1 | Partly documented | R10-04 |
| Alarm prefix `TargetTracking-<group>` | runbook drill 2, note exercise 2 | Marked "to verify" by the dev | |
| k6 install by winget | note step 2 | Matches the [k6 install page](https://grafana.com/docs/k6/latest/set-up/install-k6/) cited by the dev; not re-run (the tester may not install software) | |

## 6. Findings

No blocker, major or minor finding.

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R10-01 | info | `modules/compute/main.tf:226-231` | The first precondition checks `min >= 0`, `max <= 200`, `max >= 100` and `max - min <= 100`, but not `min <= 100`. A later edit to `min = 150, max = 200` would pass it, while the valid range of the minimum is 0-100 ([instance maintenance policy](https://docs.aws.amazon.com/autoscaling/ec2/userguide/instance-maintenance-policy-overview-and-considerations.html), "Minimum healthy percentage", read 2026-12-22). The error message already says "0 to 100". The values are constants today, so nothing is wrong now. | Dev, next time the file is edited: add `local.refresh_min_healthy_percentage <= 100`. |
| R10-02 | info | `modules/compute/main.tf:236-239`; `modules/compute/README.md`, "Scaling and deploys" | The precondition covers a deploy at the normal size only. A deploy while the group runs at `max_size` (for example 4 after drill 2) asks for 200% of 4; whether AWS then exceeds `max_size` or replaces fewer at a time is not documented on the pages read. The README says so and leaves it to drill 3. | PO: run drill 3 only after the group is back at 2 instances (checklist), or record what happens if it is not. |
| R10-03 | info | `scripts/loadtest.js:45-51`, `:71` | `positiveNumber` accepts a fractional `RATE` (for example `2.5`), but `rate` is an integer option of `constant-arrival-rate` in the k6 documentation (2.3). What k6 does with 2.5 is not verified. `HOLD` and `DURATION` are passed through unchecked; k6 parses them. The defaults are whole numbers. | Dev, optional: require a whole number for `RATE`. |
| R10-04 | info | `docs/runbook.md`, drill 1, paragraph "Expected"; `docs/backlog/task-10.md`, Scope | The runbook says that a termination through the Auto Scaling API deregisters the instance and waits for the deregistration delay. The cited [lifecycle page](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-lifecycle.html) (read 2026-12-22) states the deregistration and the delay for scale-in events; it does not list `TerminateInstanceInAutoScalingGroup` by name. The drill measures it. | PO: record in the evidence whether the target went `draining` before the instance stopped. |
| R10-05 | info | `docs/runbook.md`, drill 3, step 6; provider docs (2.2) | "When this resource is updated, any existing refresh is cancelled." If the PO deploys the revert of drill 3 while the first refresh still runs, Terraform cancels it and starts a new one. Not harmful, but the evidence would then show `Cancelled`. | PO: deploy the revert only after `Successful` (checklist). |
| R10-06 | info | `docs/evidence/task-10.md`, "Drill 1"; `docs/runbook.md`, drill 1 | The evidence says "Terminate one instance in the EC2 console"; the runbook's main path is the CLI with `--no-should-decrement-desired-capacity`, and the console is the "Harder variant" that may lose a few requests. The backlog says console. Both are valid drills with different expected failures. Also the runbook commands omit `--region` and rely on the profile, while the evidence commands pass `--region ap-southeast-1`. `requests_per_target` carries its unit in the description, not in the name. | BA: add a line "Method: CLI or console" to drill 1 of the evidence. PO: check that the `devop2` profile has the region (checklist). |

## 7. Not checked, and why

- Anything that needs AWS: the deployment, the scaling policy and its alarms, the three drills, the instance refresh, the postmortem, the teardown. No credentials, and the tester may not call AWS. They are in the PO checklist.
- k6: not installed, and the tester may not install software. The script was checked as text and against the k6 documentation and source (2.3).
- The `Plan:` lines on the Task 9 state and in drill 3: they need a real Task 9 state or a change in `app/`. Derived (2.4).
- The dependency order of R9-01: a mock provider creates everything at once.
- The dev's mutations in `modules/compute/main.tf` and `envs/dev/main.tf`: they need edits outside `tests/`. Checked by reading (5.3).
- Whether CloudWatch bills the two target tracking alarms: the README marks it "to verify"; the PO checks Cost Explorer after the session.

## 8. Manual checks for the PO after the deployment

These follow `docs/evidence/task-10.md`, `docs/runbook.md` ("Incident drills (Task 10)") and `docs/learning/task-10.md`. Every `aws` command here only reads, except the two marked **changes AWS**. Do not paste the account ID: the ARNs of the group, the policy and the target group contain it; the `ResourceLabel`, instance IDs and the DNS name do not. Write every time in UTC.

Local checks:

- [ ] `scripts/check.ps1` (no `-Skip*`): the Summary has PASS lines for `terraform test (modules/compute)`, `terraform test (envs/dev)`, `checkov` and `node --test (app)`.
- [ ] `git status app` prints nothing before the plan.
- [ ] `k6 version` prints a version line (k6 installed with `winget install k6 --source winget`).

dev, in `envs/dev`:

- [ ] `aws sts get-caller-identity`: `Arn` ends with `user/devop2-admin`. `aws configure get region --profile devop2` prints `ap-southeast-1` (the runbook commands have no `--region`).
- [ ] Quota: `aws service-quotas get-service-quota --region ap-southeast-1 --service-code ec2 --quota-code L-1216C47A --query "Quota.Value"` is at least 8 times the vCPU count of t3.micro (`aws ec2 describe-instance-types --instance-types t3.micro --query "InstanceTypes[0].VCpuInfo.DefaultVCpus"`).
- [ ] `terraform plan -out=tfplan` prints `Plan: 39 to add, 0 to change, 0 to destroy.` from an empty state, or `Plan: 1 to add, 1 to change, 0 to destroy.` on the Task 9 state.
- [ ] In the plan: `aws_autoscaling_policy.this` with `name = "devop2-dev-app-requests-per-target"`, `policy_type = "TargetTrackingScaling"`, `predefined_metric_type = "ALBRequestCountPerTarget"`, `target_value = 60`, `disable_scale_in = false`; the group with `default_instance_warmup = 240` and `instance_refresh` `Rolling`, `min_healthy_percentage = 100`, `max_healthy_percentage = 200`, `instance_warmup = "240"`, `skip_matching = false`.
- [ ] After the deployment (**changes AWS**: `terraform apply tfplan`): `describe-policies` shows one row `devop2-dev-app-requests-per-target`, `TargetTrackingScaling`, `ALBRequestCountPerTarget`, `60.0`.
- [ ] `aws autoscaling describe-policies --auto-scaling-group-name devop2-dev-app --query "ScalingPolicies[0].TargetTrackingConfiguration.PredefinedMetricSpecification.ResourceLabel" --output text` prints `app/devop2-dev-alb/<id>/targetgroup/devop2-dev-app/<id>`, the same suffixes as the load balancer and the target group in the EC2 console.
- [ ] 2 healthy targets before the drills start. `describe-scaling-activities` shows only the 2 launches (no "unhealthy" replacement right after the first deployment, which R9-01 now prevents).

Drill 1, instance failure:

- [ ] The one-request-per-second loop runs and logs to `envs/dev/build/drill1.log`.
- [ ] Write down which method you used: the CLI (**changes AWS**: `aws autoscaling terminate-instance-in-auto-scaling-group --instance-id <id> --no-should-decrement-desired-capacity`) or the EC2 console.
- [ ] The target goes `draining` before the instance stops (CLI method); record the time.
- [ ] The activity history shows `Launching a new EC2 instance` without any manual step; the target group returns to 2 `healthy` targets. Record the times of the four events in the evidence table.
- [ ] Count of non-200 lines in the log is recorded (expected 0 with the CLI method, a few with the console method).

Drill 2, scale out and in:

- [ ] `k6 run -e BASE_URL=http://$dns -e PROFILE=scale scripts/loadtest.js` ends; the summary shows `http_req_failed` below 1% and the threshold with a check mark.
- [ ] During the run the desired capacity rises above 2 (expected peak 4, the `max_size`); the activity history shows launches caused by the policy.
- [ ] After the run the desired capacity returns to 2; the activity history shows the terminations. Record the time from the end of k6 to 2 instances.
- [ ] Screenshot of `RequestCountPerTarget` for `devop2-dev-app` during the run.

Drill 3, deploy under load:

- [ ] Start only when the group is back at 2 instances (R10-02).
- [ ] After the change in `app/package.json`: `terraform plan -out=tfplan` prints `Plan: 1 to add, 2 to change, 1 to destroy.` Stop if anything else changes.
- [ ] `k6 run -e BASE_URL=http://$dns -e PROFILE=deploy -e DURATION=20m scripts/loadtest.js` runs; then (**changes AWS**) `terraform apply tfplan`.
- [ ] `describe-instance-refreshes` shows `MinHealthyPercentage` 100, `MaxHealthyPercentage` 200, and ends `Successful`. Record the time from `InService` to `healthy` for a new instance (compare with the warmup of 240 seconds).
- [ ] The group had 4 instances at the peak of the refresh, and the old targets went `draining` only after the new ones were `healthy`.
- [ ] The k6 summary shows `http_req_failed` `0.00%`, both thresholds with a check mark, and `$LASTEXITCODE` is `0`.
- [ ] 10 requests to `http://$dns/` all show the new `version`, equal to `terraform output app_version`.
- [ ] `git restore app/package.json`; deploy the revert only after the first refresh is `Successful` (R10-05).

Postmortem:

- [ ] `docs/evidence/task-10.md` has the postmortem of drill 1 with every heading of the runbook template, a UTC timeline, the number of failed requests, the injected fault as root cause, and action items with owner and due date.

Teardown:

- [ ] `terraform destroy` in `envs/dev` prints `Destroy complete! Resources: 39 destroyed.` (if the revert of drill 3 ran, the count is the same).
- [ ] `aws ec2 describe-instances --filters "Name=tag:Project,Values=devop2" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query "Reservations[].Instances[].InstanceId" --output text` prints nothing.
- [ ] EC2 console: no `devop2-dev-alb`; VPC console: no NAT gateway in the Available state and no Elastic IP with `Project = devop2`; CloudWatch console: no alarm left whose name starts with `TargetTracking-devop2-dev-app`.
- [ ] Pull request: job `checks` green, description has `Closes #<issue of Task 10>`.
