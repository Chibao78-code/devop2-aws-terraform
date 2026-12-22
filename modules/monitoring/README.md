# monitoring

Four CloudWatch alarms for one environment: unhealthy targets, 5XX errors from the app, 5XX errors from the load balancer, and high CPU on the Auto Scaling Group. Every alarm notifies one SNS topic when it goes into ALARM and again when it returns to OK, so the team hears about an outage before customers do, and hears when it is over. The topic and its email subscription live in `bootstrap/` (`devop2-alerts`); the environment roots find it by name.

## Alarms

| Key | Name | Namespace, metric, statistic | Dimensions | Fires when (defaults) | Missing data |
|---|---|---|---|---|---|
| `unhealthy_hosts` | `<name_prefix>-unhealthy-hosts` | `AWS/ApplicationELB`, `UnHealthyHostCount`, `Maximum` | `TargetGroup`, `LoadBalancer` | At least 1 unhealthy target for 2 periods of 60 seconds | `notBreaching` |
| `target_5xx` | `<name_prefix>-target-5xx` | `AWS/ApplicationELB`, `HTTPCode_Target_5XX_Count`, `Sum` | `TargetGroup`, `LoadBalancer` | At least 5 responses in one period of 60 seconds | `notBreaching` |
| `elb_5xx` | `<name_prefix>-elb-5xx` | `AWS/ApplicationELB`, `HTTPCode_ELB_5XX_Count`, `Sum` | `LoadBalancer` | At least 5 responses in one period of 60 seconds | `notBreaching` |
| `cpu_high` | `<name_prefix>-cpu-high` | `AWS/EC2`, `CPUUtilization`, `Average` | `AutoScalingGroupName` | Average at least 80 percent for 2 periods of 300 seconds | `missing` |

Every alarm uses `GreaterThanOrEqualToThreshold`, `alarm_actions` and `ok_actions` set to `[alarm_topic_arn]`, and no `insufficient_data_actions`: a new or torn-down environment has no data, and that is not worth an email.

CloudWatch runs the OK actions on every change into OK "from any other state" ([PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html), `OKActions`), and that includes INSUFFICIENT_DATA. A new alarm starts in INSUFFICIENT_DATA, so every deployment that creates the alarms sends up to four OK emails: three within a few minutes and the CPU one after about 10 minutes. They report no incident. An OK email that ends an incident follows an ALARM email of the same alarm; the email shows the previous state (the `OldStateValue` field of the notification, `ALARM` instead of `INSUFFICIENT_DATA`; where the plain-text email shows it: to verify on the first email).

Why these settings, with sources (read 2026-12-22):

- Metric names, statistics and dimensions come from [CloudWatch metrics for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-cloudwatch-metrics.html). The `LoadBalancer` dimension is `app/<name>/<id>` and the `TargetGroup` dimension is `targetgroup/<name>/<id>`, the last parts of the ARNs, which is what the `alb_arn_suffix` and `target_group_arn_suffix` outputs of `modules/alb` hold.
- The ALB metrics page gives a reporting rule for each metric. `HTTPCode_ELB_5XX_Count` is reported only when it is not zero, so a minute without load balancer errors has no data point. `HTTPCode_Target_5XX_Count` is reported while targets are registered. Either way, a minute without 5XX responses has no data point that breaches the threshold, and `notBreaching` reads a missing point as "no errors". `UnHealthyHostCount` is reported only while targets are registered; with no target there is nothing unhealthy to report, and the `elb_5xx` alarm catches the 503 responses.
- For `UnHealthyHostCount` AWS recommends `Minimum` to alarm only when every load balancer node sees the target as unhealthy, and `Maximum` or `Average` to hear about possible problems early. This module uses `Maximum`, so a single failed target is reported within about two minutes.
- `AutoScalingGroupName` is available for EC2 metrics with basic monitoring ([EC2 metric dimensions](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/viewing_metrics_with_cloudwatch.html#ec2-cloudwatch-dimensions)). The launch template of `modules/compute` keeps detailed monitoring off, so EC2 sends a data point every 5 minutes, and the CPU period is at least 300 seconds. `missing` keeps the alarm in its last state when no instance reports CPU; the other alarms report a group without instances.

## What each alarm means for the engineer on call

- **unhealthy-hosts**: an instance fails the `/health` check of the load balancer. The load balancer has stopped sending it requests and the Auto Scaling Group will replace it (ELB health check). Open a Session Manager session on the instance and run `systemctl status app` and `journalctl -u app --no-pager -n 50`. The alarm returns to OK when the target is healthy again or has been replaced.
- **target-5xx**: the app answers requests with 5XX. Customers see errors from the app itself. Look at the app logs and at the last deployment (`app_version` output); if the errors started with it, deploy the previous version again.
- **elb-5xx**: the load balancer answers 5XX itself, usually 502 (a target closed the connection) or 503 (no healthy target). Check the healthy targets of the target group first.
- **cpu-high**: the instances are busy for 10 minutes. Check whether the group is already at its maximum size; if it is, traffic is higher than the group can serve.

## Usage

```hcl
data "aws_sns_topic" "alerts" {
  name = "devop2-alerts"
}

module "monitoring" {
  source = "../../modules/monitoring"

  name_prefix             = "devop2-dev"
  alarm_topic_arn         = data.aws_sns_topic.alerts.arn
  alb_arn_suffix          = module.alb.alb_arn_suffix
  target_group_arn_suffix = module.alb.target_group_arn_suffix
  asg_name                = module.compute.asg_name
}
```

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | | Prefix of the alarm names, for example `devop2-dev`. Letters, digits and hyphens, not starting or ending with a hyphen |
| `alarm_topic_arn` | `string` | | ARN of the SNS topic for the ALARM and OK notifications, `arn:<partition>:sns:<region>:<account>:<name>` |
| `alb_arn_suffix` | `string` | | `app/<name>/<id>`; the full ARN is rejected |
| `target_group_arn_suffix` | `string` | | `targetgroup/<name>/<id>` |
| `asg_name` | `string` | | Name of the Auto Scaling Group; not empty |
| `unhealthy_hosts_threshold` | `number` | `1` | Unhealthy targets that start the alarm. Whole number, at least 1 |
| `unhealthy_hosts_evaluation_periods` | `number` | `2` | Periods in a row. Whole number, at least 1 |
| `target_5xx_threshold` | `number` | `5` | 5XX responses from the targets in one period. Whole number, at least 1 |
| `elb_5xx_threshold` | `number` | `5` | 5XX responses from the load balancer in one period. Whole number, at least 1 |
| `error_5xx_evaluation_periods` | `number` | `1` | Periods in a row for both 5XX alarms. Whole number, at least 1 |
| `alb_period_seconds` | `number` | `60` | Period of the three load balancer alarms. A multiple of 60, at least 60 |
| `cpu_high_threshold_percent` | `number` | `80` | Average CPU in percent. Greater than 0, at most 100 |
| `cpu_period_seconds` | `number` | `300` | Period of the CPU alarm. A multiple of 60, at least 300 (basic monitoring) |
| `cpu_evaluation_periods` | `number` | `2` | Periods in a row. Whole number, at least 1 |

A standard resolution alarm takes a period that is a multiple of 60 seconds ([PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html), `Period`). The same page limits the evaluation window, period times evaluation periods, to 86,400 seconds (one day) when the period is shorter than 3,600 seconds, and to 604,800 seconds (seven days) otherwise. A precondition on the alarms checks this during the plan, so `cpu_period_seconds = 300` with `cpu_evaluation_periods = 289` fails before anything is deployed.

## Outputs

| Name | Description |
|---|---|
| `alarm_names` | Map from `unhealthy_hosts`, `target_5xx`, `elb_5xx` and `cpu_high` to the alarm names |
| `alarms` | Namespace, metric, dimensions, `alarm_actions` and `ok_actions` of each alarm, read from the alarms, so that root module tests can check the wiring |

## Cost

0.10 USD per standard resolution alarm per month (`docs/cost-estimate.md`, checked 2026-12-17): 0.40 USD per month for the four alarms while the environment exists. Email notifications go through the SNS topic of `bootstrap/`.

## Tests

```powershell
terraform init -backend=false
terraform test
```

`tests/monitoring.tftest.hcl` uses `mock_provider "aws"` and needs no AWS credentials. It checks:

- that there are exactly four alarms, on the metrics, namespaces and statistics in the table above;
- that the dimensions are exactly the `alb_arn_suffix`, `target_group_arn_suffix` and `asg_name` inputs;
- that every alarm sends ALARM and OK to `alarm_topic_arn` and nothing else, has its actions enabled, sends no INSUFFICIENT_DATA notification and has a description;
- the names, the comparison operator, the default thresholds and periods, and `treat_missing_data`;
- that custom thresholds, periods and evaluation periods reach the alarms;
- that a topic name instead of an ARN, a full load balancer ARN, a load balancer suffix as target group suffix, an empty group name or prefix, thresholds of 0 or 2.5, a CPU threshold of 0 or 101, a period of 90 seconds, a CPU period of 60 seconds and 0 evaluation periods are rejected.

`tests/evaluation_window.tftest.hcl` checks the evaluation window limit: windows of exactly one day (periods under one hour) and exactly seven days (a period of one hour) pass; one more period, for the CPU alarm, the unhealthy-hosts alarm or the two 5XX alarms, fails the plan.
