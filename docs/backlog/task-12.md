# Task 12: Monitoring, alerts and cost allocation tags

Milestone: M4 Environments and operations

## User story

As a DevOps engineer, I want CloudWatch alarms on the load balancer, the target group and the instances that email the team through an encrypted SNS topic, and cost allocation tags that group the bill by project and environment, so that the team learns about an outage before customers do and can explain every line of the bill.

## Business problem

- Problem 9: customers report outages before the team knows. Four alarms watch the healthy targets (fewer than the minimum of the group), 5XX errors from the targets, 5XX errors from the load balancer and CPU. Each alarm emails the team when it goes into ALARM and again when it returns to OK.
- Problem 10: the bill grows without explanation. The tags `Project` and `Environment` become cost allocation tags, so Cost Explorer can group the cost by project and by environment.

## Scope

The owner chose to encrypt the topic with a customer managed KMS key in bootstrap (1 USD per month), instead of leaving it unencrypted with a Checkov skip.

- `bootstrap/`:
  - `aws_kms_key.alerts`: key rotation on, deletion window 7 days, and a key policy written with `jsonencode()`. Argument names to verify with `terraform providers schema -json` (expected: `enable_key_rotation`, `deletion_window_in_days`, `policy`). The key policy has:
    - A statement that gives the account full control of the key, with the account ID from `data "aws_caller_identity"`, so no account ID is written in the code.
    - A statement that allows the service principal `cloudwatch.amazonaws.com` to use the key for the topic: `kms:Decrypt` and `kms:GenerateDataKey*`. CloudWatch can publish to an encrypted topic only when the key is a customer managed key whose policy allows CloudWatch; the AWS managed key `aws/sns` does not work ([AWS re:Post](https://repost.aws/knowledge-center/cloudwatch-configure-alarm-sns)). The exact action list and any condition (for example `aws:SourceAccount`): to verify on that page and in the SNS encryption documentation.
  - `aws_kms_alias.alerts`: `alias/devop2-alerts` (assumption: this name).
  - `aws_sns_topic.alerts`: name `devop2-alerts`, encrypted with the key (argument name to verify; expected `kms_master_key_id`). Whether the topic also needs a topic policy that allows `cloudwatch.amazonaws.com` to publish: to verify in the CloudWatch documentation on alarm actions. If it does, the policy is written with `jsonencode()`.
  - `aws_sns_topic_subscription.alert_email`: protocol `email`, endpoint `var.alert_email`.
  - New variable `alert_email` (string), set only through `TF_VAR_alert_email`, like `budget_email`. It is never written to `terraform.tfvars` or to the evidence (`docs/conventions.md`, "Terraform rules").
  - New variable `activate_cost_allocation_tags` (bool, default `false`). When `true`, one `aws_ce_cost_allocation_tag` per tag key `Project` and `Environment`, with status `Active` (argument names to verify; expected `tag_key` and `status`). The resource uses `for_each` over the two keys when the switch is on and an empty set when it is off. AWS lists a user-defined tag for activation only after it has seen resources with that tag, about 24 hours after the first apply that uses it ([AWS docs](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/activating-tags.html); wait time to verify). Whether the resource needs a provider in `us-east-1`: to verify in the provider documentation of `aws_ce_cost_allocation_tag`, v6.75.0.
  - Output `alerts_topic_name`. The environments find the topic by this name, because its ARN contains the account ID and must not be written in `terraform.tfvars`.
- Module `modules/monitoring`:
  - Inputs: `name_prefix`; `alarm_topic_arn`; `alb_arn_suffix` and `target_group_arn_suffix` (outputs of Task 06); `asg_name` (output of Task 09); `min_healthy_hosts` (required, a whole number of at least 1; the roots pass `asg_min_size`); thresholds and periods with their unit in the name. Defaults in the code (`modules/monitoring/variables.tf`): fewer than `min_healthy_hosts` healthy targets for 2 periods of 60 seconds (`low_healthy_hosts_evaluation_periods`, `alb_period_seconds`); at least 5 target 5XX responses in one period of 60 seconds; at least 5 load balancer 5XX responses in one period of 60 seconds; average CPU at least 80 percent for 2 periods of 300 seconds, because basic monitoring sends EC2 metrics every 5 minutes (Task 09 turns detailed monitoring off).
  - Four `aws_cloudwatch_metric_alarm` resources, named `<name_prefix>-<alarm>`:
    - `low_healthy_hosts` (`<name_prefix>-low-healthy-hosts`): namespace `AWS/ApplicationELB`, metric `HealthyHostCount`, statistic `Maximum`, dimensions `TargetGroup` and `LoadBalancer`, comparison `LessThanThreshold` with the threshold `min_healthy_hosts`. `Maximum` below the minimum means that every load balancer node sees too few healthy targets. This alarm replaced the first design, an alarm on `UnHealthyHostCount` (at least 1 unhealthy target): the group registers each new instance in the target group while it still boots, so the unhealthy count rises on every normal launch (the first deployment, every release, every scale out), and the email of a real failure would be hard to tell from deploy noise. A rolling instance refresh at 100 to 200 percent and a scale out keep the healthy count at or above the minimum (`modules/monitoring/README.md`, "Why the healthy count, and not the unhealthy count").
    - `target_5xx`: namespace `AWS/ApplicationELB`, metric `HTTPCode_Target_5XX_Count`, statistic `Sum`, dimensions `TargetGroup` and `LoadBalancer`.
    - `elb_5xx`: namespace `AWS/ApplicationELB`, metric `HTTPCode_ELB_5XX_Count`, statistic `Sum`, dimension `LoadBalancer`.
    - `cpu_high`: namespace `AWS/EC2`, metric `CPUUtilization`, statistic `Average`, dimension `AutoScalingGroupName`.
    - The dimension values are the ARN suffixes and the group name. Metric and dimension names to verify in the CloudWatch metrics documentation for Application Load Balancers and EC2.
    - Every alarm has `alarm_actions` and `ok_actions` set to the topic ARN, so it sends both ALARM and OK.
    - `treat_missing_data = "notBreaching"` for the two 5XX alarms, because a minute without 5XX responses has no data point that breaches the threshold. `treat_missing_data = "missing"` for `low_healthy_hosts`, because `HealthyHostCount` is reported only while targets are registered, and for `cpu_high`, because no data means no running instance; an alarm without data goes to INSUFFICIENT_DATA, which notifies nobody (`modules/monitoring/README.md`, "Alarms").
  - Outputs: `alarm_names` (map from the four keys above to the alarm names) and `alarms` (namespace, metric, dimensions, comparison operator, threshold, `treat_missing_data` and actions of each alarm, for the root tests).
  - Module README: purpose, inputs, outputs, example, and what each alarm means for the engineer on call.
- Roots `envs/dev` and `envs/prod` (same files, Task 11):
  - `data "aws_sns_topic" "alerts"` with the name `devop2-alerts`. The ARN contains the account ID, so it is found by name and not written in `terraform.tfvars`.
  - `module "monitoring"` with `local.name_prefix`, the topic ARN, the two ARN suffixes from `module.alb`, the group name from `module.compute` and `min_healthy_hosts = var.asg_min_size` (`envs/dev/main.tf`, module `monitoring`).
  - Tests replace the topic with `override_data`.
- ADR 0008, encryption of the alert topic. Decision: a customer managed key with rotation. Alternatives considered: the AWS managed key `aws/sns` (does not work with CloudWatch alarms); no encryption with a Checkov skip (rejected: the owner chose the key). Consequence: 1 USD per month while the key exists, and a 7-day waiting period if it is ever deleted.
- Checkov: the topic is encrypted, so the SNS encryption check passes; key rotation passes. Handle every failed check as in Task 06. If a check reports the `"Resource": "*"` that every key policy uses, check the definition of the check first; a skip needs an inline reason and a row in ADR 0007.
- Learning note: metrics, alarms, periods and evaluation periods; the states OK, ALARM and INSUFFICIENT_DATA; `treat_missing_data`; why CloudWatch needs a customer managed key for an encrypted topic; key policy versus IAM policy; why an email subscription must be confirmed by hand; cost allocation tags and the 24-hour wait.

## Out of scope

- Dashboards, log groups, the CloudWatch agent and app logs.
- Other notification channels (chat, paging).
- Composite alarms and anomaly detection.
- The alarms as triggers for the instance refresh rollback (`auto_rollback`, `alarm_specification`), a possible extension of Task 10.
- AWS Cost Anomaly Detection.

## Acceptance criteria

- [ ] Four CloudWatch alarms: low-healthy-hosts (fewer healthy targets than the group minimum), target 5XX, ELB 5XX, CPU. `terraform test` in `modules/monitoring` (mock provider): there are exactly four alarms, on `HealthyHostCount`, `HTTPCode_Target_5XX_Count`, `HTTPCode_ELB_5XX_Count` and `CPUUtilization`, with the namespaces and statistics in the scope.
- [ ] `terraform test` in `modules/monitoring`: the dimensions use the `alb_arn_suffix`, `target_group_arn_suffix` and `asg_name` inputs.
- [ ] `terraform test` in `modules/monitoring`: every alarm has `alarm_actions` and `ok_actions` equal to `[alarm_topic_arn]`.
- [ ] `terraform test` in `modules/monitoring`: `low_healthy_hosts` uses `LessThanThreshold` with the threshold `min_healthy_hosts`, and the other three use `GreaterThanOrEqualToThreshold`; the two 5XX alarms use `treat_missing_data = "notBreaching"`, `low_healthy_hosts` and `cpu_high` use `"missing"`; the alarm names start with `name_prefix`; `min_healthy_hosts` of 0 or 1.5 fails validation.
- [ ] `terraform test` in `bootstrap/`: the topic is named `devop2-alerts` and uses the alerts key; the key has rotation on and a deletion window of 7 days.
- [ ] `terraform test` in `bootstrap/`: the key policy has a statement for the principal `cloudwatch.amazonaws.com` with `kms:Decrypt` and `kms:GenerateDataKey*`.
- [ ] `terraform test` in `bootstrap/`: the subscription uses protocol `email` and the `alert_email` input.
- [ ] `terraform test` in `bootstrap/`: with `activate_cost_allocation_tags = false` there is no cost allocation tag; with `true` there are two, `Project` and `Environment`, both `Active`.
- [ ] `terraform test` in `envs/dev` and `envs/prod`: with the topic from `override_data`, the four alarm names start with `devop2-dev-` and `devop2-prod-`, and the threshold of `low_healthy_hosts` is `asg_min_size` (runs `dev_alarms_names_and_topic` and `healthy_host_minimum_follows_asg_min_size` in `envs/dev/tests/monitoring_wiring.tftest.hcl`, run `prod_alarms` in `envs/prod/tests/prod.tftest.hcl`; `modules/monitoring/README.md`, "Tests").
- [ ] Alarms send ALARM and OK to the SNS topic `devop2-alerts`: the CloudWatch console shows both actions on each of the four alarms.
- [ ] The engineer confirms the email subscription, by the link in the email or, safer, with `aws sns confirm-subscription` and `--authenticate-on-unsubscribe true` (`docs/runbook.md`, "Confirm the email subscription"); the SNS console shows it as Confirmed, not "Pending confirmation". With the AWS CLI way, the subscription attribute `ConfirmationWasAuthenticated` is `true`.
- [ ] Stopping the app on one instance sends an alarm email, then an OK email: the engineer suspends the `ReplaceUnhealthy` process of the group, runs `sudo systemctl stop app` on one instance through Session Manager, receives the ALARM email of `devop2-dev-low-healthy-hosts` (1 healthy target, below the minimum of 2), starts the app again, receives the OK email of the same alarm, and resumes `ReplaceUnhealthy` (`docs/runbook.md`, "Alarm drill: stop the app on one instance"). The evidence records both times.
- [ ] Cost allocation tags `Project` and `Environment` are activated: after `bootstrap/` is applied with `-var="activate_cost_allocation_tags=true"`, or after the activation in the Billing console, the Billing console lists both as Active.
- [ ] Cost Explorer shows the cost grouped by the tag `Environment`. Data appears only for usage after the activation (to verify), so this check may come one day later.
- [ ] ADR 0008 records the encryption decision and its alternatives.
- [ ] Checkov reports no failed check. Every new skip has an inline reason and a row in ADR 0007.
- [ ] At the end of the session, the engineer runs `terraform destroy` in `envs/dev`; `bootstrap/` stays.

## Definition of Done

- [ ] Tests were written first, and they pass.
- [ ] `scripts/check.ps1` passes.
- [ ] CI is green on the pull request.
- [ ] The learning note `docs/learning/task-NN.md` is written.
- [ ] Evidence is saved in `docs/evidence/task-NN.md`.
- [ ] An ADR is added in `docs/adr/` when a design decision was made.
- [ ] The pull request is reviewed and merged.
- [ ] Billable resources are destroyed at the end of the session.

## Dependencies

- Task 06: the outputs `alb_arn_suffix` and `target_group_arn_suffix`.
- Task 09: the output `asg_name`, and Session Manager access to the instances.
- Task 11: `envs/prod` uses the same root files, so it gets the monitoring module without extra work.
- The engineer does these steps at the end of the project, in task order, on the branch of this task:
  1. Apply `bootstrap/` with `TF_VAR_budget_email` and `TF_VAR_alert_email` set, and `activate_cost_allocation_tags` left `false`. The dev and prod plans read the topic by name, so they fail until this apply is done.
  2. Confirm the email subscription from AWS Notifications, by the link or, safer, with the AWS CLI and `--authenticate-on-unsubscribe true` (`docs/runbook.md`, "Confirm the email subscription"). Terraform cannot confirm an email subscription.
  3. Apply `envs/dev` and run the alarm drill.
  4. About 24 hours later, apply `bootstrap/` again with `-var="activate_cost_allocation_tags=true"`, or activate the tags in the Billing console, then check Billing and Cost Explorer. Never set `activate_cost_allocation_tags = true` in `bootstrap/terraform.tfvars`: `terraform test` reads that file, the run `cost_allocation_tags_are_off_by_default` of `bootstrap/tests/alerts.tftest.hcl` fails, and the check `checks` turns red (`docs/runbook.md`, "Activate the cost allocation tags").
- The AWS CLI is signed in, and `AWS_PROFILE` is set in the terminal.

## Estimate

3-4 hours

## Cost

- KMS customer managed key: 1 USD per month, prorated, with 20,000 free requests per month (https://aws.amazon.com/kms/pricing/, checked 2026-12-21). The key lives in `bootstrap/`, so it is billed every month.
- CloudWatch alarm, standard resolution: 0.10 USD per alarm-month (`docs/cost-estimate.md`, section 1, checked 2026-12-17). 4 alarms per environment: 0.40 USD per month while the environment exists. Whether alarms are prorated by the hour: to verify on https://aws.amazon.com/cloudwatch/pricing/.
- SNS email notifications: free tier and price to verify on https://aws.amazon.com/sns/pricing/.
- Cost allocation tags: charge to verify in the Billing documentation (expected: none).
- `envs/dev` while it runs: about 0.128 USD per hour with 2 instances (Task 09). Destroy `envs/dev` at the end of the session.
