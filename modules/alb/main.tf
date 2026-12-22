# Public Application Load Balancer for the web tier: one load balancer in the
# public subnets, one HTTP listener on port 80, and one target group that the
# Auto Scaling Group of Task 9 registers its instances in. Until then the
# target group is empty and the load balancer answers 503.
#
# TLS is not used yet: HTTPS on 443 and the redirect from 80 arrive in Task 17.

resource "aws_lb" "this" {
  # checkov:skip=CKV_AWS_150: deletion_protection is an input on purpose: dev turns it off so the environment can be torn down each session, prod turns it on (Task 11) and its root test checks it.
  # checkov:skip=CKV_AWS_91: Access logs need a second bucket and grow with every request; the load balancer metrics in CloudWatch and the alarms of Task 12 cover operations.
  # checkov:skip=CKV2_AWS_20: The redirect from HTTP to HTTPS needs a certificate and a custom domain, which arrive in Task 17.
  # checkov:skip=CKV2_AWS_28: An AWS WAF web ACL has a monthly charge; only port 80 is open and invalid header fields are dropped.
  name               = "${var.name_prefix}-alb"
  load_balancer_type = "application"
  internal           = false
  subnets            = var.subnet_ids
  security_groups    = [var.security_group_id]

  # Headers whose names are not valid (anything other than letters, digits
  # and hyphens) are removed instead of reaching the app. The provider
  # default is false.
  drop_invalid_header_fields = true

  enable_deletion_protection = var.deletion_protection

  # idle_timeout keeps the default of 60 seconds. The app (Task 7) keeps idle
  # connections open for 65 seconds, longer than the load balancer, so the
  # load balancer never reuses a connection that the app has just closed
  # (that would give HTTP 502).

  tags = {
    Name = "${var.name_prefix}-alb"
  }
}

resource "aws_lb_target_group" "app" {
  # checkov:skip=CKV_AWS_378: TLS ends at the load balancer; the hop to the targets stays inside the VPC, and the app security group accepts the app port only from the load balancer security group.
  name        = "${var.name_prefix}-app"
  protocol    = "HTTP"
  port        = var.app_port
  target_type = "instance"
  vpc_id      = var.vpc_id

  deregistration_delay = var.deregistration_delay_seconds

  # Set explicitly instead of the provider defaults (30 seconds, 6 seconds,
  # 3 healthy and 3 unhealthy checks), so that new instances get requests
  # sooner during a deployment and a failed one leaves sooner.
  health_check {
    enabled             = true
    protocol            = "HTTP"
    path                = "/health"
    port                = "traffic-port"
    matcher             = "200"
    interval            = var.health_check_interval_seconds
    timeout             = var.health_check_timeout_seconds
    healthy_threshold   = var.healthy_threshold
    unhealthy_threshold = var.unhealthy_threshold
  }

  tags = {
    Name = "${var.name_prefix}-app"
  }
}

resource "aws_lb_listener" "http" {
  # checkov:skip=CKV_AWS_2: The load balancer serves plain HTTP on port 80 until HTTPS with an ACM certificate arrives in Task 17.
  # checkov:skip=CKV_AWS_103: TLS 1.2 applies to an HTTPS listener, which arrives in Task 17; this listener uses plain HTTP.
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }

  tags = {
    Name = "${var.name_prefix}-http"
  }
}
