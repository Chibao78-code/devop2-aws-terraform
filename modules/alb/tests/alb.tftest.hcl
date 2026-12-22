# Runs without AWS credentials: the AWS provider is mocked. Runs that compare
# ARNs use command = apply, so the mock gives every resource an ARN; under
# plan the ARNs are unknown and any wiring would pass.
#
# The provider checks that the listener receives real ARNs, so the mock sets
# ARNs in the AWS format. 123456789012 is the example account ID of the AWS
# documentation, not a real account.

mock_provider "aws" {
  mock_resource "aws_lb" {
    defaults = {
      arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:loadbalancer/app/devop2-test-alb/0123456789abcdef"
      arn_suffix = "app/devop2-test-alb/0123456789abcdef"
    }
  }

  mock_resource "aws_lb_target_group" {
    defaults = {
      arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:targetgroup/devop2-test-app/fedcba9876543210"
      arn_suffix = "targetgroup/devop2-test-app/fedcba9876543210"
    }
  }
}

variables {
  name_prefix         = "devop2-test"
  vpc_id              = "vpc-12345678"
  subnet_ids          = ["subnet-aaaa1111", "subnet-bbbb2222"]
  security_group_id   = "sg-12345678"
  deletion_protection = false
}

run "load_balancer" {
  command = plan

  assert {
    condition     = aws_lb.this.load_balancer_type == "application"
    error_message = "The load balancer must be an Application Load Balancer."
  }

  assert {
    condition     = aws_lb.this.internal == false
    error_message = "The load balancer must be internet-facing (internal = false)."
  }

  assert {
    condition     = aws_lb.this.subnets == toset(["subnet-aaaa1111", "subnet-bbbb2222"])
    error_message = "The load balancer must use exactly the subnet IDs passed in."
  }

  assert {
    condition     = aws_lb.this.security_groups == toset(["sg-12345678"])
    error_message = "The load balancer must have only the load balancer security group."
  }

  assert {
    condition     = aws_lb.this.drop_invalid_header_fields == true
    error_message = "The load balancer must drop invalid HTTP header fields; the provider default is false."
  }

  assert {
    condition     = aws_lb.this.name == "devop2-test-alb" && aws_lb.this.tags["Name"] == "devop2-test-alb"
    error_message = "The load balancer must be named <name_prefix>-alb, also in its Name tag."
  }
}

run "target_group" {
  command = plan

  assert {
    condition = (
      aws_lb_target_group.app.protocol == "HTTP" &&
      aws_lb_target_group.app.port == 3000 &&
      aws_lb_target_group.app.target_type == "instance"
    )
    error_message = "The target group must use HTTP, port 3000 (the app_port default) and target type instance."
  }

  assert {
    condition     = aws_lb_target_group.app.vpc_id == "vpc-12345678"
    error_message = "The target group must be created in the vpc_id input."
  }

  assert {
    condition     = tonumber(aws_lb_target_group.app.deregistration_delay) == 30
    error_message = "The deregistration delay must default to 30 seconds, not the provider default of 300."
  }

  assert {
    condition = (
      length(aws_lb_target_group.app.health_check) == 1 &&
      aws_lb_target_group.app.health_check[0].protocol == "HTTP" &&
      aws_lb_target_group.app.health_check[0].path == "/health" &&
      aws_lb_target_group.app.health_check[0].port == "traffic-port" &&
      aws_lb_target_group.app.health_check[0].matcher == "200"
    )
    error_message = "The health check must use HTTP, path /health, the traffic port and matcher 200."
  }

  # Shorter than the provider defaults (30 s, 6 s, 3 and 3), so a new
  # instance gets requests about 20 seconds after its app answers, and a
  # broken one stops getting them about 20 seconds after it fails.
  assert {
    condition = (
      aws_lb_target_group.app.health_check[0].interval == 10 &&
      aws_lb_target_group.app.health_check[0].timeout == 5 &&
      aws_lb_target_group.app.health_check[0].healthy_threshold == 2 &&
      aws_lb_target_group.app.health_check[0].unhealthy_threshold == 2
    )
    error_message = "The health check must default to a 10-second interval, a 5-second timeout and thresholds of 2 healthy and 2 unhealthy checks."
  }

  assert {
    condition     = aws_lb_target_group.app.name == "devop2-test-app" && aws_lb_target_group.app.tags["Name"] == "devop2-test-app"
    error_message = "The target group must be named <name_prefix>-app, also in its Name tag."
  }
}

run "listener_forwards_to_the_target_group" {
  command = apply

  assert {
    condition = (
      aws_lb_listener.http.load_balancer_arn == aws_lb.this.arn &&
      aws_lb_listener.http.port == 80 &&
      aws_lb_listener.http.protocol == "HTTP"
    )
    error_message = "The listener must belong to the load balancer and use port 80 and protocol HTTP."
  }

  assert {
    condition = (
      length(aws_lb_listener.http.default_action) == 1 &&
      aws_lb_listener.http.default_action[0].type == "forward" &&
      aws_lb_listener.http.default_action[0].target_group_arn == aws_lb_target_group.app.arn
    )
    error_message = "The only default action of the listener must forward to the target group of the module."
  }
}

run "outputs" {
  command = apply

  assert {
    condition = (
      output.alb_arn == aws_lb.this.arn &&
      output.alb_arn_suffix == aws_lb.this.arn_suffix &&
      output.alb_dns_name == aws_lb.this.dns_name &&
      output.alb_zone_id == aws_lb.this.zone_id
    )
    error_message = "alb_arn, alb_arn_suffix, alb_dns_name and alb_zone_id must come from the load balancer."
  }

  assert {
    condition = (
      output.target_group_arn == aws_lb_target_group.app.arn &&
      output.target_group_arn_suffix == aws_lb_target_group.app.arn_suffix
    )
    error_message = "target_group_arn and target_group_arn_suffix must come from the target group."
  }

  assert {
    condition = (
      output.subnet_ids == aws_lb.this.subnets &&
      output.security_group_ids == aws_lb.this.security_groups &&
      output.app_port == aws_lb_target_group.app.port
    )
    error_message = "subnet_ids, security_group_ids and app_port must be read from the load balancer and the target group."
  }
}

run "deletion_protection_on" {
  command = plan

  variables {
    deletion_protection = true
  }

  assert {
    condition     = aws_lb.this.enable_deletion_protection == true && output.deletion_protection == true
    error_message = "enable_deletion_protection and the deletion_protection output must be true when the input is true."
  }
}

run "deletion_protection_off" {
  command = plan

  variables {
    deletion_protection = false
  }

  assert {
    condition     = aws_lb.this.enable_deletion_protection == false && output.deletion_protection == false
    error_message = "enable_deletion_protection and the deletion_protection output must be false when the input is false."
  }
}

# An explicit null used to pass and leave deletion protection to the AWS
# default, off (docs/qa/review-task-06.md, R6-01).
run "rejects_null_deletion_protection" {
  command = plan

  variables {
    deletion_protection = null
  }

  expect_failures = [var.deletion_protection]
}

# Under plan the VPC ID is the known input, so this run reads it back from
# the target group (docs/qa/review-task-06.md, R6-02).
run "vpc_id_output" {
  command = plan

  assert {
    condition     = aws_lb_target_group.app.vpc_id == var.vpc_id && output.vpc_id == aws_lb_target_group.app.vpc_id
    error_message = "The target group must use the vpc_id input, and the vpc_id output must be read from the target group."
  }
}

run "custom_port_and_delay" {
  command = plan

  variables {
    app_port                     = 8080
    deregistration_delay_seconds = 0
  }

  assert {
    condition     = aws_lb_target_group.app.port == 8080 && output.app_port == 8080
    error_message = "The target group must use the app_port input."
  }

  assert {
    condition     = tonumber(aws_lb_target_group.app.deregistration_delay) == 0
    error_message = "The deregistration delay must follow deregistration_delay_seconds."
  }
}

# The longest prefix that keeps both names within the 32 characters AWS
# allows: 28 + "-alb" = 32.
run "accepts_longest_name_prefix" {
  command = plan

  variables {
    name_prefix = "abcdefghij-abcdefghij-abcdef"
  }

  assert {
    condition     = length(aws_lb.this.name) == 32 && length(aws_lb_target_group.app.name) == 32
    error_message = "A 28-character prefix must give names of exactly 32 characters."
  }
}

run "rejects_single_subnet" {
  command = plan

  variables {
    subnet_ids = ["subnet-aaaa1111"]
  }

  expect_failures = [var.subnet_ids]
}

run "rejects_duplicate_subnets" {
  command = plan

  variables {
    subnet_ids = ["subnet-aaaa1111", "subnet-aaaa1111"]
  }

  expect_failures = [var.subnet_ids]
}

run "rejects_name_prefix_longer_than_28" {
  command = plan

  variables {
    name_prefix = "abcdefghij-abcdefghij-abcdefg"
  }

  expect_failures = [var.name_prefix]
}

run "rejects_name_prefix_with_invalid_characters" {
  command = plan

  variables {
    name_prefix = "devop2_dev"
  }

  expect_failures = [var.name_prefix]
}

run "rejects_name_prefix_starting_with_hyphen" {
  command = plan

  variables {
    name_prefix = "-devop2"
  }

  expect_failures = [var.name_prefix]
}

run "rejects_name_prefix_starting_with_internal" {
  command = plan

  variables {
    name_prefix = "internal-dev"
  }

  expect_failures = [var.name_prefix]
}

run "rejects_app_port_zero" {
  command = plan

  variables {
    app_port = 0
  }

  expect_failures = [var.app_port]
}

run "rejects_fractional_app_port" {
  command = plan

  variables {
    app_port = 3000.5
  }

  expect_failures = [var.app_port]
}

run "rejects_deregistration_delay_above_3600" {
  command = plan

  variables {
    deregistration_delay_seconds = 3601
  }

  expect_failures = [var.deregistration_delay_seconds]
}

run "rejects_negative_deregistration_delay" {
  command = plan

  variables {
    deregistration_delay_seconds = -1
  }

  expect_failures = [var.deregistration_delay_seconds]
}

run "custom_health_check" {
  command = plan

  variables {
    health_check_interval_seconds = 30
    health_check_timeout_seconds  = 6
    healthy_threshold             = 3
    unhealthy_threshold           = 4
  }

  assert {
    condition = (
      aws_lb_target_group.app.health_check[0].interval == 30 &&
      aws_lb_target_group.app.health_check[0].timeout == 6 &&
      aws_lb_target_group.app.health_check[0].healthy_threshold == 3 &&
      aws_lb_target_group.app.health_check[0].unhealthy_threshold == 4
    )
    error_message = "The health check must follow the four health check inputs."
  }
}

# The ends of the ranges that the provider documents (v6.75.0): interval
# 5-300, timeout 2-120, thresholds 2-10.
run "accepts_health_check_range_ends" {
  command = plan

  variables {
    health_check_interval_seconds = 300
    health_check_timeout_seconds  = 120
    healthy_threshold             = 10
    unhealthy_threshold           = 10
  }

  assert {
    condition     = aws_lb_target_group.app.health_check[0].interval == 300 && aws_lb_target_group.app.health_check[0].timeout == 120
    error_message = "An interval of 300 and a timeout of 120 must be accepted."
  }
}

run "accepts_shortest_health_check" {
  command = plan

  variables {
    health_check_interval_seconds = 5
    health_check_timeout_seconds  = 2
  }

  assert {
    condition     = aws_lb_target_group.app.health_check[0].interval == 5 && aws_lb_target_group.app.health_check[0].timeout == 2
    error_message = "An interval of 5 and a timeout of 2 must be accepted."
  }
}

run "rejects_health_check_interval_below_5" {
  command = plan

  variables {
    health_check_interval_seconds = 4
    health_check_timeout_seconds  = 2
  }

  expect_failures = [var.health_check_interval_seconds]
}

run "rejects_health_check_interval_above_300" {
  command = plan

  variables {
    health_check_interval_seconds = 301
  }

  expect_failures = [var.health_check_interval_seconds]
}

run "rejects_fractional_health_check_interval" {
  command = plan

  variables {
    health_check_interval_seconds = 10.5
  }

  expect_failures = [var.health_check_interval_seconds]
}

run "rejects_health_check_timeout_below_2" {
  command = plan

  variables {
    health_check_timeout_seconds = 1
  }

  expect_failures = [var.health_check_timeout_seconds]
}

run "rejects_health_check_timeout_above_120" {
  command = plan

  variables {
    health_check_interval_seconds = 300
    health_check_timeout_seconds  = 121
  }

  expect_failures = [var.health_check_timeout_seconds]
}

# One check must end before the next one starts.
run "rejects_health_check_timeout_equal_to_interval" {
  command = plan

  variables {
    health_check_interval_seconds = 10
    health_check_timeout_seconds  = 10
  }

  expect_failures = [var.health_check_timeout_seconds]
}

run "rejects_healthy_threshold_of_1" {
  command = plan

  variables {
    healthy_threshold = 1
  }

  expect_failures = [var.healthy_threshold]
}

run "rejects_healthy_threshold_above_10" {
  command = plan

  variables {
    healthy_threshold = 11
  }

  expect_failures = [var.healthy_threshold]
}

run "rejects_unhealthy_threshold_of_1" {
  command = plan

  variables {
    unhealthy_threshold = 1
  }

  expect_failures = [var.unhealthy_threshold]
}

run "rejects_unhealthy_threshold_above_10" {
  command = plan

  variables {
    unhealthy_threshold = 11
  }

  expect_failures = [var.unhealthy_threshold]
}
