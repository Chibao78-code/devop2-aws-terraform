# Runs without AWS credentials: the AWS provider is mocked. The module reads
# the Region and the AMI from data sources, so the mock gives them fixed
# values. Runs that compare IDs or the launch template version use
# command = apply, so the mock fills them; under plan they are unknown and any
# wiring would pass.
#
# 123456789012 is the example account ID of the AWS documentation, not a real
# account.

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-1"
    }
  }

  # The Amazon Linux 2023 AMI: root device /dev/xvda with an 8 GiB snapshot.
  mock_data "aws_ami" {
    defaults = {
      architecture     = "x86_64"
      root_device_name = "/dev/xvda"
      block_device_mappings = [
        {
          device_name = "/dev/xvda"
          ebs = {
            delete_on_termination = "true"
            encrypted             = "false"
            iops                  = "3000"
            snapshot_id           = "snap-0123456789abcdef0"
            throughput            = "125"
            volume_size           = "8"
            volume_type           = "gp3"
          }
          no_device    = ""
          virtual_name = ""
        },
      ]
    }
  }
  # Under command = apply the provider checks that the group receives a
  # launch template ID in the AWS format.
  mock_resource "aws_launch_template" {
    defaults = {
      id             = "lt-0123456789abcdef0"
      latest_version = 3
    }
  }
}

variables {
  name_prefix             = "devop2-test"
  ami_id                  = "ami-0123456789abcdef0"
  instance_type           = "t3.micro"
  instance_profile_name   = "devop2-test-app"
  app_sg_id               = "sg-0123456789abcdef0"
  private_subnet_ids      = ["subnet-0aaaa1111aaaa1111", "subnet-0bbbb2222bbbb2222"]
  target_group_arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:targetgroup/devop2-test-app/fedcba9876543210"
  min_size                = 2
  max_size                = 4
  alb_arn_suffix          = "app/devop2-test-alb/0123456789abcdef"
  target_group_arn_suffix = "targetgroup/devop2-test-app/fedcba9876543210"
  requests_per_target     = 60
  artifacts_bucket_name   = "devop2-artifacts-abc123"
  artifact_key            = "app/dev/app-0123456789ab.zip"
  app_version             = "0123456789ab"
  app_port                = 3000
  tags = {
    Project     = "devop2"
    Environment = "test"
    Owner       = "Test Owner"
    ManagedBy   = "terraform"
    Repository  = "https://github.com/example/devop2-aws-terraform"
  }
}

run "launch_template_basics" {
  command = plan

  assert {
    condition     = aws_launch_template.this.name == "devop2-test-app" && aws_launch_template.this.tags["Name"] == "devop2-test-app"
    error_message = "The launch template must be named <name_prefix>-app, also in its Name tag."
  }

  assert {
    condition     = aws_launch_template.this.image_id == "ami-0123456789abcdef0" && aws_launch_template.this.instance_type == "t3.micro"
    error_message = "The launch template must use the ami_id and instance_type inputs."
  }

  assert {
    condition = (
      length(aws_launch_template.this.iam_instance_profile) == 1 &&
      aws_launch_template.this.iam_instance_profile[0].name == "devop2-test-app"
    )
    error_message = "The launch template must use the instance profile named in instance_profile_name."
  }

  # No key pair, so no SSH key exists for the instances.
  assert {
    condition     = aws_launch_template.this.key_name == null
    error_message = "The launch template must not set a key pair."
  }

  assert {
    condition     = aws_launch_template.this.ebs_optimized == "true"
    error_message = "The launch template must ask for EBS-optimized instances."
  }

  assert {
    condition     = length(aws_launch_template.this.monitoring) == 1 && aws_launch_template.this.monitoring[0].enabled == false
    error_message = "Detailed monitoring must stay off (basic monitoring has no charge)."
  }

  assert {
    condition     = aws_launch_template.this.update_default_version == true
    error_message = "Every new version of the launch template must become its default version."
  }
}

run "imdsv2_required_with_hop_limit_1" {
  command = plan

  assert {
    condition = (
      length(aws_launch_template.this.metadata_options) == 1 &&
      aws_launch_template.this.metadata_options[0].http_endpoint == "enabled" &&
      aws_launch_template.this.metadata_options[0].http_tokens == "required" &&
      aws_launch_template.this.metadata_options[0].http_put_response_hop_limit == 1
    )
    error_message = "The metadata service must be on, require IMDSv2 tokens and use a hop limit of 1."
  }
}

run "no_public_ip_and_only_the_app_security_group" {
  command = plan

  assert {
    condition = (
      length(aws_launch_template.this.network_interfaces) == 1 &&
      aws_launch_template.this.network_interfaces[0].associate_public_ip_address == "false" &&
      aws_launch_template.this.network_interfaces[0].device_index == 0
    )
    error_message = "The only network interface must have associate_public_ip_address = false."
  }

  assert {
    condition     = aws_launch_template.this.network_interfaces[0].security_groups == toset(["sg-0123456789abcdef0"])
    error_message = "The instances must get only the app security group."
  }

  # With network_interfaces the groups go into the interface, not into
  # vpc_security_group_ids (AWS rejects both together).
  assert {
    condition     = aws_launch_template.this.vpc_security_group_ids == null || length(aws_launch_template.this.vpc_security_group_ids) == 0
    error_message = "The security groups must be set in network_interfaces only."
  }
}

run "root_volume_gp3_encrypted" {
  command = plan

  assert {
    condition     = length(aws_launch_template.this.block_device_mappings) == 1
    error_message = "The launch template must map exactly one volume, the root volume."
  }

  assert {
    condition     = aws_launch_template.this.block_device_mappings[0].device_name == "/dev/xvda"
    error_message = "The volume mapping must use the root device name of the AMI."
  }

  assert {
    condition = (
      aws_launch_template.this.block_device_mappings[0].ebs[0].volume_type == "gp3" &&
      aws_launch_template.this.block_device_mappings[0].ebs[0].encrypted == "true" &&
      aws_launch_template.this.block_device_mappings[0].ebs[0].delete_on_termination == "true" &&
      aws_launch_template.this.block_device_mappings[0].ebs[0].volume_size == 8
    )
    error_message = "The root volume must be gp3, encrypted, deleted with the instance and 8 GiB by default."
  }
}

run "tag_specifications_carry_project_tags" {
  command = plan

  assert {
    condition     = toset([for t in aws_launch_template.this.tag_specifications : t.resource_type]) == toset(["instance", "volume"])
    error_message = "The launch template must tag instances and volumes."
  }

  assert {
    condition = alltrue([
      for t in aws_launch_template.this.tag_specifications : alltrue([
        for k, v in var.tags : lookup(t.tags, k, null) == v
      ])
    ])
    error_message = "Every tag passed in must reach the instances and the volumes."
  }

  assert {
    condition = alltrue([
      for t in aws_launch_template.this.tag_specifications : t.tags["Name"] == "devop2-test-app"
    ])
    error_message = "Instances and volumes must have the Name tag <name_prefix>-app."
  }
}

run "user_data_installs_downloads_and_starts_the_app" {
  command = plan

  assert {
    condition     = startswith(base64decode(aws_launch_template.this.user_data), "#!/bin/bash\n")
    error_message = "The user data must be a bash script."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.this.user_data), "set -euo pipefail\n")
    error_message = "The user data must stop at the first error."
  }

  # A script with CRLF line endings fails on Linux.
  assert {
    condition     = !strcontains(base64decode(aws_launch_template.this.user_data), "\r")
    error_message = "The user data must use LF line endings only."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.this.user_data), "dnf install -y nodejs24 unzip\n")
    error_message = "The user data must install nodejs24 and unzip with dnf."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.this.user_data), "until aws s3 cp --region 'ap-southeast-1' --only-show-errors 's3://devop2-artifacts-abc123/app/dev/app-0123456789ab.zip' \"$tmp_zip\"; do\n")
    error_message = "The user data must download s3://<bucket>/<key> with an explicit Region, as the condition of a retry loop."
  }

  # One download command, inside the loop: a command in the condition of
  # until does not stop the script under set -e, so the loop decides.
  assert {
    condition     = length(split("aws s3 cp ", base64decode(aws_launch_template.this.user_data))) == 2
    error_message = "The user data must run the release download in exactly one place, the retry loop."
  }

  # Up to 5 attempts, 10 seconds apart, each failure logged under the
  # journal tag, and the boot fails after the last one.
  assert {
    condition = alltrue([
      for line in [
        "max_attempts=5\n",
        "  if [ \"$attempt\" -ge \"$max_attempts\" ]; then\n",
        "    log \"release download failed $attempt times, giving up\"\n    exit 1\n  fi\n",
        "  log \"release download attempt $attempt of $max_attempts failed, retrying in 10 seconds\"\n",
        "  attempt=$((attempt + 1))\n",
        "  sleep 10\ndone\n",
      ] :
      strcontains(base64decode(aws_launch_template.this.user_data), line)
    ])
    error_message = "The release download must be retried up to 5 times, 10 seconds apart, log each failed attempt and stop the boot with exit 1 after the last one."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.this.user_data), "attempt=1\nmax_attempts=5\nuntil aws s3 cp ")
    error_message = "The attempt counter must start at 1 right before the loop."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.this.user_data), "ExecStart=/usr/bin/node-24 /opt/app/current/server.js\n")
    error_message = "The service must run /usr/bin/node-24 /opt/app/current/server.js."
  }

  assert {
    condition = alltrue([
      for line in ["User=app", "Group=app", "Restart=always", "Environment=PORT=3000", "Environment=APP_VERSION=0123456789ab", "TimeoutStopSec=30", "NoNewPrivileges=yes", "ProtectSystem=strict", "ProtectHome=yes", "PrivateTmp=yes"] :
      strcontains(base64decode(aws_launch_template.this.user_data), "\n${line}\n")
    ])
    error_message = "The service must run as User=app with Restart=always, the port and version from the inputs, a stop timeout of 30 seconds and the sandbox options."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.this.user_data), "/opt/app/0123456789ab") && strcontains(base64decode(aws_launch_template.this.user_data), "ln -sfn \"$APP_DIR\" /opt/app/current\n")
    error_message = "The release must go into /opt/app/<version>, with /opt/app/current pointing to it."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.this.user_data), "systemctl enable --now app\n")
    error_message = "The user data must enable and start the app service."
  }

  assert {
    condition     = output.user_data_script == base64decode(aws_launch_template.this.user_data)
    error_message = "The user_data_script output must be the decoded user data of the launch template."
  }
}

run "user_data_follows_the_inputs" {
  command = plan

  variables {
    artifacts_bucket_name = "devop2-artifacts-fff999"
    artifact_key          = "app/prod/app-abcdefabcdef.zip"
    app_version           = "abcdefabcdef"
    app_port              = 8080
  }

  assert {
    condition = (
      strcontains(output.user_data_script, "'s3://devop2-artifacts-fff999/app/prod/app-abcdefabcdef.zip'") &&
      strcontains(output.user_data_script, "\nEnvironment=PORT=8080\n") &&
      strcontains(output.user_data_script, "\nEnvironment=APP_VERSION=abcdefabcdef\n") &&
      strcontains(output.user_data_script, "/opt/app/abcdefabcdef")
    )
    error_message = "The bucket, the key, the version and the port in the user data must come from the inputs."
  }
}

run "group_uses_subnets_target_group_and_elb_health_check" {
  command = apply

  assert {
    condition     = aws_autoscaling_group.this.name == "devop2-test-app"
    error_message = "The group must be named <name_prefix>-app."
  }

  assert {
    condition     = aws_autoscaling_group.this.vpc_zone_identifier == toset(["subnet-0aaaa1111aaaa1111", "subnet-0bbbb2222bbbb2222"])
    error_message = "The group must use exactly the subnet IDs passed in."
  }

  assert {
    condition     = aws_autoscaling_group.this.target_group_arns == toset([var.target_group_arn])
    error_message = "The group must register its instances in exactly the target group passed in."
  }

  assert {
    condition     = aws_autoscaling_group.this.health_check_type == "ELB" && aws_autoscaling_group.this.health_check_grace_period == 300
    error_message = "The group must use the ELB health check with a default grace period of 300 seconds."
  }

  assert {
    condition     = aws_autoscaling_group.this.min_size == 2 && aws_autoscaling_group.this.max_size == 4
    error_message = "The group must take min_size and max_size from the inputs."
  }

  assert {
    condition = (
      length(aws_autoscaling_group.this.launch_template) == 1 &&
      aws_autoscaling_group.this.launch_template[0].id == aws_launch_template.this.id
    )
    error_message = "The group must use the launch template of the module."
  }

  # "$Latest" would not start an instance refresh when the template changes.
  assert {
    condition = (
      aws_autoscaling_group.this.launch_template[0].version == tostring(aws_launch_template.this.latest_version) &&
      aws_autoscaling_group.this.launch_template[0].version != "$Latest"
    )
    error_message = "The group must use the latest_version number of the launch template, not $Latest."
  }

  assert {
    condition = aws_autoscaling_group.this.enabled_metrics == toset([
      "GroupDesiredCapacity",
      "GroupInServiceInstances",
      "GroupMaxSize",
      "GroupMinSize",
      "GroupPendingInstances",
      "GroupTerminatingInstances",
      "GroupTotalInstances",
    ])
    error_message = "The group must publish its seven basic group metrics."
  }
}

run "outputs" {
  command = apply

  assert {
    condition = (
      output.asg_name == aws_autoscaling_group.this.name &&
      output.launch_template_id == aws_launch_template.this.id &&
      output.launch_template_latest_version == aws_launch_template.this.latest_version
    )
    error_message = "asg_name, launch_template_id and launch_template_latest_version must come from the group and the template."
  }

  assert {
    condition = (
      output.instance_type == "t3.micro" &&
      output.min_size == 2 &&
      output.max_size == 4
    )
    error_message = "instance_type, min_size and max_size must be read from the template and the group."
  }

  assert {
    condition = (
      output.subnet_ids == aws_autoscaling_group.this.vpc_zone_identifier &&
      output.target_group_arns == aws_autoscaling_group.this.target_group_arns &&
      output.security_group_ids == aws_launch_template.this.network_interfaces[0].security_groups &&
      output.instance_profile_name == "devop2-test-app" &&
      output.image_id == "ami-0123456789abcdef0"
    )
    error_message = "subnet_ids, target_group_arns, security_group_ids, instance_profile_name and image_id must be read from the group and the template."
  }

  assert {
    condition     = output.instance_tags == aws_launch_template.this.tag_specifications[0].tags
    error_message = "instance_tags must be the tags of the instance tag specification."
  }
}

# default_tags do not reach an Auto Scaling Group, so the group carries the
# same tags itself. They are not propagated: the instances get theirs from
# the launch template, once.
run "group_carries_project_tags_without_propagation" {
  command = plan

  assert {
    condition = alltrue([
      for k, v in merge(var.tags, { Name = "devop2-test-app" }) :
      contains([for t in aws_autoscaling_group.this.tag : t.value if t.key == k], v)
    ])
    error_message = "The group must carry every tag passed in and the Name tag <name_prefix>-app."
  }

  assert {
    condition     = length(aws_autoscaling_group.this.tag) == length(merge(var.tags, { Name = "devop2-test-app" }))
    error_message = "The group must carry each tag once."
  }

  assert {
    condition     = alltrue([for t in aws_autoscaling_group.this.tag : t.propagate_at_launch == false])
    error_message = "The group tags must not propagate; the launch template tags the instances."
  }
}

run "custom_sizes_grace_period_and_volume" {
  command = plan

  variables {
    min_size                          = 3
    max_size                          = 6
    health_check_grace_period_seconds = 120
    root_volume_size_gib              = 20
  }

  assert {
    condition     = aws_autoscaling_group.this.min_size == 3 && aws_autoscaling_group.this.max_size == 6
    error_message = "min_size and max_size must follow the inputs."
  }

  assert {
    condition     = aws_autoscaling_group.this.health_check_grace_period == 120
    error_message = "The grace period must follow health_check_grace_period_seconds."
  }

  assert {
    condition     = aws_launch_template.this.block_device_mappings[0].ebs[0].volume_size == 20
    error_message = "The root volume size must follow root_volume_size_gib."
  }
}

# The device name and the smallest size come from the AMI, not from a guess.
run "root_volume_follows_the_ami" {
  command = plan

  override_data {
    target = data.aws_ami.this
    values = {
      root_device_name = "/dev/sda1"
      block_device_mappings = [
        {
          device_name  = "/dev/sda1"
          ebs          = { volume_size = "8", volume_type = "gp3", encrypted = "false", delete_on_termination = "true", iops = "3000", snapshot_id = "snap-0123456789abcdef0", throughput = "125" }
          no_device    = ""
          virtual_name = ""
        },
      ]
    }
  }

  assert {
    condition     = aws_launch_template.this.block_device_mappings[0].device_name == "/dev/sda1"
    error_message = "The volume mapping must use root_device_name of the AMI."
  }
}

run "rejects_volume_smaller_than_the_ami" {
  command = plan

  override_data {
    target = data.aws_ami.this
    values = {
      root_device_name = "/dev/xvda"
      block_device_mappings = [
        {
          device_name  = "/dev/xvda"
          ebs          = { volume_size = "30", volume_type = "gp3", encrypted = "false", delete_on_termination = "true", iops = "3000", snapshot_id = "snap-0123456789abcdef0", throughput = "125" }
          no_device    = ""
          virtual_name = ""
        },
      ]
    }
  }

  expect_failures = [aws_launch_template.this]
}

run "rejects_single_subnet" {
  command = plan

  variables {
    private_subnet_ids = ["subnet-0aaaa1111aaaa1111"]
  }

  expect_failures = [var.private_subnet_ids]
}

run "rejects_duplicate_subnets" {
  command = plan

  variables {
    private_subnet_ids = ["subnet-0aaaa1111aaaa1111", "subnet-0aaaa1111aaaa1111"]
  }

  expect_failures = [var.private_subnet_ids]
}

run "rejects_min_size_above_max_size" {
  command = plan

  variables {
    min_size = 3
    max_size = 2
  }

  expect_failures = [var.max_size]
}

run "rejects_min_size_of_0" {
  command = plan

  variables {
    min_size = 0
  }

  expect_failures = [var.min_size]
}

# One instance lives in one Availability Zone, so one instance or zone
# failure would take the site down.
run "rejects_min_size_of_1" {
  command = plan

  variables {
    min_size = 1
    max_size = 4
  }

  expect_failures = [var.min_size]
}

run "rejects_fractional_max_size" {
  command = plan

  variables {
    max_size = 2.5
  }

  expect_failures = [var.max_size]
}

run "rejects_instance_type_without_size" {
  command = plan

  variables {
    instance_type = "t3"
  }

  expect_failures = [var.instance_type]
}

run "rejects_instance_type_with_capital_letters" {
  command = plan

  variables {
    instance_type = "T3.Micro"
  }

  expect_failures = [var.instance_type]
}

run "rejects_ami_id_that_is_not_an_ami" {
  command = plan

  variables {
    ami_id = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
  }

  expect_failures = [var.ami_id]
}

run "rejects_grace_period_below_60" {
  command = plan

  variables {
    health_check_grace_period_seconds = 59
  }

  expect_failures = [var.health_check_grace_period_seconds]
}

run "rejects_grace_period_above_1800" {
  command = plan

  variables {
    health_check_grace_period_seconds = 1801
  }

  expect_failures = [var.health_check_grace_period_seconds]
}

# The app runs as an unprivileged user, which cannot listen on ports below
# 1024.
run "rejects_privileged_app_port" {
  command = plan

  variables {
    app_port = 80
  }

  expect_failures = [var.app_port]
}

# The key, the version and the bucket go into a shell script and a systemd
# unit, so characters that a shell or systemd would interpret are rejected.
run "rejects_artifact_key_with_shell_characters" {
  command = plan

  variables {
    artifact_key = "app/dev/app-1.zip'; rm -rf / #.zip"
  }

  expect_failures = [var.artifact_key]
}

run "rejects_artifact_key_that_is_not_a_zip" {
  command = plan

  variables {
    artifact_key = "app/dev/app-0123456789ab.tar.gz"
  }

  expect_failures = [var.artifact_key]
}

run "rejects_app_version_with_a_space" {
  command = plan

  variables {
    app_version = "1.0 beta"
  }

  expect_failures = [var.app_version]
}

run "rejects_app_version_with_a_slash" {
  command = plan

  variables {
    app_version = "../etc"
  }

  expect_failures = [var.app_version]
}

run "rejects_invalid_bucket_name" {
  command = plan

  variables {
    artifacts_bucket_name = "devop2-artifacts-*"
  }

  expect_failures = [var.artifacts_bucket_name]
}

run "rejects_root_volume_below_8_gib" {
  command = plan

  variables {
    root_volume_size_gib = 4
  }

  expect_failures = [var.root_volume_size_gib]
}

run "rejects_name_prefix_with_invalid_characters" {
  command = plan

  variables {
    name_prefix = "devop2_dev"
  }

  expect_failures = [var.name_prefix]
}

# ---------------------------------------------------------------------------
# Task 10: scaling on request load and zero-downtime deploys.
# ---------------------------------------------------------------------------

# One target tracking policy on the requests per instance of the target
# group. The resource label joins the two ARN suffixes with a slash.
run "scaling_policy_tracks_requests_per_target" {
  command = plan

  assert {
    condition = (
      aws_autoscaling_policy.this.name == "devop2-test-app-requests-per-target" &&
      aws_autoscaling_policy.this.autoscaling_group_name == aws_autoscaling_group.this.name &&
      aws_autoscaling_policy.this.policy_type == "TargetTrackingScaling"
    )
    error_message = "The group must have a TargetTrackingScaling policy named <name_prefix>-app-requests-per-target."
  }

  assert {
    condition = (
      length(aws_autoscaling_policy.this.target_tracking_configuration) == 1 &&
      length(aws_autoscaling_policy.this.target_tracking_configuration[0].predefined_metric_specification) == 1 &&
      length(aws_autoscaling_policy.this.target_tracking_configuration[0].customized_metric_specification) == 0
    )
    error_message = "The policy must use one predefined metric and no customized metric."
  }

  assert {
    condition     = aws_autoscaling_policy.this.target_tracking_configuration[0].predefined_metric_specification[0].predefined_metric_type == "ALBRequestCountPerTarget"
    error_message = "The policy must track ALBRequestCountPerTarget."
  }

  assert {
    condition     = aws_autoscaling_policy.this.target_tracking_configuration[0].predefined_metric_specification[0].resource_label == "app/devop2-test-alb/0123456789abcdef/targetgroup/devop2-test-app/fedcba9876543210"
    error_message = "resource_label must be <alb_arn_suffix>/<target_group_arn_suffix>."
  }

  assert {
    condition     = aws_autoscaling_policy.this.target_tracking_configuration[0].target_value == 60
    error_message = "target_value must come from requests_per_target."
  }

  # Scale in stays on, so the group returns to min_size after a spike.
  assert {
    condition     = aws_autoscaling_policy.this.target_tracking_configuration[0].disable_scale_in == false
    error_message = "The policy must be allowed to scale in."
  }

  # The group's default instance warmup applies; a warmup on the policy
  # would override it with a second value.
  assert {
    condition     = aws_autoscaling_policy.this.estimated_instance_warmup == null
    error_message = "The policy must not set its own warmup; the group's default instance warmup applies."
  }

  assert {
    condition = (
      output.requests_per_target == 60 &&
      output.scaling_resource_label == "app/devop2-test-alb/0123456789abcdef/targetgroup/devop2-test-app/fedcba9876543210"
    )
    error_message = "requests_per_target and scaling_resource_label must be read from the policy."
  }
}

run "scaling_follows_the_inputs" {
  command = plan

  variables {
    alb_arn_suffix          = "app/devop2-prod-alb/aaaabbbbccccdddd"
    target_group_arn_suffix = "targetgroup/devop2-prod-app/1111222233334444"
    requests_per_target     = 500
  }

  assert {
    condition = (
      aws_autoscaling_policy.this.target_tracking_configuration[0].target_value == 500 &&
      aws_autoscaling_policy.this.target_tracking_configuration[0].predefined_metric_specification[0].resource_label == "app/devop2-prod-alb/aaaabbbbccccdddd/targetgroup/devop2-prod-app/1111222233334444"
    )
    error_message = "target_value and resource_label must follow the inputs."
  }
}

# Launch before terminate: 100% of the desired capacity stays in service,
# and the group may grow to 200% while new instances warm up.
run "instance_refresh_launches_before_terminating" {
  command = plan

  assert {
    condition = (
      length(aws_autoscaling_group.this.instance_refresh) == 1 &&
      aws_autoscaling_group.this.instance_refresh[0].strategy == "Rolling" &&
      length(aws_autoscaling_group.this.instance_refresh[0].preferences) == 1
    )
    error_message = "The group must have one instance_refresh block with the Rolling strategy and preferences."
  }

  assert {
    condition = (
      aws_autoscaling_group.this.instance_refresh[0].preferences[0].min_healthy_percentage == 100 &&
      aws_autoscaling_group.this.instance_refresh[0].preferences[0].max_healthy_percentage == 200
    )
    error_message = "The instance refresh must keep 100% healthy and may grow to 200%."
  }

  assert {
    condition = (
      aws_autoscaling_group.this.instance_refresh[0].preferences[0].max_healthy_percentage -
      aws_autoscaling_group.this.instance_refresh[0].preferences[0].min_healthy_percentage <= 100
    )
    error_message = "max_healthy_percentage minus min_healthy_percentage must not exceed 100 (AWS limit)."
  }

  # Skip matching does not see code that user data deploys, so every
  # instance must be replaced.
  assert {
    condition     = aws_autoscaling_group.this.instance_refresh[0].preferences[0].skip_matching != true
    error_message = "skip_matching must not be true."
  }

  # A launch template change always starts a refresh; no extra trigger.
  assert {
    condition     = aws_autoscaling_group.this.instance_refresh[0].triggers == null || length(aws_autoscaling_group.this.instance_refresh[0].triggers) == 0
    error_message = "The instance refresh needs no extra triggers."
  }

  assert {
    condition = (
      tonumber(aws_autoscaling_group.this.instance_refresh[0].preferences[0].instance_warmup) == 240 &&
      aws_autoscaling_group.this.default_instance_warmup == 240
    )
    error_message = "The refresh warmup and the default instance warmup of the group must both be 240 seconds by default."
  }
}

run "warmup_follows_the_input" {
  command = plan

  variables {
    instance_warmup_seconds = 120
  }

  assert {
    condition = (
      tonumber(aws_autoscaling_group.this.instance_refresh[0].preferences[0].instance_warmup) == 120 &&
      aws_autoscaling_group.this.default_instance_warmup == 120
    )
    error_message = "Both warmups must follow instance_warmup_seconds."
  }
}

# A new release changes artifact_key, which changes the user data and so
# makes AWS create a new launch template version: the change that starts the
# instance refresh.
run "new_artifact_key_changes_the_user_data" {
  command = plan

  variables {
    artifact_key = "app/dev/app-ba9876543210.zip"
    app_version  = "ba9876543210"
  }

  assert {
    condition     = output.user_data_script != run.user_data_installs_downloads_and_starts_the_app.user_data_script
    error_message = "A different artifact_key must give a different boot script."
  }

  assert {
    condition     = strcontains(output.user_data_script, "'s3://devop2-artifacts-abc123/app/dev/app-ba9876543210.zip'")
    error_message = "The boot script must download the new key."
  }
}

# 200% of min_size must fit under max_size, so a deploy at the normal size
# can launch a full set of new instances before it stops the old ones.
run "rejects_max_size_without_room_for_the_refresh" {
  command = plan

  variables {
    min_size = 2
    max_size = 3
  }

  expect_failures = [aws_autoscaling_group.this]
}

run "accepts_max_size_twice_min_size" {
  command = plan

  variables {
    min_size = 3
    max_size = 6
  }

  assert {
    condition     = aws_autoscaling_group.this.max_size == 6
    error_message = "max_size equal to 200% of min_size must be accepted."
  }
}

run "rejects_requests_per_target_of_0" {
  command = plan

  variables {
    requests_per_target = 0
  }

  expect_failures = [var.requests_per_target]
}

run "rejects_fractional_requests_per_target" {
  command = plan

  variables {
    requests_per_target = 60.5
  }

  expect_failures = [var.requests_per_target]
}

# The full ARN is the usual mistake; the label needs the suffix only.
run "rejects_alb_arn_instead_of_suffix" {
  command = plan

  variables {
    alb_arn_suffix = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:loadbalancer/app/devop2-test-alb/0123456789abcdef"
  }

  expect_failures = [var.alb_arn_suffix]
}

run "rejects_target_group_arn_instead_of_suffix" {
  command = plan

  variables {
    target_group_arn_suffix = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:targetgroup/devop2-test-app/fedcba9876543210"
  }

  expect_failures = [var.target_group_arn_suffix]
}

# The two suffixes swapped.
run "rejects_swapped_suffixes" {
  command = plan

  variables {
    alb_arn_suffix          = "targetgroup/devop2-test-app/fedcba9876543210"
    target_group_arn_suffix = "app/devop2-test-alb/0123456789abcdef"
  }

  expect_failures = [var.alb_arn_suffix, var.target_group_arn_suffix]
}

run "rejects_warmup_below_30_seconds" {
  command = plan

  variables {
    instance_warmup_seconds = 29
  }

  expect_failures = [var.instance_warmup_seconds]
}

run "rejects_warmup_above_900_seconds" {
  command = plan

  variables {
    instance_warmup_seconds = 901
  }

  expect_failures = [var.instance_warmup_seconds]
}
