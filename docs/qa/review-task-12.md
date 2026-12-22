# QA review: Task 12 (monitoring, alerts and cost allocation tags) and the compare step fixes

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Date | 2026-12-22 |
| Branch | `task-12-monitoring`, compared with `19bc51f` |
| Commits reviewed | `git diff 19bc51f..HEAD`: `1d3facb` (tech lead, compare step, R11-01 to R11-03), `6321a7b` (bootstrap), `9779940` (`modules/monitoring`), `7cccd35` (dev and prod roots), `14b83e4` (ADR 0008, runbook), `4a36138` (learning note). HEAD was `4a36138`; `git status --short` was empty before QA started. |
| Reviewed against | `docs/backlog/task-12.md` (Scope, Acceptance criteria); issue "Task 12" in `scripts/create-task-issues.ps1` (4 criteria); `docs/evidence/task-12.md`; `docs/qa/review-task-11.md`, section 6; `docs/conventions.md`; `docs/team.md`, section 5.2 |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked); archive provider 2.8.1 and random provider 3.9.1 (real); TFLint 0.66.0 with ruleset AWS 0.50.0; Checkov 3.4.15; Windows PowerShell 5.1. `pwsh` 7 was not run (not on the tester's command list). |

Line numbers refer to the files at `4a36138`, and to the QA test files at the QA commit.

Severity scale, as in `docs/qa/review-task-02.md`:

- **blocker**: wrong or insecure behavior, or a broken quality gate. Fix before the pull request merges or before anything is deployed.
- **major**: a requirement from the backlog, the plan or the conventions is missing or unproven. Fix before Task 12 is marked done.
- **minor**: a gap in code, tests, validation or documentation with low risk. Fix at the start of the next task.
- **info**: an observation or a question. No change required.

## Summary

- No blocker and no major finding. Three minor findings (R12-01 to R12-03) and six info findings (section 6).
- Each of the 4 issue criteria and each of the 17 backlog criteria has a passing test, a reading check or a step in the PO checklist (section 3).
- `scripts/check.ps1` exits 0 with every step PASS, including `compare envs (dev, prod)`, `terraform test` for `bootstrap`, `modules/monitoring`, `envs/dev` and `envs/prod`, and `checkov`. Checkov at the repository root: 107 passed, 0 failed, 25 skipped; no new skip.
- The key policy and the topic policy match the AWS re:Post article word for word in actions, principal and conditions; neither has a `"*"` principal. The topic policy replaces the default one, and principals of the account keep their access through IAM (2.3).
- Metric names, namespaces, dimensions and statistics of the four alarms match the CloudWatch metrics pages for Application Load Balancers and EC2. The module test compares each dimension map exactly, so a wrong dimension name or value fails it (2.4).
- Plan sizes measured with the mock provider from an empty state: bootstrap 21, dev 43, prod 45, as the learning note says (2.5).
- R11-01, R11-02 and R11-03 are fixed in `scripts/check.ps1`; the hidden-file part of R11-04 is fixed too (section 4).
- Email addresses appear only as `example.com` placeholders; `bootstrap/terraform.tfvars` holds no email. No internal decision code, no reference to `docs/plan.md` or `docs/handoff.md`, and no 12-digit number outside the tests (2.6).
- QA added 21 runs in 3 files, all passing (section 5).

## 1. Commits and files

### 1.1 Commits

From `git log --oneline` and `git diff --stat 19bc51f..HEAD` (32 files, 1898 insertions, 23 deletions):

| Commit | Message | Main files |
|---|---|---|
| `1d3facb` | ci(check): check the backend key value and every Terraform file in the env compare (task 11) | `scripts/check.ps1` |
| `6321a7b` | feat(bootstrap): add the encrypted devop2-alerts topic with its KMS key, the email subscription and switchable cost allocation tags, with tests (task 12) | `bootstrap/main.tf`, `variables.tf`, `outputs.tf`, `terraform.tfvars` (comment), `tests/alerts.tftest.hcl` and 3 updated test files |
| `9779940` | feat(monitoring): add four CloudWatch alarms that send ALARM and OK to the alert topic, with tests and README (task 12) | `modules/monitoring/*` |
| `7cccd35` | feat(envs): read the alert topic by name and add the monitoring module to dev and prod, with wiring tests (task 12) | `envs/dev/main.tf`, `outputs.tf`, the same in `envs/prod`, `envs/dev/tests/monitoring_wiring.tftest.hcl`, `envs/prod/tests/prod.tftest.hcl`, `override_data` in the other root tests |
| `14b83e4` | docs(adr): record the customer managed key for the alert topic, and add the alert steps and the new prod count to the runbook (task 12) | `docs/adr/0008-alert-topic-encryption.md`, `docs/runbook.md` |
| `4a36138` | docs(learning): explain alarms, the encrypted alert topic and cost allocation tags (task 12) | `docs/learning/task-12.md` |

### 1.2 Files

| File | How reviewed |
|---|---|
| `bootstrap/main.tf:38-148` | Line by line; key policy and topic policy against AWS documentation (2.3) |
| `bootstrap/variables.tf:42-61` | Validation of `alert_email`; `activate_cost_allocation_tags` with `nullable = false` |
| `modules/monitoring/main.tf`, `variables.tf`, `outputs.tf`, `versions.tf`, `README.md` | Against the CloudWatch metrics pages and the PutMetricAlarm API (2.4) |
| `envs/dev/main.tf:116-133`, `envs/prod/main.tf` | Wiring; identical files (compare step PASS) |
| `bootstrap/tests/alerts.tftest.hcl`, `modules/monitoring/tests/monitoring.tftest.hcl`, `envs/dev/tests/monitoring_wiring.tftest.hcl`, `envs/prod/tests/prod.tftest.hcl:245-275` | Read and run; gaps covered by QA tests (section 5) |
| `scripts/check.ps1:141-234` | Compare step, line by line (section 4) |
| `docs/adr/0008-alert-topic-encryption.md`, `docs/runbook.md` ("Alert topic and alarms (Task 12)", prod teardown count), `docs/learning/task-12.md`, `docs/evidence/task-12.md` | Claims and commands; PO checklist (section 8) |

## 2. Commands and main output

### 2.1 Quality gate

From the repository root, after the QA tests were added:

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
Repository: C:\Users\a\Downloads\New folder\devop2-aws-terraform

==> compare envs (dev, prod)

==> terraform fmt -check -recursive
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
(exit code 0)

PS> checkov --config-file .checkov.yaml
Passed checks: 107, Failed checks: 0, Skipped checks: 25
```

The tool shows only the start and the end of the long output, so QA did not count the 39 PASS lines that the tech lead reported. The script stops at the first failed step (`Stop-WithFailure`), so exit code 0 with "All checks passed." means every step passed.

Per folder (`terraform test -no-color`, after the QA tests):

```text
bootstrap            Success! 39 passed, 0 failed.   (30 before QA + 8 QA + 1 scratch run)
modules/monitoring   Success! 30 passed, 0 failed.   (18 before QA + 12 QA)
envs/prod            Success! 13 passed, 0 failed.   (12 before QA + 1 scratch run)
envs/dev, qa_task12_topic_wiring.tftest.hcl   Success! 1 passed, 0 failed.
```

The counts before QA match the learning note (bootstrap 30, monitoring 18, prod 12). The dev count of 24 was not re-counted; `terraform test (envs/dev)` passes in `check.ps1`.

### 2.2 Alarms against the metrics documentation

Sources, read 2026-12-22: [CloudWatch metrics for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-cloudwatch-metrics.html); [EC2 metric dimensions](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/viewing_metrics_with_cloudwatch.html#ec2-cloudwatch-dimensions); [PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html).

| Alarm (`modules/monitoring/main.tf`) | Code | Documentation | Result |
|---|---|---|---|
| `unhealthy_hosts` (lines 17-28) | `AWS/ApplicationELB`, `UnHealthyHostCount`, `Maximum`, `TargetGroup` + `LoadBalancer`, 60 s x 2, `notBreaching` | Dimensions `LoadBalancer, TargetGroup`; useful statistics `Average`, `Minimum`, `Maximum`; reported if there are registered targets; deregistering a target does not increase the count | Match. `Maximum` reports a target that any load balancer node sees as unhealthy; AWS recommends `Minimum` for "all nodes", `Maximum` or `Average` for early warning |
| `target_5xx` (lines 29-40) | `HTTPCode_Target_5XX_Count`, `Sum`, `TargetGroup` + `LoadBalancer`, 60 s x 1, `notBreaching` | Dimensions include `TargetGroup, LoadBalancer`; most useful statistic `Sum`; reported if there are registered targets | Match (see R12-05 on the wording of the reporting criteria) |
| `elb_5xx` (lines 41-52) | `HTTPCode_ELB_5XX_Count`, `Sum`, `LoadBalancer`, 60 s x 1, `notBreaching` | Dimensions `LoadBalancer` or `AvailabilityZone, LoadBalancer`; reported when there is a nonzero value; `Sum` | Match |
| `cpu_high` (lines 53-65) | `AWS/EC2`, `CPUUtilization`, `Average`, `AutoScalingGroupName`, 300 s x 2, `missing` | `AutoScalingGroupName` is available with detailed or basic monitoring | Match |
| All (lines 69-89) | `alarm_actions` and `ok_actions` = `[var.alarm_topic_arn]`, `actions_enabled = true`, no `insufficient_data_actions` | OKActions run "when this alarm transitions to an OK state from any other state" | Match; see R12-02 for the OK emails after each deployment |
| Periods | ALB 60 s, multiple of 60; CPU at least 300 s, multiple of 60 | Valid periods are 10, 20, 30 and any multiple of 60; period x evaluation periods at most 86,400 s when the period is under 1 hour | Partly validated; see R12-03 |

The `LoadBalancer` dimension is `app/<name>/<id>` and the `TargetGroup` dimension is `targetgroup/<name>/<id>` (same page), which the input validations at `modules/monitoring/variables.tf:21-39` enforce.

Does the test catch a wrong dimension? Yes. Run `dimensions_use_the_inputs` (`modules/monitoring/tests/monitoring.tftest.hcl:68`) compares each dimension map with `tomap({...})` exactly, so a wrong key (for example `TargetGroupArn`), a missing key, an extra `AvailabilityZone` key or swapped values all fail. The root tests read the values by key (`monitoring_wiring.tftest.hcl:117`, `:157`; `prod.tftest.hcl:245`), so a renamed key fails there with an "invalid index" error.

### 2.3 Key policy and topic policy

Sources, read 2026-12-22: [AWS re:Post, How do I configure a CloudWatch alarm with an encrypted SNS topic?](https://repost.aws/knowledge-center/cloudwatch-configure-alarm-sns); [AWS KMS, Default key policy](https://docs.aws.amazon.com/kms/latest/developerguide/key-policy-default.html); [IAM, Policy evaluation for requests within a single account](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_evaluation-logic_policy-eval-basics.html); [SNS server-side encryption](https://docs.aws.amazon.com/sns/latest/dg/sns-server-side-encryption.html).

| Statement | Code (`bootstrap/main.tf`) | Documentation | Result |
|---|---|---|---|
| Key, account | Lines 80-88: `Principal = { AWS = "arn:<partition>:iam::<account>:root" }`, `kms:*`, `Resource = "*"` | Same as the "Enable IAM User Permissions" statement of the default key policy; it lets IAM policies of the account grant access and keeps the key manageable | Match |
| Key, CloudWatch | Lines 89-96: `Service = "cloudwatch.amazonaws.com"`, `kms:Decrypt`, `kms:GenerateDataKey*`, `Resource = "*"`, condition `StringEquals aws:SourceAccount` and `ArnLike aws:SourceArn arn:<partition>:cloudwatch:<region>:<account>:alarm:*` (lines 59-64) | The re:Post statement `Allow_CloudWatch_for_CMK` has the same actions and principal, and its optional condition uses exactly these two keys with `arn:aws:cloudwatch:<region>:<account>:alarm:*` | Match; the conditions are the ones AWS documents for CloudWatch alarms |
| Topic, CloudWatch | Lines 114-126: `Service = "cloudwatch.amazonaws.com"`, `sns:Publish`, `Resource` = the topic ARN, same condition | The re:Post statement `Allow_Publish_Alarms` is the same | Match |
| Wildcard principal | No statement has `"*"` as principal or `Principal.AWS = "*"`; no `NotPrincipal`, `NotAction` or `NotResource` | | Pass; QA run `qa_no_wildcard_principal_in_key_or_topic_policy` |
| Key type | Defaults (symmetric encryption key) | "Amazon SNS only supports symmetric encryption KMS keys" | Pass; QA run `qa_alerts_key_is_a_symmetric_encryption_key` |

Does the new topic policy lock out the account that manages the topic? No. The re:Post article adds its statement to the existing policy; the code replaces the default policy (which lets every principal of the owner account act on the topic through `AWS:SourceOwner`) with the CloudWatch statement only. For a request within one account, AWS allows it when either the identity-based policy or the resource-based policy allows it (IAM page above). `devop2-admin` and the future CI roles keep their access through IAM: `PowerUserAccess` and `ReadOnlyAccess` include SNS actions. The KMS key is the exception to that rule, and the account statement of the key policy covers it. The consequence is that other AWS services (for example EventBridge or AWS Budgets) cannot publish to the topic without a new statement (R12-07). Clicking the confirmation link is not governed by the topic policy.

Are the conditions valid for CloudWatch alarms? Yes: the re:Post article uses `aws:SourceAccount` and `aws:SourceArn` in both the key policy and the topic policy, with the alarm ARN pattern. Whether CloudWatch really passes the source context to KMS is proven only by the drill (the alarm history must show `Successfully executed action arn:aws:sns:...`); ADR 0008, "Consequences", says the same.

The existing tests compare literal strings with one mocked account and Region, so a hard-coded account ID or Region in `main.tf` would pass them. QA run `qa_policies_follow_the_account_and_region_of_the_provider` overrides the data sources with account `111122223333` and Region `us-west-2` and checks that both policies follow them.

### 2.4 Root wiring

`envs/dev/main.tf:119-121` reads `data "aws_sns_topic" "alerts"` with the name `devop2-alerts`, the value of `output.alerts_topic_name` in bootstrap (run `alerts_key_topic_and_subscription`). `envs/dev/main.tf:125-133` passes `local.name_prefix`, the topic ARN, both ARN suffixes of `module.alb` and `module.compute.asg_name`. The other root tests use the same topic ARN, so QA run `qa_alarms_notify_the_topic_found_by_name` uses another ARN, which catches an ARN written into `main.tf`.

### 2.5 Plan sizes (mock provider)

A scratch test file with one `command = plan` run in each root, run with `terraform test -no-color -verbose "-filter=tests\tmp_qa_plan_count.tftest.hcl"` and the output written to an ignored folder:

```text
bootstrap   Plan: 21 to add, 0 to change, 0 to destroy.
envs/dev    Plan: 43 to add, 0 to change, 0 to destroy.
envs/prod   Plan: 45 to add, 0 to change, 0 to destroy.
```

These match `docs/learning/task-12.md`, step 1, and the runbook ("Tear down prod (Task 11)", step 4: `45 to destroy`). The bootstrap plan has the 4 new resources (`aws_kms_key.alerts`, `aws_kms_alias.alerts`, `aws_sns_topic.alerts`, `aws_sns_topic_subscription.alert_email`) and no `aws_ce_cost_allocation_tag`; its outputs include `alerts_topic_name = "devop2-alerts"`. The dev plan lists `alarm_names` with the four `devop2-dev-` names. The bootstrap count `4 to add` for a state from Task 7 and the dev teardown count `43 destroyed` are derived (21 - 17, and 43), and consistent. Run `cost_allocation_tags_are_active_when_switched_on` shows the 2 resources of the `2 to add` plan.

### 2.6 Secrets, account IDs and internal references

| Check | Command | Result |
|---|---|---|
| Email addresses | `git diff 19bc51f..HEAD --stat "-G[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z]+"`, then `-U0` on the non-test files | Only `budget@example.com`, `alerts@example.com` (tests), `name@example.com` (error message, `bootstrap/variables.tf:52`) and `you@example.com` (runbook). `bootstrap/terraform.tfvars` has no email; `alert_email` is `sensitive` and has no default |
| 12-digit numbers outside tests | `git diff 19bc51f..HEAD -U0 "-G[0-9]{12}" -- . ":(exclude)*.tftest.hcl"` | None. The tests use `123456789012` and `111122223333`, the example account IDs of the AWS documentation |
| Internal decision codes and local-only files | `git diff 19bc51f..HEAD --stat "-G(D-[0-9]\|plan\.md\|handoff\.md\|[Dd]ecision [0-9])"` | None. Reading `docs/learning/task-12.md` fully: no decision code; one reference to the tech lead's assignment (R12-08) |
| ASCII in code and script | `git diff 19bc51f..HEAD --stat "-G[^ -~]" -- scripts/check.ps1 bootstrap modules envs` | No added line with a non-ASCII character |

## 3. Acceptance criteria and their checks

### 3.1 Issue "Task 12" in `scripts/create-task-issues.ps1`

| Criterion | Check |
|---|---|
| Four CloudWatch alarms: unhealthy hosts, target 5XX, ELB 5XX, CPU | `modules/monitoring/tests/monitoring.tftest.hcl`, run `four_alarms_on_the_right_metrics` (line 18); root runs `dev_alarms_names_and_topic` (`envs/dev/tests/monitoring_wiring.tftest.hcl:86`) and `prod_alarms` (`envs/prod/tests/prod.tftest.hcl:245`); PO checklist (`describe-alarms`) |
| Alarms send ALARM and OK to the SNS topic devop2-alerts | Run `every_alarm_notifies_the_topic_on_alarm_and_ok` (line 102); QA runs `qa_actions_follow_another_topic` and `qa_alarms_notify_the_topic_found_by_name`; PO checklist (console, Actions tab) |
| Stopping the app on one instance sends an alarm email, then an OK email | PO checklist (drill); see R12-01 and R12-02 |
| Cost allocation tags Project and Environment are activated | Run `cost_allocation_tags_are_active_when_switched_on` (`bootstrap/tests/alerts.tftest.hcl:164`); PO checklist (Billing console) |

### 3.2 Backlog `docs/backlog/task-12.md`

| # | Criterion | Check | Result |
|---|---|---|---|
| 1 | Exactly four alarms on the four metrics, namespaces and statistics | `monitoring.tftest.hcl`, run `four_alarms_on_the_right_metrics` (line 18; asserts at lines 21, 26, 31, 40, 49, 58); QA run `qa_alarms_use_a_single_metric_and_a_plain_statistic` | Pass |
| 2 | Dimensions use the three inputs | Run `dimensions_use_the_inputs` (line 68, exact maps); run `custom_thresholds_reach_the_alarms` (other `asg_name`); root run `dev_alarms_follow_other_suffixes` (`monitoring_wiring.tftest.hcl:157`) | Pass |
| 3 | `alarm_actions` and `ok_actions` equal `[alarm_topic_arn]` | Run `every_alarm_notifies_the_topic_on_alarm_and_ok` (line 105); QA run `qa_actions_follow_another_topic` | Pass |
| 4 | Three count alarms `notBreaching`; names start with `name_prefix` | Run `names_thresholds_and_missing_data` (line 132; names line 135, `notBreaching` line 152); run `custom_thresholds_reach_the_alarms` (`devop2-prod-cpu-high`) | Pass |
| 5 | Topic `devop2-alerts` uses the alerts key; rotation on; deletion window 7 | `bootstrap/tests/alerts.tftest.hcl`, run `alerts_key_topic_and_subscription` (line 50; asserts at lines 53, 58, 68, 73) | Pass |
| 6 | Key policy statement for `cloudwatch.amazonaws.com` with `kms:Decrypt` and `kms:GenerateDataKey*` | Run `key_policy_lets_the_account_manage_and_cloudwatch_use_the_key` (line 95; assert at line 109); QA runs `qa_policies_follow_the_account_and_region_of_the_provider`, `qa_no_wildcard_principal_in_key_or_topic_policy` | Pass |
| 7 | Subscription uses `email` and `alert_email` | Run `alerts_key_topic_and_subscription` (asserts at lines 78, 83); QA run `qa_accepts_alert_email_with_plus_and_subdomain` | Pass |
| 8 | No tag with `false`; `Project` and `Environment` `Active` with `true` | Runs `cost_allocation_tags_are_off_by_default` (line 150) and `cost_allocation_tags_are_active_when_switched_on` (line 164); QA run `qa_null_cost_allocation_switch_means_off` | Pass |
| 9 | dev and prod alarm names start with `devop2-dev-` and `devop2-prod-` (topic from `override_data`) | `monitoring_wiring.tftest.hcl`, runs `dev_alarms_names_and_topic` (line 86) and `root_passes_its_names_to_monitoring_module` (line 138); `prod.tftest.hcl`, run `prod_alarms` (line 245) | Pass |
| 10 | Console shows both actions on each alarm | PO checklist | PO |
| 11 | Subscription Confirmed | PO checklist | PO |
| 12 | Drill: ALARM email, then OK email, both times in the evidence | PO checklist | PO; R12-01, R12-02 |
| 13 | Tags Active in the Billing console | PO checklist | PO |
| 14 | Cost Explorer grouped by `Environment` | PO checklist | PO |
| 15 | ADR 0008 records the decision and the alternatives | `docs/adr/0008-alert-topic-encryption.md`: Status Accepted; Decision; 3 alternatives (`aws/sns`, no encryption, one key per environment) | Pass |
| 16 | Checkov reports no failed check; new skips documented | 2.1: 107 passed, 0 failed, 25 skipped; the skipped count did not change since Task 11 (25) | Pass |
| 17 | Teardown of `envs/dev`; `bootstrap/` stays | PO checklist | PO |

## 4. Compare step fixes (`scripts/check.ps1:141-234`)

| ID | Fix | Check (by reading; PASS in 2.1) | Result |
|---|---|---|---|
| R11-01 | `Get-BackendKey` (lines 164-177) returns the value of the first `key = "..."` line of `terraform.tf`; lines 209-217 require `<folder name>/terraform.tfstate` for each root, compared with `-cne` | `dev/terraform.tfstate` in prod, a missing key line, a key moved to `backend.hcl`, or `Prod/terraform.tfstate` all give a problem line. `Split-Path -Leaf` of `envs\dev` is `dev` | Fixed |
| R11-02 | `Get-RootFileName` (lines 154-162) lists names that end with `.tf` or `.tf.json` | A prod-only `extra.tf.json` or `x_override.tf.json` is reported as "exists only in envs/prod" | Fixed |
| R11-03 | Names compared with `-cnotcontains` (lines 189, 194, 199) and `-ceq` (line 202) | `Main.tf` against `main.tf` gives two "exists only" lines instead of a `FileNotFoundException`, on Windows and Linux | Fixed |
| R11-04 (hidden files) | `Get-ChildItem -Force` (line 158) | A file with the Windows Hidden attribute is listed | Fixed. The lock files are still not compared (optional part of R11-04, still open as info) |

QA could not run a failing case: the tester may not edit `.tf` files outside `tests/`, and the step reads the real `envs/dev` and `envs/prod` folders. `String.EndsWith` is case-sensitive, like Terraform's own file suffix check, so `main.TF` is ignored by both. One gap remains by reading (R12-09). Get-TerraformDirectory (line 131) still finds roots by `.tf` only; that does not affect the compare.

## 5. QA tests

| File | Runs | Covers |
|---|---|---|
| `bootstrap/tests/qa_task12_alerts.tftest.hcl` | 8 | Policies follow another account and Region (no hard-coded account ID or Region); no `"*"` principal and no `Not*` elements in either policy; only the service statement has a condition; the topic policy names the topic itself (apply, mock); the key is a symmetric encryption key and enabled; `activate_cost_allocation_tags = null` means off; `team+alerts@mail.example.co.uk` accepted; two `@` and a leading space rejected |
| `modules/monitoring/tests/qa_task12_edge_cases.tftest.hcl` | 12 | One metric per alarm, no metric query or percentile; no `AvailabilityZone` dimension; distinct names; `datapoints_to_alarm` unset; boundaries 100 percent, 300 s and 60 s accepted; another topic reaches both action lists; rejected: SQS ARN, `.fifo` topic, short account ID, `net/...` suffix, full target group ARN, prefix ending with `-`, CPU period 330, ALB period 30, negative and fractional thresholds and periods |
| `envs/dev/tests/qa_task12_topic_wiring.tftest.hcl` | 1 | The alarms notify the ARN of the data source, not a fixed ARN; four alarms and four output names |

All 21 runs pass on the current code; none needed a code change.

## 6. Findings

No blocker or major finding.

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R12-01 | minor | `docs/learning/task-12.md:128-132`; `modules/monitoring/main.tf:17-28`; `docs/evidence/task-12.md`, "Alarm drill" | The drill expects an ALARM email of `unhealthy-hosts` 2 to 3 minutes after `systemctl stop app`. The alarm needs 2 periods of 60 seconds in a row with an unhealthy target. The group uses the ELB health check and replaces the instance; once the target is deregistered it no longer counts in `UnHealthyHostCount` (ALB metrics page). If the group deregisters the target soon after it turns unhealthy, the unhealthy window may cover only one period and no ALARM email is sent. Not verified: it depends on how fast the group acts. | Tech lead: add a fallback to the learning note and the evidence. If no ALARM email arrives within 5 minutes, read the alarm History and `aws autoscaling describe-scaling-activities` (read-only) and record what happened; then repeat with the replacement suspended for the drill (`ReplaceUnhealthy`, a change on AWS that the PO runs and resumes afterwards), or decide that the record of the first try is enough evidence. |
| R12-02 | minor | `docs/learning/task-12.md:96`, `:173`; `docs/runbook.md`, "Check the alarms of an environment"; `docs/evidence/task-12.md` | OK actions run on every transition into OK "from any other state" (PutMetricAlarm, `OKActions`), including INSUFFICIENT_DATA. After every deployment of dev or prod, up to four OK emails arrive (three within minutes, the CPU alarm after about 10 minutes). The notes do not say so, and the PO could take the first OK email of `unhealthy-hosts` for the OK of the drill. | Tech lead: say in the learning note, the runbook and the evidence that OK emails follow each deployment, and that the drill starts only after `unhealthy-hosts` is OK; the drill's OK email must come after its ALARM email. |
| R12-03 | minor | `modules/monitoring/variables.tf:62-71`, `:95-104`, `:106-117`, `:130-152` | No validation keeps `period x evaluation_periods` within the PutMetricAlarm limit: at most 86,400 seconds when the period is under 3,600 seconds, and at most 604,800 seconds in total. `cpu_period_seconds = 300` with `cpu_evaluation_periods = 300` passes the plan and fails only during the deployment. The roots use the defaults (windows of 60 to 600 seconds), so nothing is wrong today. | Dev: add a validation or a precondition on `aws_cloudwatch_metric_alarm.this` for the window of each alarm, with a test. |
| R12-04 | info | `docs/runbook.md`, "Remove the key" | The console way (Schedule key deletion) leaves `aws_kms_key.alerts` and the topic in the bootstrap state and code. How provider 6.75.0 reads a key that is pending deletion was not checked; the next bootstrap plan may show the key as changed or gone. | Tech lead: say that the console way must be followed by removing the alert resources from `bootstrap/main.tf`, or keep the code way only. |
| R12-05 | info | `modules/monitoring/README.md:19`; `docs/learning/task-12.md:175` | Both say that the 5XX counts are reported only when they are not zero. The ALB page says so for `HTTPCode_ELB_5XX_Count`; for `HTTPCode_Target_5XX_Count` it says "Reported if there are registered targets". `notBreaching` is right for both, because a minute without 5XX responses has no data point that breaches. | Optional wording fix. |
| R12-06 | info | `docs/runbook.md`, "Confirm the email subscription" | Provider documentation of `aws_sns_topic_subscription` (v6.75.0): Terraform cannot delete an email subscription that is still pending confirmation; it removes it from the state and the subscription stays in AWS. A change of `TF_VAR_alert_email` before the confirmation leaves the old pending subscription behind. The provider also exports `pending_confirmation`. | Optional: add this to the runbook, where it says "to verify". |
| R12-07 | info | `bootstrap/main.tf:110-126`; ADR 0008, "Decision" | The topic policy replaces the default policy. Principals of the account keep access through IAM (2.3), but any other AWS service that should publish to `devop2-alerts` later needs its own statement. | None now; ADR 0008 could name this consequence. |
| R12-08 | info | `docs/learning/task-12.md:185` | "Lời giao việc nói `count`" refers to the tech lead's assignment, which a reader of the public repository cannot see. It is not a decision code. | Optional: state the reason without the reference. |
| R12-09 | info | `scripts/check.ps1:148-150`, `:171-175` | `Get-RootFileText` drops every `key =` line of `terraform.tf`, and `Get-BackendKey` checks only the first one. A second block with a `key` argument in `terraform.tf` (for example an `aws_s3_object`) would escape the compare. `terraform.tf` holds only the `terraform` block today. | Optional: drop only the key line inside the `backend "s3"` block, or require exactly one key line. |

## 7. Not checked, and why

- Anything that needs AWS: the real plans with data sources, the deployments, the confirmation email, the drill, the Billing console, Cost Explorer, the teardown. No credentials, and the tester may not call AWS. They are in the PO checklist.
- Whether CloudWatch passes `aws:SourceAccount` and `aws:SourceArn` to KMS for an encrypted topic: documented by the re:Post article, proven only by the alarm history in the drill.
- How fast the group replaces an instance that fails the ELB health check (R12-01).
- The compare step with a failing input, and on `pwsh` 7 on Linux: the tester may not edit `envs/*` files outside `tests/`, and `pwsh` is not on the command list.
- Mutations of `modules/monitoring/main.tf` and `bootstrap/main.tf`: the tester may not edit them. The dev's mutations are listed in the learning note ("Thử phá"); the exact map compares in 2.2 make dimension mutations fail by construction.
- The 39 PASS lines of the summary (2.1).

Scratch files left by QA (the tester cannot delete files; please delete them, because the three test files are not ignored by Git and `terraform test` runs them):

- `bootstrap/tests/tmp_qa_plan_count.tftest.hcl`
- `bootstrap/.terraform/tmp-qa-plan-count.txt`
- `envs/dev/tests/tmp_qa_plan_count.tftest.hcl`
- `envs/dev/build/tmp-qa-plan-count.txt`
- `envs/prod/tests/tmp_qa_plan_count.tftest.hcl`
- `envs/prod/build/tmp-qa-plan-count.txt`

## 8. Manual checks for the PO after the deployment

These follow `docs/evidence/task-12.md`, `docs/learning/task-12.md` and `docs/runbook.md` ("Alert topic and alarms (Task 12)"). Every `aws` command here only reads, except the steps marked **changes AWS**. Do not paste the account ID or the email address: the ARNs of the topic, the key, the subscription and the alarms contain the account ID, and the AWS Notifications emails contain both.

Local checks:

- [ ] `scripts/check.ps1` (no `-Skip*`): the Summary has PASS for `compare envs (dev, prod)`, `terraform test (bootstrap)`, `terraform test (modules/monitoring)`, `terraform test (envs/dev)`, `terraform test (envs/prod)` and `checkov`.
- [ ] `git status` lists no `tmp_qa_*` file and `git status app` prints nothing.
- [ ] `aws sts get-caller-identity`: `Arn` ends with `user/devop2-admin`.

Bootstrap:

- [ ] `$env:TF_VAR_budget_email` and `$env:TF_VAR_alert_email` set in this terminal only; `bootstrap/terraform.tfvars` has no email.
- [ ] `terraform plan -out=tfplan` prints `Plan: 4 to add, 0 to change, 0 to destroy.` (state from Task 7) or `Plan: 21 to add, 0 to change, 0 to destroy.` (empty state). The plan shows `aws_kms_key.alerts` with `enable_key_rotation = true`, `deletion_window_in_days = 7` and the two statements `AccountManagesTheKey` and `CloudWatchAlarmsUseTheKey`; `aws_sns_topic.alerts` with `name = "devop2-alerts"` and a policy with `CloudWatchAlarmsPublish`; the subscription with `protocol = "email"`; no `aws_ce_cost_allocation_tag`.
- [ ] **changes AWS**: `terraform apply tfplan` prints `Apply complete!` with the same number added.
- [ ] KMS console, **Customer managed keys**: `alias/devop2-alerts`, Enabled, symmetric, **Key rotation** on. Read-only: `aws kms get-key-rotation-status --key-id alias/devop2-alerts --region ap-southeast-1` prints `"KeyRotationEnabled": true`.
- [ ] SNS console, `devop2-alerts`, **Encryption**: the key `alias/devop2-alerts`; **Access policy**: one statement for `cloudwatch.amazonaws.com` with `sns:Publish` and the two conditions, no `"*"` principal.

Email subscription:

- [ ] Click **Confirm subscription** in the email "AWS Notification - Subscription Confirmation".
- [ ] `aws sns list-subscriptions --region ap-southeast-1 --query "Subscriptions[?Protocol=='email'].[Protocol,contains(SubscriptionArn, 'PendingConfirmation')]" --output table`: the second column is `False`. The SNS console shows the subscription as Confirmed.

dev:

- [ ] `terraform plan -out=tfplan` in `envs/dev` prints `Plan: 43 to add, 0 to change, 0 to destroy.` from an empty state, with four `module.monitoring.aws_cloudwatch_metric_alarm.this[...]` and `alarm_names` with four `devop2-dev-` names. Any other number: stop and send the plan to the team.
- [ ] **changes AWS**: `terraform apply tfplan`; wait for 2 healthy targets.
- [ ] `aws cloudwatch describe-alarms --region ap-southeast-1 --alarm-name-prefix devop2-dev- --query "MetricAlarms[].[AlarmName,MetricName,StateValue,length(AlarmActions),length(OKActions)]" --output table`: four rows on `UnHealthyHostCount`, `HTTPCode_Target_5XX_Count`, `HTTPCode_ELB_5XX_Count` and `CPUUtilization`, each with 1 and 1.
- [ ] CloudWatch console, each alarm, **Actions**: one action "In alarm" and one "OK", both to `devop2-alerts`. **Details**: dimensions `LoadBalancer = app/devop2-dev-alb/...` (and `TargetGroup = targetgroup/devop2-dev-app/...` for the two target group alarms), `AutoScalingGroupName = devop2-dev-app` for the CPU alarm.
- [ ] Expect up to four OK emails in the first 10 minutes, one per alarm leaving INSUFFICIENT_DATA (R12-02). Write down their times; they are not the drill.
- [ ] After about 10 minutes every alarm is `OK`.

Alarm drill (start only when `devop2-dev-unhealthy-hosts` is `OK`):

- [ ] Start the `curl.exe` loop of the learning note, step 3, in a second terminal.
- [ ] Session Manager on one instance: `sudo systemctl stop app`; `systemctl status app --no-pager` shows `inactive (dead)`. Write down the time and the instance ID.
- [ ] The target of that instance turns `unhealthy` in the target group (about 20 seconds).
- [ ] The ALARM email of `devop2-dev-unhealthy-hosts` arrives (expected 2 to 3 minutes). If none arrives within 5 minutes, see R12-01: read the alarm **History** and `aws autoscaling describe-scaling-activities --auto-scaling-group-name devop2-dev-app --region ap-southeast-1 --max-items 5`, record both, and send them to the team before you repeat.
- [ ] The group replaces the instance, or the target becomes healthy again; the OK email of the same alarm arrives after its ALARM email.
- [ ] Alarm **History** shows the change to ALARM, the change to OK and `Successfully executed action arn:aws:sns:...` for both. An error that mentions the encryption key means the key policy does not let CloudWatch use the key (ADR 0008).
- [ ] The time table of the evidence is filled in, and screenshots of both emails have the address and the account ID cut out.
- [ ] Stop the `curl.exe` loop.

Cost allocation tags (about 24 hours after the first deployment with the tags):

- [ ] **changes AWS**: in `bootstrap/`, `terraform plan -var="activate_cost_allocation_tags=true" -out=tfplan` prints `Plan: 2 to add, 0 to change, 0 to destroy.` (`aws_ce_cost_allocation_tag.this["Environment"]` and `["Project"]`), then `terraform apply tfplan`. Or the console way of the runbook, with the switch left `false`; use one way only.
- [ ] Billing console, **Cost allocation tags**: `Project` and `Environment` are Active.
- [ ] Every later bootstrap plan uses the same `-var`, or `bootstrap/terraform.tfvars` sets `activate_cost_allocation_tags = true`; otherwise the plan removes the two resources.
- [ ] Cost Explorer, **Group by** tag `Environment`: screenshot with the account ID cut out. Data may appear only for days after the activation.

Teardown at the end of the session:

- [ ] **changes AWS**: the teardown command in `envs/dev` shows `Plan: 0 to add, 0 to change, 43 to destroy.` and ends with `Resources: 43 destroyed.`
- [ ] CloudWatch console: no alarm whose name starts with `devop2-dev-`.
- [ ] No `devop2-dev-alb`; no NAT gateway of dev in the Available state.
- [ ] SNS console: `devop2-alerts` and its confirmed subscription still exist; the KMS key stays (1 USD per month, ADR 0008).
- [ ] If prod was built in this session: plan `45 to add`, teardown `45 to destroy`, as in the runbook.

Pull request:

- [ ] Job `checks` green; the description has `Closes #<issue of Task 12>`.
