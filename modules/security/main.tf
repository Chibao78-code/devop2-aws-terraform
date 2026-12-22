# Two security groups: the internet reaches only the load balancer, and only
# the load balancer reaches the app. Every rule is a separate resource, as the
# AWS provider recommends; the groups have no inline ingress or egress blocks.
# Terraform removes the allow-all egress rule that AWS adds to a new group, so
# each group allows only the rules below.
#
# No rule opens port 22. Engineers reach the instances through SSM Session
# Manager (Tasks 08 and 09).

resource "aws_security_group" "alb" {
  # checkov:skip=CKV2_AWS_5: The load balancer in modules/alb (Task 6) uses this group. The ID reaches it from the output of this module into the input of the alb module, and Checkov 3.4.15 does not follow an ID from one module's output into another module's input, so it reports the group as unattached.
  name        = "${var.name_prefix}-alb"
  description = "Load balancer: HTTP from the internet, traffic to the app only"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.name_prefix}-alb"
  }
}

resource "aws_security_group" "app" {
  # checkov:skip=CKV2_AWS_5: The launch template in modules/compute (Task 9) uses this group. The ID reaches it from the output of this module into the input of the compute module, and Checkov 3.4.15 does not follow an ID from one module's output into another module's input, so it reports the group as unattached.
  name        = "${var.name_prefix}-app"
  description = "App instances: app port from the load balancer, HTTPS out"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.name_prefix}-app"
  }
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  # checkov:skip=CKV_AWS_260: The public load balancer serves plain HTTP on port 80 until HTTPS arrives in Task 17.
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from the internet"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "alb_to_app" {
  security_group_id            = aws_security_group.alb.id
  description                  = "App port to the app instances"
  ip_protocol                  = "tcp"
  from_port                    = var.app_port
  to_port                      = var.app_port
  referenced_security_group_id = aws_security_group.app.id
}

resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  security_group_id            = aws_security_group.app.id
  description                  = "App port from the load balancer"
  ip_protocol                  = "tcp"
  from_port                    = var.app_port
  to_port                      = var.app_port
  referenced_security_group_id = aws_security_group.alb.id
}

resource "aws_vpc_security_group_egress_rule" "app_https" {
  security_group_id = aws_security_group.app.id
  description       = "HTTPS out for SSM, S3 and dnf"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}
