# QA edge cases for the security module, added in the Task 5 review
# (docs/qa/review-task-05.md, section 5). The AWS provider is mocked, so no
# credentials are needed. Each run differs from the default input in one value.

mock_provider "aws" {}

variables {
  name_prefix = "devop2-test"
  vpc_id      = "vpc-12345678"
}

# The SSH rule must reject 22 only. A rule written as a range, for example
# app_port < 20 || app_port > 25, would also reject the ports next to it.
run "accepts_app_port_below_ssh" {
  command = plan

  variables {
    app_port = 21
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.app_from_alb.from_port == 21 &&
      aws_vpc_security_group_egress_rule.alb_to_app.to_port == 21
    )
    error_message = "app_port 21 must be accepted; only 22 is reserved for SSH."
  }
}

run "accepts_app_port_above_ssh" {
  command = plan

  variables {
    app_port = 23
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.app_from_alb.from_port == 23 &&
      aws_vpc_security_group_egress_rule.alb_to_app.to_port == 23
    )
    error_message = "app_port 23 must be accepted; only 22 is reserved for SSH."
  }
}

run "rejects_negative_app_port" {
  command = plan

  variables {
    app_port = -1
  }

  expect_failures = [var.app_port]
}

# Terraform converts a numeric string to the number type of the variable, so
# a tfvars value written as "8080" still reaches both rules as 8080.
run "accepts_numeric_string_app_port" {
  command = plan

  variables {
    app_port = "8080"
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.app_from_alb.from_port == 8080 &&
      aws_vpc_security_group_egress_rule.alb_to_app.from_port == 8080
    )
    error_message = "A numeric string app_port must reach both rules as a number."
  }
}

# app_port equal to the listener port: the app rules use port 80 too, but the
# load balancer rule from the internet must stay on the load balancer group,
# and the app group must still accept only the load balancer group.
run "app_port_equal_to_http_port" {
  command = apply

  variables {
    app_port = 80
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.alb_http.security_group_id == aws_security_group.alb.id &&
      aws_vpc_security_group_ingress_rule.alb_http.cidr_ipv4 == "0.0.0.0/0" &&
      aws_vpc_security_group_ingress_rule.app_from_alb.security_group_id == aws_security_group.app.id &&
      aws_vpc_security_group_ingress_rule.app_from_alb.referenced_security_group_id == aws_security_group.alb.id &&
      aws_vpc_security_group_ingress_rule.app_from_alb.cidr_ipv4 == null &&
      aws_vpc_security_group_ingress_rule.app_from_alb.from_port == 80
    )
    error_message = "With app_port 80, only the load balancer group may be open to the internet; the app group must accept port 80 from the load balancer group only."
  }
}

# app_port equal to the HTTPS port: the app group then has an ingress rule and
# an egress rule on 443. The ingress rule must still name the load balancer
# group, and the egress rule must stay the only one to 0.0.0.0/0.
run "app_port_equal_to_https_port" {
  command = apply

  variables {
    app_port = 443
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.app_from_alb.referenced_security_group_id == aws_security_group.alb.id &&
      aws_vpc_security_group_ingress_rule.app_from_alb.cidr_ipv4 == null &&
      aws_vpc_security_group_ingress_rule.app_from_alb.from_port == 443 &&
      aws_vpc_security_group_egress_rule.alb_to_app.referenced_security_group_id == aws_security_group.app.id &&
      aws_vpc_security_group_egress_rule.alb_to_app.cidr_ipv4 == null &&
      aws_vpc_security_group_egress_rule.app_https.security_group_id == aws_security_group.app.id &&
      aws_vpc_security_group_egress_rule.app_https.cidr_ipv4 == "0.0.0.0/0"
    )
    error_message = "With app_port 443, the rules between the groups must still reference the other group, and only the app egress rule may use 0.0.0.0/0."
  }
}
