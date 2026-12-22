# QA edge cases for the health check inputs (Task 9 review). The AWS provider
# is mocked, so no credentials are needed. Ranges from the provider
# documentation of aws_lb_target_group (v6.75.0): interval 5-300, timeout
# 2-120, thresholds 2-10; the timeout must be smaller than the interval.

mock_provider "aws" {}

variables {
  name_prefix         = "devop2-test"
  vpc_id              = "vpc-12345678"
  subnet_ids          = ["subnet-aaaa1111", "subnet-bbbb2222"]
  security_group_id   = "sg-12345678"
  deletion_protection = false
}

# The largest timeout below the shortest interval.
run "accepts_timeout_one_below_interval" {
  command = plan

  variables {
    health_check_interval_seconds = 5
    health_check_timeout_seconds  = 4
  }

  assert {
    condition     = aws_lb_target_group.app.health_check[0].interval == 5 && aws_lb_target_group.app.health_check[0].timeout == 4
    error_message = "An interval of 5 and a timeout of 4 must be accepted."
  }
}

# A shorter interval alone, with the default timeout of 5, breaks the rule
# timeout < interval and must be reported on the timeout.
run "rejects_interval_5_with_the_default_timeout" {
  command = plan

  variables {
    health_check_interval_seconds = 5
  }

  expect_failures = [var.health_check_timeout_seconds]
}

run "rejects_timeout_above_interval" {
  command = plan

  variables {
    health_check_interval_seconds = 30
    health_check_timeout_seconds  = 60
  }

  expect_failures = [var.health_check_timeout_seconds]
}

run "rejects_fractional_timeout" {
  command = plan

  variables {
    health_check_timeout_seconds = 2.5
  }

  expect_failures = [var.health_check_timeout_seconds]
}

run "rejects_fractional_healthy_threshold" {
  command = plan

  variables {
    healthy_threshold = 2.5
  }

  expect_failures = [var.healthy_threshold]
}

run "rejects_fractional_unhealthy_threshold" {
  command = plan

  variables {
    unhealthy_threshold = 3.5
  }

  expect_failures = [var.unhealthy_threshold]
}

# The other health check settings stay as in Task 6 when the new inputs
# change.
run "custom_values_keep_path_port_and_matcher" {
  command = plan

  variables {
    health_check_interval_seconds = 60
    health_check_timeout_seconds  = 10
    healthy_threshold             = 5
    unhealthy_threshold           = 2
  }

  assert {
    condition = (
      aws_lb_target_group.app.health_check[0].enabled == true &&
      aws_lb_target_group.app.health_check[0].protocol == "HTTP" &&
      aws_lb_target_group.app.health_check[0].path == "/health" &&
      aws_lb_target_group.app.health_check[0].port == "traffic-port" &&
      aws_lb_target_group.app.health_check[0].matcher == "200"
    )
    error_message = "Custom interval, timeout and thresholds must not change the protocol, path, port or matcher of the health check."
  }
}
