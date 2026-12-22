# QA edge cases for the Task 6 review (docs/qa/review-task-06.md). The AWS
# provider is mocked, so no credentials are needed. Every run uses
# command = plan, so no ARN is needed.

mock_provider "aws" {}

variables {
  name_prefix         = "devop2-test"
  vpc_id              = "vpc-12345678"
  subnet_ids          = ["subnet-aaaa1111", "subnet-bbbb2222"]
  security_group_id   = "sg-12345678"
  deletion_protection = false
}

# Upper end of the deregistration delay range (0 to 3600 seconds).
run "accepts_deregistration_delay_of_3600" {
  command = plan

  variables {
    deregistration_delay_seconds = 3600
  }

  assert {
    condition     = tonumber(aws_lb_target_group.app.deregistration_delay) == 3600
    error_message = "A deregistration delay of 3600 seconds must be accepted and reach the target group."
  }
}

run "rejects_fractional_deregistration_delay" {
  command = plan

  variables {
    deregistration_delay_seconds = 30.5
  }

  expect_failures = [var.deregistration_delay_seconds]
}

# Both ends of the port range reach the target group and the app_port output.
run "accepts_lowest_app_port" {
  command = plan

  variables {
    app_port = 1
  }

  assert {
    condition     = aws_lb_target_group.app.port == 1 && output.app_port == 1
    error_message = "app_port 1 must be accepted and reach the target group."
  }
}

run "accepts_highest_app_port" {
  command = plan

  variables {
    app_port = 65535
  }

  assert {
    condition     = aws_lb_target_group.app.port == 65535 && output.app_port == 65535
    error_message = "app_port 65535 must be accepted and reach the target group."
  }
}

run "rejects_app_port_above_65535" {
  command = plan

  variables {
    app_port = 65536
  }

  expect_failures = [var.app_port]
}

# The listener port stays 80 when the app uses port 80 too.
run "app_port_equal_to_listener_port" {
  command = plan

  variables {
    app_port = 80
  }

  assert {
    condition     = aws_lb_target_group.app.port == 80 && aws_lb_listener.http.port == 80
    error_message = "app_port 80 must reach the target group, and the listener must stay on port 80."
  }
}

# Shortest prefix: names of 5 characters.
run "accepts_single_character_name_prefix" {
  command = plan

  variables {
    name_prefix = "a"
  }

  assert {
    condition     = aws_lb.this.name == "a-alb" && aws_lb_target_group.app.name == "a-app"
    error_message = "A one-character prefix must give the names a-alb and a-app."
  }
}

run "rejects_empty_name_prefix" {
  command = plan

  variables {
    name_prefix = ""
  }

  expect_failures = [var.name_prefix]
}

run "rejects_name_prefix_ending_with_hyphen" {
  command = plan

  variables {
    name_prefix = "devop2-dev-"
  }

  expect_failures = [var.name_prefix]
}

run "rejects_name_prefix_with_period" {
  command = plan

  variables {
    name_prefix = "devop2.dev"
  }

  expect_failures = [var.name_prefix]
}

# "internal" alone gives the name internal-alb, which AWS refuses.
run "rejects_name_prefix_internal" {
  command = plan

  variables {
    name_prefix = "internal"
  }

  expect_failures = [var.name_prefix]
}

# Only the exact word "internal" followed by a hyphen is reserved.
run "accepts_name_prefix_starting_with_internal_word" {
  command = plan

  variables {
    name_prefix = "internalshop"
  }

  assert {
    condition     = aws_lb.this.name == "internalshop-alb"
    error_message = "A prefix that starts with internal but not internal- must be accepted."
  }
}

# A third Availability Zone: every subnet reaches the load balancer.
run "accepts_three_subnets" {
  command = plan

  variables {
    subnet_ids = ["subnet-aaaa1111", "subnet-bbbb2222", "subnet-cccc3333"]
  }

  assert {
    condition     = aws_lb.this.subnets == toset(["subnet-aaaa1111", "subnet-bbbb2222", "subnet-cccc3333"])
    error_message = "The load balancer must use all three subnets passed in."
  }
}

# Two different subnets plus a repeat still count as two different subnets.
run "accepts_two_different_subnets_with_a_repeat" {
  command = plan

  variables {
    subnet_ids = ["subnet-aaaa1111", "subnet-bbbb2222", "subnet-aaaa1111"]
  }

  assert {
    condition     = aws_lb.this.subnets == toset(["subnet-aaaa1111", "subnet-bbbb2222"])
    error_message = "A repeated subnet must collapse into the set of two different subnets."
  }
}

run "rejects_empty_subnet_list" {
  command = plan

  variables {
    subnet_ids = []
  }

  expect_failures = [var.subnet_ids]
}
