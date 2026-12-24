# QA edge cases for the monitoring module (Task 12), beyond
# tests/monitoring.tftest.hcl. The AWS provider is mocked, so no credentials
# are needed.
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

# Every alarm watches exactly one metric of one namespace through
# namespace/metric_name, not a metric math query, so the dimensions in the
# module are the ones CloudWatch reads.
run "qa_alarms_use_a_single_metric_and_a_plain_statistic" {
  command = plan

  assert {
    condition = alltrue([
      for a in aws_cloudwatch_metric_alarm.this :
      length(a.metric_query) == 0 && a.extended_statistic == null && a.threshold_metric_id == null
    ])
    error_message = "Every alarm must use namespace, metric_name and statistic, without metric queries or percentiles."
  }

  # The load balancer alarms must not use the Availability Zone dimension:
  # it splits the metric per zone, and the alarm would only see one zone.
  assert {
    condition = alltrue([
      for k in ["low_healthy_hosts", "target_5xx", "elb_5xx"] :
      !contains(keys(aws_cloudwatch_metric_alarm.this[k].dimensions), "AvailabilityZone")
    ])
    error_message = "The load balancer alarms must not filter by AvailabilityZone."
  }

  assert {
    condition     = length(distinct([for a in aws_cloudwatch_metric_alarm.this : a.alarm_name])) == 4
    error_message = "The four alarm names must be different."
  }

  # Without datapoints_to_alarm, every evaluated period must breach ("N out
  # of N"), as the README describes.
  assert {
    condition     = alltrue([for a in aws_cloudwatch_metric_alarm.this : a.datapoints_to_alarm == null || a.datapoints_to_alarm == a.evaluation_periods])
    error_message = "datapoints_to_alarm must be unset or equal to evaluation_periods."
  }
}

# The boundaries that the validation accepts.
run "qa_accepts_boundary_values" {
  command = plan

  variables {
    cpu_high_threshold_percent = 100
    cpu_period_seconds         = 300
    alb_period_seconds         = 60
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.this["cpu_high"].threshold == 100
    error_message = "A CPU threshold of 100 percent must be accepted."
  }
}

# A different topic must reach every alarm, so a topic ARN written into
# main.tf would fail.
run "qa_actions_follow_another_topic" {
  command = plan

  variables {
    alarm_topic_arn = "arn:aws:sns:us-west-2:111122223333:other_topic-2"
  }

  assert {
    condition = alltrue([
      for a in aws_cloudwatch_metric_alarm.this :
      a.alarm_actions == toset(["arn:aws:sns:us-west-2:111122223333:other_topic-2"]) &&
      a.ok_actions == toset(["arn:aws:sns:us-west-2:111122223333:other_topic-2"])
    ])
    error_message = "alarm_actions and ok_actions must come from alarm_topic_arn."
  }
}

run "qa_rejects_topic_arn_of_another_service" {
  command = plan

  variables {
    alarm_topic_arn = "arn:aws:sqs:ap-southeast-1:123456789012:devop2-alerts"
  }

  expect_failures = [var.alarm_topic_arn]
}

# FIFO topic names end in .fifo; the validation accepts standard topic
# names only (letters, digits, hyphens and underscores).
run "qa_rejects_fifo_topic_arn" {
  command = plan

  variables {
    alarm_topic_arn = "arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts.fifo"
  }

  expect_failures = [var.alarm_topic_arn]
}

run "qa_rejects_topic_arn_with_short_account_id" {
  command = plan

  variables {
    alarm_topic_arn = "arn:aws:sns:ap-southeast-1:12345:devop2-alerts"
  }

  expect_failures = [var.alarm_topic_arn]
}

# A Network Load Balancer publishes to AWS/NetworkELB, not to
# AWS/ApplicationELB, so its suffix (net/...) must be rejected.
run "qa_rejects_network_load_balancer_suffix" {
  command = plan

  variables {
    alb_arn_suffix = "net/devop2-dev-nlb/0123456789abcdef"
  }

  expect_failures = [var.alb_arn_suffix]
}

run "qa_rejects_full_target_group_arn" {
  command = plan

  variables {
    target_group_arn_suffix = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:targetgroup/devop2-dev-app/fedcba9876543210"
  }

  expect_failures = [var.target_group_arn_suffix]
}

run "qa_rejects_name_prefix_ending_with_hyphen" {
  command = plan

  variables {
    name_prefix = "devop2-dev-"
  }

  expect_failures = [var.name_prefix]
}

run "qa_rejects_cpu_period_that_is_not_a_multiple_of_60" {
  command = plan

  variables {
    cpu_period_seconds = 330
  }

  expect_failures = [var.cpu_period_seconds]
}

run "qa_rejects_alb_period_below_60" {
  command = plan

  variables {
    alb_period_seconds = 30
  }

  expect_failures = [var.alb_period_seconds]
}

run "qa_rejects_negative_and_fractional_thresholds" {
  command = plan

  variables {
    min_healthy_hosts                    = -1
    elb_5xx_threshold                    = 1.5
    low_healthy_hosts_evaluation_periods = 1.5
    cpu_evaluation_periods               = -2
  }

  expect_failures = [
    var.min_healthy_hosts,
    var.elb_5xx_threshold,
    var.low_healthy_hosts_evaluation_periods,
    var.cpu_evaluation_periods,
  ]
}
