# App tier: a launch template that describes one hardened app instance, and
# an Auto Scaling Group that keeps min_size to max_size of them in the private
# subnets and registers them in the target group of the load balancer.
#
# An instance has no public IP address and no SSH key; engineers reach it
# through Session Manager (instance role of modules/app-iam). At the first
# boot the user data installs Node.js 24, downloads the release zip from the
# artifacts bucket and starts the app as a systemd service.
#
# The scaling policy and the instance refresh arrive in Task 10.

data "aws_region" "current" {}

# The AMI itself, read by its ID, for the device name and the size of its
# root volume. A guessed device name would add a second, empty volume and
# leave the real root volume with the settings of the AMI.
data "aws_ami" "this" {
  filter {
    name   = "image-id"
    values = [var.ami_id]
  }
}

locals {
  name = "${var.name_prefix}-app"

  root_device_name = data.aws_ami.this.root_device_name
  ami_root_mapping = one([
    for m in data.aws_ami.this.block_device_mappings : m if m.device_name == local.root_device_name
  ])
  ami_root_size_gib = tonumber(local.ami_root_mapping.ebs["volume_size"])

  # Values in the script are validated in variables.tf, so none of them can
  # break out of the quotes or the unit file.
  user_data = templatefile("${path.module}/templates/user_data.sh.tftpl", {
    region                = data.aws_region.current.region
    artifacts_bucket_name = var.artifacts_bucket_name
    artifact_key          = var.artifact_key
    app_version           = var.app_version
    app_port              = var.app_port
  })

  instance_tags = merge(var.tags, { Name = local.name })
}

resource "aws_launch_template" "this" {
  name        = local.name
  description = "App instances of ${var.name_prefix}: Amazon Linux 2023, Node.js 24, private subnets only."

  image_id      = var.ami_id
  instance_type = var.instance_type

  # Every change creates a new version and makes it the default. The group
  # uses latest_version, so a change shows up in its plan (Task 10).
  update_default_version = true

  iam_instance_profile {
    name = var.instance_profile_name
  }

  # No public IP address. With a network_interfaces block the security
  # groups go here and not into vpc_security_group_ids.
  network_interfaces {
    device_index                = 0
    associate_public_ip_address = false
    delete_on_termination       = true
    security_groups             = [var.app_sg_id]
  }

  # IMDSv2 only: every metadata request needs a session token, which an SSRF
  # attack through the app cannot get. A hop limit of 1 keeps the token
  # inside the instance (no extra network hop, for example a container).
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  block_device_mappings {
    device_name = local.root_device_name

    ebs {
      volume_size           = var.root_volume_size_gib
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  ebs_optimized = true

  # Basic monitoring (5-minute metrics) has no charge; detailed monitoring
  # does. The group and load balancer metrics cover scaling and alarms.
  monitoring {
    enabled = false
  }

  dynamic "tag_specifications" {
    for_each = toset(["instance", "volume"])

    content {
      resource_type = tag_specifications.value
      tags          = local.instance_tags
    }
  }

  user_data = base64encode(local.user_data)

  tags = {
    Name = local.name
  }

  lifecycle {
    precondition {
      condition     = var.root_volume_size_gib >= local.ami_root_size_gib
      error_message = "root_volume_size_gib must be at least the size of the root snapshot of the AMI."
    }
  }
}

resource "aws_autoscaling_group" "this" {
  name = local.name

  vpc_zone_identifier = var.private_subnet_ids
  target_group_arns   = [var.target_group_arn]

  # The group replaces an instance that fails the load balancer health check,
  # not only one that fails the EC2 status checks. The grace period covers
  # the boot.
  health_check_type         = "ELB"
  health_check_grace_period = var.health_check_grace_period_seconds

  # No desired_capacity: AWS starts the group at min_size, and the scaling
  # of Task 10 changes the desired capacity without a difference in the plan.
  min_size = var.min_size
  max_size = var.max_size

  # The version number, not "$Latest", so that a new template version
  # changes the group in the plan and can start an instance refresh.
  launch_template {
    id      = aws_launch_template.this.id
    version = aws_launch_template.this.latest_version
  }

  # Group metrics at one-minute granularity have no charge, but must be
  # turned on (Amazon EC2 Auto Scaling User Guide, "CloudWatch metrics for
  # Amazon EC2 Auto Scaling").
  enabled_metrics = [
    "GroupDesiredCapacity",
    "GroupInServiceInstances",
    "GroupMaxSize",
    "GroupMinSize",
    "GroupPendingInstances",
    "GroupTerminatingInstances",
    "GroupTotalInstances",
  ]
  metrics_granularity = "1Minute"

  # default_tags of the provider do not reach an Auto Scaling Group, so the
  # group carries the project tags itself, for the console and for cost
  # reports. propagate_at_launch stays false: the instances and volumes get
  # the same tags once, from the tag_specifications of the launch template.
  tag {
    key                 = "Name"
    value               = local.name
    propagate_at_launch = false
  }

  dynamic "tag" {
    for_each = { for k, v in var.tags : k => v if k != "Name" }

    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = false
    }
  }
}
