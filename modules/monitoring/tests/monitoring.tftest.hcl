# The four CloudWatch alarms of an environment (Task 12). The AWS provider is
# mocked, so no credentials are needed. Every input is known under plan, so
# the runs use command = plan.
#
# 123456789012 is the example account ID of the AWS documentation, not a real
# account.

mock_provider "aws" {}

variables {
  name_prefix             = "devop2-dev"
  alarm_topic_arn         = "arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts"
  alb_arn_suffix          = "app/devop2-dev-alb/0123456789abcdef"
  target_group_arn_suffix = "targetgroup/devop2-dev-app/fedcba9876543210"
  asg_name                = "devop2-dev-app"
  min_healthy_hosts       = 2
}

run "four_alarms_on_the_right_metrics" {
  command = plan

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.this) == 4
    error_message = "The module must create exactly four alarms."
  }

  assert {
    condition     = toset(keys(aws_cloudwatch_metric_alarm.this)) == toset(["low_healthy_hosts", "target_5xx", "elb_5xx", "cpu_high"])
    error_message = "The alarms must be low_healthy_hosts, target_5xx, elb_5xx and cpu_high."
  }

  # Maximum over the load balancer nodes: the alarm fires only when every
  # node sees fewer healthy targets than the minimum.
  assert {
    condition = (
      aws_cloudwatch_metric_alarm.this["low_healthy_hosts"].namespace == "AWS/ApplicationELB" &&
      aws_cloudwatch_metric_alarm.this["low_healthy_hosts"].metric_name == "HealthyHostCount" &&
      aws_cloudwatch_metric_alarm.this["low_healthy_hosts"].statistic == "Maximum"
    )
    error_message = "low_healthy_hosts must watch the Maximum of AWS/ApplicationELB HealthyHostCount."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.this["target_5xx"].namespace == "AWS/ApplicationELB" &&
      aws_cloudwatch_metric_alarm.this["target_5xx"].metric_name == "HTTPCode_Target_5XX_Count" &&
      aws_cloudwatch_metric_alarm.this["target_5xx"].statistic == "Sum"
    )
    error_message = "target_5xx must watch the Sum of AWS/ApplicationELB HTTPCode_Target_5XX_Count."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.this["elb_5xx"].namespace == "AWS/ApplicationELB" &&
      aws_cloudwatch_metric_alarm.this["elb_5xx"].metric_name == "HTTPCode_ELB_5XX_Count" &&
      aws_cloudwatch_metric_alarm.this["elb_5xx"].statistic == "Sum"
    )
    error_message = "elb_5xx must watch the Sum of AWS/ApplicationELB HTTPCode_ELB_5XX_Count."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.this["cpu_high"].namespace == "AWS/EC2" &&
      aws_cloudwatch_metric_alarm.this["cpu_high"].metric_name == "CPUUtilization" &&
      aws_cloudwatch_metric_alarm.this["cpu_high"].statistic == "Average"
    )
    error_message = "cpu_high must watch the Average of AWS/EC2 CPUUtilization."
  }
}

run "dimensions_use_the_inputs" {
  command = plan

  assert {
    condition = aws_cloudwatch_metric_alarm.this["low_healthy_hosts"].dimensions == tomap({
      TargetGroup  = "targetgroup/devop2-dev-app/fedcba9876543210"
      LoadBalancer = "app/devop2-dev-alb/0123456789abcdef"
    })
    error_message = "low_healthy_hosts must use exactly the TargetGroup and LoadBalancer dimensions from the inputs."
  }

  assert {
    condition = aws_cloudwatch_metric_alarm.this["target_5xx"].dimensions == tomap({
      TargetGroup  = "targetgroup/devop2-dev-app/fedcba9876543210"
      LoadBalancer = "app/devop2-dev-alb/0123456789abcdef"
    })
    error_message = "target_5xx must use exactly the TargetGroup and LoadBalancer dimensions from the inputs."
  }

  assert {
    condition = aws_cloudwatch_metric_alarm.this["elb_5xx"].dimensions == tomap({
      LoadBalancer = "app/devop2-dev-alb/0123456789abcdef"
    })
    error_message = "elb_5xx must use only the LoadBalancer dimension from the input."
  }

  assert {
    condition = aws_cloudwatch_metric_alarm.this["cpu_high"].dimensions == tomap({
      AutoScalingGroupName = "devop2-dev-app"
    })
    error_message = "cpu_high must use only the AutoScalingGroupName dimension from asg_name."
  }
}

run "every_alarm_notifies_the_topic_on_alarm_and_ok" {
  command = plan

  assert {
    condition = alltrue([
      for a in aws_cloudwatch_metric_alarm.this :
      a.alarm_actions == toset(["arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts"]) &&
      a.ok_actions == toset(["arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts"])
    ])
    error_message = "Every alarm must send both ALARM and OK to alarm_topic_arn, and to nothing else."
  }

  # INSUFFICIENT_DATA is not worth an email: it follows every new or torn
  # down environment.
  assert {
    condition     = alltrue([for a in aws_cloudwatch_metric_alarm.this : a.insufficient_data_actions == null || try(length(a.insufficient_data_actions), 0) == 0])
    error_message = "No alarm may send INSUFFICIENT_DATA notifications."
  }

  assert {
    condition     = alltrue([for a in aws_cloudwatch_metric_alarm.this : a.actions_enabled == true])
    error_message = "The actions of every alarm must be enabled."
  }

  assert {
    condition     = alltrue([for a in aws_cloudwatch_metric_alarm.this : length(a.alarm_description) >= 40])
    error_message = "Every alarm must have a description that tells the engineer on call what happened."
  }
}

run "names_thresholds_and_missing_data" {
  command = plan

  assert {
    condition = output.alarm_names == {
      low_healthy_hosts = "devop2-dev-low-healthy-hosts"
      target_5xx        = "devop2-dev-target-5xx"
      elb_5xx           = "devop2-dev-elb-5xx"
      cpu_high          = "devop2-dev-cpu-high"
    }
    error_message = "The alarms must be named <name_prefix>-low-healthy-hosts, -target-5xx, -elb-5xx and -cpu-high, and alarm_names must map the keys to them."
  }

  assert {
    condition     = alltrue([for k, a in aws_cloudwatch_metric_alarm.this : startswith(a.alarm_name, "devop2-dev-") && output.alarm_names[k] == a.alarm_name])
    error_message = "Every alarm name must start with name_prefix, and alarm_names must come from the alarms."
  }

  # The load balancer publishes no data point in a minute without 5XX
  # responses, so a missing point means "no errors".
  assert {
    condition = alltrue([
      for k in ["target_5xx", "elb_5xx"] :
      aws_cloudwatch_metric_alarm.this[k].treat_missing_data == "notBreaching"
    ])
    error_message = "The two 5XX alarms must use treat_missing_data = notBreaching."
  }

  # HealthyHostCount is reported only while targets are registered. Missing
  # data is not "healthy", and treating it as breaching would turn an idle
  # or torn-down environment into an ALARM.
  assert {
    condition     = aws_cloudwatch_metric_alarm.this["low_healthy_hosts"].treat_missing_data == "missing"
    error_message = "low_healthy_hosts must use treat_missing_data = missing."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.this["cpu_high"].treat_missing_data == "missing"
    error_message = "cpu_high must use treat_missing_data = missing: no CPU data means no instance, not low CPU."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.this["low_healthy_hosts"].comparison_operator == "LessThanThreshold"
    error_message = "low_healthy_hosts must fire when fewer targets than the minimum are healthy (LessThanThreshold)."
  }

  assert {
    condition = alltrue([
      for k in ["target_5xx", "elb_5xx", "cpu_high"] :
      aws_cloudwatch_metric_alarm.this[k].comparison_operator == "GreaterThanOrEqualToThreshold"
    ])
    error_message = "The 5XX and CPU alarms must fire when the metric reaches its threshold."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.this["low_healthy_hosts"].threshold == 2 &&
      aws_cloudwatch_metric_alarm.this["low_healthy_hosts"].period == 60 &&
      aws_cloudwatch_metric_alarm.this["low_healthy_hosts"].evaluation_periods == 2
    )
    error_message = "low_healthy_hosts must fire below min_healthy_hosts healthy targets for 2 periods of 60 seconds by default."
  }

  assert {
    condition = alltrue([
      for k in ["target_5xx", "elb_5xx"] :
      aws_cloudwatch_metric_alarm.this[k].threshold == 5 &&
      aws_cloudwatch_metric_alarm.this[k].period == 60 &&
      aws_cloudwatch_metric_alarm.this[k].evaluation_periods == 1
    ])
    error_message = "The 5XX alarms must default to at least 5 responses in one period of 60 seconds."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.this["cpu_high"].threshold == 80 &&
      aws_cloudwatch_metric_alarm.this["cpu_high"].period == 300 &&
      aws_cloudwatch_metric_alarm.this["cpu_high"].evaluation_periods == 2
    )
    error_message = "cpu_high must default to an average of at least 80 percent for 2 periods of 300 seconds (basic monitoring)."
  }

  # Root module tests read the threshold and the operator from the output.
  assert {
    condition = (
      output.alarms["low_healthy_hosts"].threshold == 2 &&
      output.alarms["low_healthy_hosts"].comparison_operator == "LessThanThreshold" &&
      output.alarms["low_healthy_hosts"].treat_missing_data == "missing"
    )
    error_message = "The alarms output must give the threshold, the comparison operator and treat_missing_data of each alarm."
  }
}

# Values other than the defaults, so hard-coded numbers fail.
run "custom_thresholds_reach_the_alarms" {
  command = plan

  variables {
    name_prefix                          = "devop2-prod"
    asg_name                             = "devop2-prod-app"
    min_healthy_hosts                    = 3
    low_healthy_hosts_evaluation_periods = 3
    target_5xx_threshold                 = 10
    elb_5xx_threshold                    = 20
    error_5xx_evaluation_periods         = 2
    alb_period_seconds                   = 120
    cpu_high_threshold_percent           = 90
    cpu_period_seconds                   = 600
    cpu_evaluation_periods               = 3
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.this["low_healthy_hosts"].threshold == 3 &&
      aws_cloudwatch_metric_alarm.this["low_healthy_hosts"].evaluation_periods == 3 &&
      aws_cloudwatch_metric_alarm.this["low_healthy_hosts"].period == 120
    )
    error_message = "min_healthy_hosts, low_healthy_hosts_evaluation_periods and alb_period_seconds must reach the low_healthy_hosts alarm."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.this["target_5xx"].threshold == 10 &&
      aws_cloudwatch_metric_alarm.this["elb_5xx"].threshold == 20 &&
      aws_cloudwatch_metric_alarm.this["target_5xx"].evaluation_periods == 2 &&
      aws_cloudwatch_metric_alarm.this["elb_5xx"].evaluation_periods == 2 &&
      aws_cloudwatch_metric_alarm.this["target_5xx"].period == 120 &&
      aws_cloudwatch_metric_alarm.this["elb_5xx"].period == 120
    )
    error_message = "The 5XX inputs must reach the target_5xx and elb_5xx alarms."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.this["cpu_high"].threshold == 90 &&
      aws_cloudwatch_metric_alarm.this["cpu_high"].period == 600 &&
      aws_cloudwatch_metric_alarm.this["cpu_high"].evaluation_periods == 3 &&
      aws_cloudwatch_metric_alarm.this["cpu_high"].dimensions["AutoScalingGroupName"] == "devop2-prod-app"
    )
    error_message = "The CPU inputs and asg_name must reach the cpu_high alarm."
  }

  assert {
    condition     = output.alarm_names["cpu_high"] == "devop2-prod-cpu-high"
    error_message = "The names must follow name_prefix."
  }
}

run "rejects_topic_that_is_not_an_sns_arn" {
  command = plan

  variables {
    alarm_topic_arn = "devop2-alerts"
  }

  expect_failures = [var.alarm_topic_arn]
}

run "rejects_alb_suffix_with_the_full_arn" {
  command = plan

  variables {
    alb_arn_suffix = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:loadbalancer/app/devop2-dev-alb/0123456789abcdef"
  }

  expect_failures = [var.alb_arn_suffix]
}

run "rejects_target_group_suffix_of_a_load_balancer" {
  command = plan

  variables {
    target_group_arn_suffix = "app/devop2-dev-alb/0123456789abcdef"
  }

  expect_failures = [var.target_group_arn_suffix]
}

run "rejects_empty_asg_name" {
  command = plan

  variables {
    asg_name = ""
  }

  expect_failures = [var.asg_name]
}

run "rejects_empty_name_prefix" {
  command = plan

  variables {
    name_prefix = ""
  }

  expect_failures = [var.name_prefix]
}

# With a minimum of 0, HealthyHostCount < 0 could never be true.
run "rejects_min_healthy_hosts_of_0" {
  command = plan

  variables {
    min_healthy_hosts = 0
  }

  expect_failures = [var.min_healthy_hosts]
}

run "rejects_fractional_min_healthy_hosts" {
  command = plan

  variables {
    min_healthy_hosts = 1.5
  }

  expect_failures = [var.min_healthy_hosts]
}

run "accepts_min_healthy_hosts_of_1" {
  command = plan

  variables {
    min_healthy_hosts = 1
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.this["low_healthy_hosts"].threshold == 1
    error_message = "A minimum of 1 healthy target must be accepted."
  }
}

run "rejects_fractional_5xx_threshold" {
  command = plan

  variables {
    target_5xx_threshold = 2.5
  }

  expect_failures = [var.target_5xx_threshold]
}

run "rejects_zero_elb_5xx_threshold" {
  command = plan

  variables {
    elb_5xx_threshold = 0
  }

  expect_failures = [var.elb_5xx_threshold]
}

run "rejects_cpu_threshold_above_100" {
  command = plan

  variables {
    cpu_high_threshold_percent = 101
  }

  expect_failures = [var.cpu_high_threshold_percent]
}

run "rejects_cpu_threshold_of_0" {
  command = plan

  variables {
    cpu_high_threshold_percent = 0
  }

  expect_failures = [var.cpu_high_threshold_percent]
}

# Standard resolution alarms take a period that is a multiple of 60 seconds.
run "rejects_alb_period_that_is_not_a_multiple_of_60" {
  command = plan

  variables {
    alb_period_seconds = 90
  }

  expect_failures = [var.alb_period_seconds]
}

# Basic monitoring sends EC2 metrics every 5 minutes, so a shorter CPU
# period would have empty periods.
run "rejects_cpu_period_shorter_than_basic_monitoring" {
  command = plan

  variables {
    cpu_period_seconds = 60
  }

  expect_failures = [var.cpu_period_seconds]
}

run "rejects_zero_evaluation_periods" {
  command = plan

  variables {
    low_healthy_hosts_evaluation_periods = 0
    error_5xx_evaluation_periods         = 0
    cpu_evaluation_periods               = 0
  }

  expect_failures = [
    var.low_healthy_hosts_evaluation_periods,
    var.error_5xx_evaluation_periods,
    var.cpu_evaluation_periods,
  ]
}
