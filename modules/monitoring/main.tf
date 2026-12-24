# Four CloudWatch alarms for one environment. Each one emails the team through
# the SNS topic when it goes into ALARM and again when it returns to OK.
# Metric names, statistics and dimensions follow the CloudWatch metrics pages
# for Application Load Balancers and for EC2 (see README.md, which also says
# why the healthy count, not the unhealthy count, is watched).

locals {
  alb_dimensions = {
    LoadBalancer = var.alb_arn_suffix
  }

  target_group_dimensions = {
    TargetGroup  = var.target_group_arn_suffix
    LoadBalancer = var.alb_arn_suffix
  }

  alarms = {
    # Alarms on what customers lose, not on targets that are still booting.
    # The group registers a new instance in the target group before its boot
    # script has started the app, so a count of unhealthy targets rises on
    # every launch: the first deployment, every release and every scale out.
    # A rolling instance refresh (100 to 200 percent) and a scale out keep
    # the healthy targets that already serve, so the healthy count stays at
    # or above the minimum. It drops below the minimum when a serving
    # instance fails or the whole group is down.
    low_healthy_hosts = {
      name                = "low-healthy-hosts"
      namespace           = "AWS/ApplicationELB"
      metric_name         = "HealthyHostCount"
      statistic           = "Maximum"
      dimensions          = local.target_group_dimensions
      comparison_operator = "LessThanThreshold"
      threshold           = var.min_healthy_hosts
      period              = var.alb_period_seconds
      evaluation_periods  = var.low_healthy_hosts_evaluation_periods
      # HealthyHostCount is reported only while targets are registered. No
      # data sends the alarm to INSUFFICIENT_DATA, which notifies nobody.
      treat_missing_data = "missing"
      description        = "Fewer than ${var.min_healthy_hosts} targets of ${var.target_group_arn_suffix} passed the /health check for ${var.low_healthy_hosts_evaluation_periods} period(s) of ${var.alb_period_seconds} seconds, as seen by every load balancer node. The site runs below its minimum capacity, or is down when no target is healthy. Check the targets of the target group and the app service on the instances through Session Manager (systemctl status app)."
    }
    target_5xx = {
      name                = "target-5xx"
      namespace           = "AWS/ApplicationELB"
      metric_name         = "HTTPCode_Target_5XX_Count"
      statistic           = "Sum"
      dimensions          = local.target_group_dimensions
      comparison_operator = "GreaterThanOrEqualToThreshold"
      threshold           = var.target_5xx_threshold
      period              = var.alb_period_seconds
      evaluation_periods  = var.error_5xx_evaluation_periods
      treat_missing_data  = "notBreaching"
      description         = "The app on the targets of ${var.target_group_arn_suffix} answered at least ${var.target_5xx_threshold} requests with HTTP 5XX in ${var.alb_period_seconds} seconds. Customers see errors from the app itself. Check the app logs (journalctl -u app) and the last deployment."
    }
    elb_5xx = {
      name                = "elb-5xx"
      namespace           = "AWS/ApplicationELB"
      metric_name         = "HTTPCode_ELB_5XX_Count"
      statistic           = "Sum"
      dimensions          = local.alb_dimensions
      comparison_operator = "GreaterThanOrEqualToThreshold"
      threshold           = var.elb_5xx_threshold
      period              = var.alb_period_seconds
      evaluation_periods  = var.error_5xx_evaluation_periods
      treat_missing_data  = "notBreaching"
      description         = "The load balancer ${var.alb_arn_suffix} itself answered at least ${var.elb_5xx_threshold} requests with HTTP 5XX in ${var.alb_period_seconds} seconds, for example 502 or 503 when no healthy target can take the request. Check the healthy targets of the target group."
    }
    cpu_high = {
      name                = "cpu-high"
      namespace           = "AWS/EC2"
      metric_name         = "CPUUtilization"
      statistic           = "Average"
      dimensions          = { AutoScalingGroupName = var.asg_name }
      comparison_operator = "GreaterThanOrEqualToThreshold"
      threshold           = var.cpu_high_threshold_percent
      period              = var.cpu_period_seconds
      evaluation_periods  = var.cpu_evaluation_periods
      # No data means no running instance, not low CPU. The alarm then goes
      # to INSUFFICIENT_DATA, which notifies nobody.
      treat_missing_data = "missing"
      description        = "The average CPU of the instances in ${var.asg_name} stayed at or above ${var.cpu_high_threshold_percent} percent for ${var.cpu_evaluation_periods} period(s) of ${var.cpu_period_seconds} seconds. Check whether the group is at its maximum size and whether traffic or the app causes the load."
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "this" {
  for_each = local.alarms

  alarm_name        = "${var.name_prefix}-${each.value.name}"
  alarm_description = each.value.description

  namespace   = each.value.namespace
  metric_name = each.value.metric_name
  statistic   = each.value.statistic
  dimensions  = each.value.dimensions

  comparison_operator = each.value.comparison_operator
  threshold           = each.value.threshold
  period              = each.value.period
  evaluation_periods  = each.value.evaluation_periods
  treat_missing_data  = each.value.treat_missing_data

  actions_enabled = true
  alarm_actions   = [var.alarm_topic_arn]
  ok_actions      = [var.alarm_topic_arn]

  lifecycle {
    # PutMetricAlarm accepts period x evaluation periods up to 604,800 seconds
    # (7 days), and up to 86,400 seconds (1 day) when the period is shorter
    # than 3,600 seconds. Without this check a longer window passes the plan
    # and fails only during the deployment.
    precondition {
      condition     = each.value.period * each.value.evaluation_periods <= (each.value.period < 3600 ? 86400 : 604800)
      error_message = "The alarm ${var.name_prefix}-${each.value.name} watches ${each.value.evaluation_periods} periods of ${each.value.period} seconds, ${each.value.period * each.value.evaluation_periods} seconds in total. CloudWatch allows at most 86400 seconds when the period is shorter than 3600 seconds, and at most 604800 seconds otherwise."
    }
  }
}
