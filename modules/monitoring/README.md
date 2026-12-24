# monitoring

Four CloudWatch alarms for one environment: too few healthy targets, 5XX errors from the app, 5XX errors from the load balancer, and high CPU on the Auto Scaling Group. Every alarm notifies one SNS topic when it goes into ALARM and again when it returns to OK, so the team hears about an outage before customers do, and hears when it is over. The topic and its email subscription live in `bootstrap/` (`devop2-alerts`); the environment roots find it by name.

## Alarms

| Key | Name | Namespace, metric, statistic | Dimensions | Fires when (defaults) | Missing data |
|---|---|---|---|---|---|
| `low_healthy_hosts` | `<name_prefix>-low-healthy-hosts` | `AWS/ApplicationELB`, `HealthyHostCount`, `Maximum` | `TargetGroup`, `LoadBalancer` | Fewer than `min_healthy_hosts` healthy targets (`LessThanThreshold`) for 2 periods of 60 seconds | `missing` |
| `target_5xx` | `<name_prefix>-target-5xx` | `AWS/ApplicationELB`, `HTTPCode_Target_5XX_Count`, `Sum` | `TargetGroup`, `LoadBalancer` | At least 5 responses in one period of 60 seconds | `notBreaching` |
| `elb_5xx` | `<name_prefix>-elb-5xx` | `AWS/ApplicationELB`, `HTTPCode_ELB_5XX_Count`, `Sum` | `LoadBalancer` | At least 5 responses in one period of 60 seconds | `notBreaching` |
| `cpu_high` | `<name_prefix>-cpu-high` | `AWS/EC2`, `CPUUtilization`, `Average` | `AutoScalingGroupName` | Average at least 80 percent for 2 periods of 300 seconds | `missing` |

`low_healthy_hosts` uses `LessThanThreshold`; the other three use `GreaterThanOrEqualToThreshold`. Every alarm has `alarm_actions` and `ok_actions` set to `[alarm_topic_arn]`, and no `insufficient_data_actions`: a new or torn-down environment has no data, and that is not worth an email.

CloudWatch runs the OK actions on every change into OK "from any other state" ([PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html), `OKActions`), and that includes INSUFFICIENT_DATA. A new alarm starts in INSUFFICIENT_DATA, so every deployment that creates the alarms sends up to four OK emails that report no incident: the two 5XX alarms within a few minutes, `low_healthy_hosts` when the first instances pass the health check, and the CPU alarm after about 10 minutes. An OK email that ends an incident follows an ALARM email of the same alarm; the email shows the previous state (the `OldStateValue` field of the notification, `ALARM` instead of `INSUFFICIENT_DATA`; where the plain-text email shows it: to verify on the first email).

The first deployment of an environment may also send one ALARM email of `low_healthy_hosts`: the first instances register in the target group while they still boot, so the healthy count is 0, below the minimum, for a few minutes. Its OK email follows when the instances pass the health check, with the previous state `ALARM`. Later deployments, an instance refresh, a scale out and a scale in keep the healthy count at or above the minimum, so they send no ALARM email.

### Why the healthy count, and not the unhealthy count

The Auto Scaling Group registers a new instance in the target group before the instance is `InService` ([instance lifecycle](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-lifecycle.html)), while its boot script still installs Node.js and downloads the release (`modules/compute`, "Boot sequence"). The load balancer health-checks it from the registration and marks it unhealthy after 2 failed checks, about 20 seconds with the settings of `modules/alb`. An alarm on `UnHealthyHostCount` would therefore go to ALARM on every normal launch: the first deployment, every release (the instance refresh launches new instances) and every scale out. Each launch would send an ALARM and an OK email, and the email of a real failure would be hard to tell from deploy noise.

`HealthyHostCount` measures what customers lose. A rolling instance refresh with a minimum of 100 percent and a scale out add instances next to the healthy ones that already serve, so the healthy count stays at or above `min_healthy_hosts`, which the roots set to `asg_min_size`. The count drops below the minimum when a serving instance fails, or when every instance is down.

The statistic is `Maximum`. "The `Minimum` and `Maximum` statistics reflect the minimum and maximum values of the data points reported by the individual load balancer nodes" ([CloudWatch metrics for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-cloudwatch-metrics.html), "Statistics for Application Load Balancer metrics"), so `Maximum` below the minimum means that every node sees too few healthy targets. With 2 periods of 60 seconds, a lost instance is reported within about 2 to 3 minutes.

The healthy count of a target group drops below the minimum in one more case that the drills meet: without an instance maintenance policy (this module sets none), the group replaces an instance by terminating it and then launching a new one ([instance maintenance policies](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-instance-maintenance-policy.html), read 2026-12-24), and the new one counts only after its boot. A drill that terminates an instance, or a resumed `ReplaceUnhealthy` process that replaces the instance of the alarm drill, therefore sends an ALARM and an OK email. That is the alarm working: the site ran on fewer instances than the minimum.

Why these settings, with sources (read 2026-12-22, `HealthyHostCount` and missing data read again 2026-12-24):

- Metric names, statistics and dimensions come from [CloudWatch metrics for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-cloudwatch-metrics.html). The `LoadBalancer` dimension is `app/<name>/<id>` and the `TargetGroup` dimension is `targetgroup/<name>/<id>`, the last parts of the ARNs, which is what the `alb_arn_suffix` and `target_group_arn_suffix` outputs of `modules/alb` hold.
- The ALB metrics page gives a reporting rule for each metric. `HTTPCode_ELB_5XX_Count` is reported only when it is not zero, so a minute without load balancer errors has no data point. `HTTPCode_Target_5XX_Count` is reported while targets are registered. Either way, a minute without 5XX responses has no data point that breaches the threshold, and `notBreaching` reads a missing point as "no errors".
- `HealthyHostCount` is "reported if there are registered targets" (same page). With `missing`, an alarm whose evaluation range has no data at all goes to INSUFFICIENT_DATA ([how CloudWatch alarms treat missing data](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarms-and-missing-data.html)), which sends no email here. `breaching` would turn a gap in the metric into an ALARM; whether the load balancer publishes `HealthyHostCount` while no request arrives is to verify on the first deployment (an idle dev has no traffic), so `missing` avoids a false ALARM on an idle environment. `notBreaching` would report a group without registered targets as OK.
- `AutoScalingGroupName` is available for EC2 metrics with basic monitoring ([EC2 metric dimensions](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/viewing_metrics_with_cloudwatch.html#ec2-cloudwatch-dimensions)). The launch template of `modules/compute` keeps detailed monitoring off, so EC2 sends a data point every 5 minutes, and the CPU period is at least 300 seconds. With `missing`, the CPU alarm goes to INSUFFICIENT_DATA when no instance reports CPU for the whole evaluation range; it does not keep its last state (that is `ignore`). When data returns below the threshold, the alarm goes to OK and sends an OK email without an ALARM email before it.

No alarm reports a group without registered targets, for example after every instance was removed. `HealthyHostCount` then has no data, so `low_healthy_hosts` goes to INSUFFICIENT_DATA, and `elb_5xx` fires only when customers send requests and get at least 5 load balancer 5XX answers (503 without a healthy target) in one minute. The group keeps at least `min_size` instances registered, so this needs a failure of the group itself; while the instances are registered and none passes the health check, `HealthyHostCount` is 0 and `low_healthy_hosts` fires.

## What each alarm means for the engineer on call

- **low-healthy-hosts**: fewer instances than the minimum pass the `/health` check of the load balancer, so the site runs below its normal capacity, or is down when none is healthy. Check the targets of the target group and the scaling activities of the group. The group replaces an instance that fails the health check (ELB health check); open a Session Manager session on a failing instance and run `systemctl status app` and `journalctl -u app --no-pager -n 50`. The alarm returns to OK when enough targets are healthy again, for example when the replacement has booted.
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
  min_healthy_hosts       = var.asg_min_size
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
| `min_healthy_hosts` | `number` | | Fewer healthy targets than this start the `low_healthy_hosts` alarm. The roots pass `asg_min_size`. Whole number, at least 1 |
| `low_healthy_hosts_evaluation_periods` | `number` | `2` | Periods in a row below `min_healthy_hosts`. Whole number, at least 1 |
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
| `alarm_names` | Map from `low_healthy_hosts`, `target_5xx`, `elb_5xx` and `cpu_high` to the alarm names |
| `alarms` | Namespace, metric, dimensions, comparison operator, threshold, `treat_missing_data`, `alarm_actions` and `ok_actions` of each alarm, read from the alarms, so that root module tests can check the wiring |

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
- the names, the comparison operators (`LessThanThreshold` for `low_healthy_hosts`, `GreaterThanOrEqualToThreshold` for the others), the default thresholds and periods, `treat_missing_data`, and the threshold, operator and missing data rule in the `alarms` output;
- that custom thresholds, periods and evaluation periods reach the alarms, among them `min_healthy_hosts = 3`;
- that a topic name instead of an ARN, a full load balancer ARN, a load balancer suffix as target group suffix, an empty group name or prefix, `min_healthy_hosts` of 0 or 1.5, 5XX thresholds of 0 or 2.5, a CPU threshold of 0 or 101, a period of 90 seconds, a CPU period of 60 seconds and 0 evaluation periods are rejected, and that `min_healthy_hosts = 1` is accepted.

`tests/evaluation_window.tftest.hcl` checks the evaluation window limit: windows of exactly one day (periods under one hour) and exactly seven days (a period of one hour) pass; one more period, for the CPU alarm, the low-healthy-hosts alarm or the two 5XX alarms, fails the plan.

The roots check the wiring: `envs/dev/tests/monitoring_wiring.tftest.hcl` (runs `dev_alarms_names_and_topic` and `healthy_host_minimum_follows_asg_min_size`) and `envs/prod/tests/prod.tftest.hcl` (run `prod_alarms`) check that the threshold of `low_healthy_hosts` is `asg_min_size`.
