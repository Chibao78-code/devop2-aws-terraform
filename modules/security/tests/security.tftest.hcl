# Runs without AWS credentials: the AWS provider is mocked. The runs that
# check rules use command = apply, so the mock gives every security group an
# ID and the asserts can compare referenced_security_group_id with it.
#
# The module has exactly four rule resources. The asserts that say "only" or
# "no rule" list all four; a new rule resource must be added to those lists.

mock_provider "aws" {}

variables {
  name_prefix = "devop2-test"
  vpc_id      = "vpc-12345678"
}

run "security_groups" {
  command = apply

  assert {
    condition     = aws_security_group.alb.name == "devop2-test-alb" && aws_security_group.alb.tags["Name"] == "devop2-test-alb"
    error_message = "The load balancer security group must be named <name_prefix>-alb, also in its Name tag."
  }

  assert {
    condition     = aws_security_group.app.name == "devop2-test-app" && aws_security_group.app.tags["Name"] == "devop2-test-app"
    error_message = "The app security group must be named <name_prefix>-app, also in its Name tag."
  }

  assert {
    condition     = aws_security_group.alb.vpc_id == "vpc-12345678" && aws_security_group.app.vpc_id == "vpc-12345678"
    error_message = "Both security groups must be created in the vpc_id input."
  }

  assert {
    condition = (
      length(trimspace(aws_security_group.alb.description)) > 0 &&
      aws_security_group.alb.description != "Managed by Terraform" &&
      length(trimspace(aws_security_group.app.description)) > 0 &&
      aws_security_group.app.description != "Managed by Terraform"
    )
    error_message = "Both security groups must have their own description, not the provider default."
  }

  # Inline ingress or egress blocks would fight with the separate rule
  # resources. The mock leaves these computed sets empty unless the code sets
  # them.
  assert {
    condition = (
      length(aws_security_group.alb.ingress) == 0 &&
      length(aws_security_group.alb.egress) == 0 &&
      length(aws_security_group.app.ingress) == 0 &&
      length(aws_security_group.app.egress) == 0
    )
    error_message = "The security groups must not have inline rules; every rule is a separate resource."
  }

  assert {
    condition     = output.alb_sg_id == aws_security_group.alb.id && output.app_sg_id == aws_security_group.app.id
    error_message = "alb_sg_id and app_sg_id must be the IDs of the two security groups."
  }

  # Root tests read this output to check that the groups land in the VPC of
  # the environment (docs/qa/review-task-05.md, R5-02).
  assert {
    condition     = output.vpc_id == "vpc-12345678"
    error_message = "The vpc_id output must be the VPC of the security groups."
  }
}

run "app_accepts_only_the_load_balancer" {
  command = apply

  # Acceptance criterion 1: the only ingress rule of the app security group
  # references the load balancer security group and uses app_port.
  assert {
    condition = length([
      for r in [aws_vpc_security_group_ingress_rule.alb_http, aws_vpc_security_group_ingress_rule.app_from_alb] :
      r if r.security_group_id == aws_security_group.app.id
    ]) == 1
    error_message = "The app security group must have exactly one ingress rule."
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.app_from_alb.security_group_id == aws_security_group.app.id &&
      aws_vpc_security_group_ingress_rule.app_from_alb.referenced_security_group_id == aws_security_group.alb.id &&
      aws_vpc_security_group_ingress_rule.app_from_alb.cidr_ipv4 == null &&
      aws_vpc_security_group_ingress_rule.app_from_alb.cidr_ipv6 == null &&
      aws_vpc_security_group_ingress_rule.app_from_alb.prefix_list_id == null
    )
    error_message = "The app ingress rule must accept traffic from the load balancer security group only, not from a CIDR block or a prefix list."
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.app_from_alb.ip_protocol == "tcp" &&
      aws_vpc_security_group_ingress_rule.app_from_alb.from_port == 3000 &&
      aws_vpc_security_group_ingress_rule.app_from_alb.to_port == 3000
    )
    error_message = "The app ingress rule must open TCP app_port (default 3000) only."
  }

  assert {
    condition     = output.app_port == 3000
    error_message = "The app_port output must be the port of the app ingress rule."
  }
}

run "load_balancer_accepts_only_http" {
  command = apply

  # Acceptance criterion 3: the only ingress rule of the load balancer
  # security group opens port 80.
  assert {
    condition = length([
      for r in [aws_vpc_security_group_ingress_rule.alb_http, aws_vpc_security_group_ingress_rule.app_from_alb] :
      r if r.security_group_id == aws_security_group.alb.id
    ]) == 1
    error_message = "The load balancer security group must have exactly one ingress rule."
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.alb_http.security_group_id == aws_security_group.alb.id &&
      aws_vpc_security_group_ingress_rule.alb_http.ip_protocol == "tcp" &&
      aws_vpc_security_group_ingress_rule.alb_http.from_port == 80 &&
      aws_vpc_security_group_ingress_rule.alb_http.to_port == 80 &&
      aws_vpc_security_group_ingress_rule.alb_http.cidr_ipv4 == "0.0.0.0/0"
    )
    error_message = "The load balancer ingress rule must open TCP 80 from 0.0.0.0/0, and nothing else."
  }
}

run "egress_is_limited" {
  command = apply

  assert {
    condition = length([
      for r in [aws_vpc_security_group_egress_rule.alb_to_app, aws_vpc_security_group_egress_rule.app_https] :
      r if r.security_group_id == aws_security_group.alb.id
    ]) == 1
    error_message = "The load balancer security group must have exactly one egress rule."
  }

  assert {
    condition = (
      aws_vpc_security_group_egress_rule.alb_to_app.security_group_id == aws_security_group.alb.id &&
      aws_vpc_security_group_egress_rule.alb_to_app.referenced_security_group_id == aws_security_group.app.id &&
      aws_vpc_security_group_egress_rule.alb_to_app.cidr_ipv4 == null &&
      aws_vpc_security_group_egress_rule.alb_to_app.cidr_ipv6 == null &&
      aws_vpc_security_group_egress_rule.alb_to_app.ip_protocol == "tcp" &&
      aws_vpc_security_group_egress_rule.alb_to_app.from_port == 3000 &&
      aws_vpc_security_group_egress_rule.alb_to_app.to_port == 3000
    )
    error_message = "The load balancer may send traffic only to the app security group, on TCP app_port."
  }

  assert {
    condition = length([
      for r in [aws_vpc_security_group_egress_rule.alb_to_app, aws_vpc_security_group_egress_rule.app_https] :
      r if r.security_group_id == aws_security_group.app.id
    ]) == 1
    error_message = "The app security group must have exactly one egress rule."
  }

  assert {
    condition = (
      aws_vpc_security_group_egress_rule.app_https.security_group_id == aws_security_group.app.id &&
      aws_vpc_security_group_egress_rule.app_https.ip_protocol == "tcp" &&
      aws_vpc_security_group_egress_rule.app_https.from_port == 443 &&
      aws_vpc_security_group_egress_rule.app_https.to_port == 443 &&
      aws_vpc_security_group_egress_rule.app_https.cidr_ipv4 == "0.0.0.0/0"
    )
    error_message = "The app may open outbound connections on TCP 443 only (SSM, S3, dnf)."
  }
}

run "no_ssh_and_no_all_traffic_rule" {
  command = apply

  # Acceptance criterion 2: no rule has from_port or to_port equal to 22. The
  # assert also rejects a port range that contains 22, such as 0 to 1024, and
  # a rule without ports (ip_protocol = "-1" covers every port, so try()
  # turns the null comparison into false).
  assert {
    condition = alltrue([
      for r in [
        aws_vpc_security_group_ingress_rule.alb_http,
        aws_vpc_security_group_ingress_rule.app_from_alb,
        aws_vpc_security_group_egress_rule.alb_to_app,
        aws_vpc_security_group_egress_rule.app_https,
      ] : try(r.from_port != 22 && r.to_port != 22 && !(r.from_port <= 22 && r.to_port >= 22), false)
    ])
    error_message = "No rule may open port 22. Engineers use SSM Session Manager instead of SSH."
  }

  # ip_protocol = "-1" means every protocol and every port.
  assert {
    condition = alltrue([
      for r in [
        aws_vpc_security_group_ingress_rule.alb_http,
        aws_vpc_security_group_ingress_rule.app_from_alb,
        aws_vpc_security_group_egress_rule.alb_to_app,
        aws_vpc_security_group_egress_rule.app_https,
      ] : r.ip_protocol == "tcp"
    ])
    error_message = "Every rule must be a TCP rule with a port; no rule may allow all traffic (ip_protocol = \"-1\")."
  }

  assert {
    condition = alltrue([
      for r in [
        aws_vpc_security_group_ingress_rule.alb_http,
        aws_vpc_security_group_ingress_rule.app_from_alb,
        aws_vpc_security_group_egress_rule.alb_to_app,
        aws_vpc_security_group_egress_rule.app_https,
      ] : length(trimspace(coalesce(r.description, ""))) > 0
    ])
    error_message = "Every rule must have a description, so the console shows why it exists."
  }
}

run "custom_app_port" {
  command = apply

  variables {
    app_port = 8080
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.app_from_alb.from_port == 8080 &&
      aws_vpc_security_group_ingress_rule.app_from_alb.to_port == 8080 &&
      aws_vpc_security_group_egress_rule.alb_to_app.from_port == 8080 &&
      aws_vpc_security_group_egress_rule.alb_to_app.to_port == 8080 &&
      output.app_port == 8080
    )
    error_message = "Both rules between the load balancer and the app must follow app_port."
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.alb_http.from_port == 80 &&
      aws_vpc_security_group_egress_rule.app_https.from_port == 443
    )
    error_message = "app_port must not change the HTTP ingress rule or the HTTPS egress rule."
  }
}

run "rejects_app_port_zero" {
  command = plan

  variables {
    app_port = 0
  }

  expect_failures = [var.app_port]
}

run "rejects_app_port_above_65535" {
  command = plan

  variables {
    app_port = 65536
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

# app_port = 22 would open SSH from the load balancer to the app.
run "rejects_ssh_app_port" {
  command = plan

  variables {
    app_port = 22
  }

  expect_failures = [var.app_port]
}

run "accepts_highest_app_port" {
  command = plan

  variables {
    app_port = 65535
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.app_from_alb.from_port == 65535
    error_message = "app_port 65535, the highest TCP port, must be accepted."
  }
}

run "accepts_lowest_app_port" {
  command = plan

  variables {
    app_port = 1
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.app_from_alb.from_port == 1
    error_message = "app_port 1, the lowest TCP port, must be accepted."
  }
}
