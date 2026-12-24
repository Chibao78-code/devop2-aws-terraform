# The evaluation window of each alarm, period x evaluation periods, must fit
# the PutMetricAlarm limits: at most 86,400 seconds (one day) when the period
# is shorter than 3,600 seconds, and at most 604,800 seconds (seven days)
# otherwise
# (https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html,
# Period). Without the check, a window that is too long passes the plan and
# fails only during the deployment (QA finding R12-03). The AWS provider is
# mocked, so no credentials are needed.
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

# 300 x 288 = 86,400: exactly one day is allowed.
run "accepts_cpu_window_of_exactly_one_day" {
  command = plan

  variables {
    cpu_period_seconds     = 300
    cpu_evaluation_periods = 288
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.this["cpu_high"].evaluation_periods == 288
    error_message = "A CPU window of exactly 86,400 seconds must be accepted."
  }
}

# 300 x 289 = 86,700: one period more than a day.
run "rejects_cpu_window_over_one_day" {
  command = plan

  variables {
    cpu_period_seconds     = 300
    cpu_evaluation_periods = 289
  }

  expect_failures = [aws_cloudwatch_metric_alarm.this]
}

# 60 x 1,440 = 86,400 for the low-healthy-hosts alarm.
run "accepts_alb_window_of_exactly_one_day" {
  command = plan

  variables {
    low_healthy_hosts_evaluation_periods = 1440
    error_5xx_evaluation_periods         = 1440
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.this["low_healthy_hosts"].evaluation_periods == 1440 &&
      aws_cloudwatch_metric_alarm.this["target_5xx"].evaluation_periods == 1440 &&
      aws_cloudwatch_metric_alarm.this["elb_5xx"].evaluation_periods == 1440
    )
    error_message = "Load balancer windows of exactly 86,400 seconds must be accepted."
  }
}

# 60 x 1,441 = 86,460.
run "rejects_low_healthy_hosts_window_over_one_day" {
  command = plan

  variables {
    low_healthy_hosts_evaluation_periods = 1441
  }

  expect_failures = [aws_cloudwatch_metric_alarm.this]
}

# Both 5XX alarms use error_5xx_evaluation_periods.
run "rejects_5xx_window_over_one_day" {
  command = plan

  variables {
    error_5xx_evaluation_periods = 1441
  }

  expect_failures = [aws_cloudwatch_metric_alarm.this]
}

# The period of the load balancer alarms is an input too: 120 x 721 = 86,520.
run "rejects_longer_alb_period_over_one_day" {
  command = plan

  variables {
    alb_period_seconds                   = 120
    low_healthy_hosts_evaluation_periods = 721
  }

  expect_failures = [aws_cloudwatch_metric_alarm.this]
}

# 3,540 seconds is still under one hour, so the one-day limit applies:
# 3,540 x 25 = 88,500.
run "rejects_period_just_under_one_hour_over_one_day" {
  command = plan

  variables {
    cpu_period_seconds     = 3540
    cpu_evaluation_periods = 25
  }

  expect_failures = [aws_cloudwatch_metric_alarm.this]
}

# From a period of one hour the limit is seven days: 3,600 x 168 = 604,800.
run "accepts_one_hour_period_for_seven_days" {
  command = plan

  variables {
    cpu_period_seconds     = 3600
    cpu_evaluation_periods = 168
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.this["cpu_high"].period == 3600 && aws_cloudwatch_metric_alarm.this["cpu_high"].evaluation_periods == 168
    error_message = "A window of 604,800 seconds with a period of one hour must be accepted."
  }
}

# 3,600 x 169 = 608,400: more than seven days.
run "rejects_window_over_seven_days" {
  command = plan

  variables {
    cpu_period_seconds     = 3600
    cpu_evaluation_periods = 169
  }

  expect_failures = [aws_cloudwatch_metric_alarm.this]
}
