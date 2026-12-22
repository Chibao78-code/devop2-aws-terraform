# QA edge cases for the scaling policy and the instance refresh of the
# compute module (Task 10 review). The AWS provider is mocked, so no
# credentials are needed.
#
# 123456789012 is the example account ID of the AWS documentation, not a real
# account.

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-1"
    }
  }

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
  }
}

# The policy must be on, and target tracking needs no step settings.
run "policy_is_enabled_without_step_settings" {
  command = plan

  assert {
    condition     = aws_autoscaling_policy.this.enabled != false
    error_message = "The scaling policy must be enabled."
  }

  assert {
    condition     = length(aws_autoscaling_policy.this.step_adjustment) == 0 && length(aws_autoscaling_policy.this.predictive_scaling_configuration) == 0
    error_message = "A target tracking policy must have no step adjustments and no predictive configuration."
  }

  assert {
    condition     = aws_autoscaling_policy.this.adjustment_type == null || aws_autoscaling_policy.this.adjustment_type == ""
    error_message = "A target tracking policy must not set adjustment_type."
  }
}

# 2 and 4 are exactly 200%: the dev sizes must pass the precondition.
run "accepts_dev_sizes_at_exactly_200_percent" {
  command = plan

  assert {
    condition     = aws_autoscaling_group.this.min_size == 2 && aws_autoscaling_group.this.max_size == 4
    error_message = "min_size 2 with max_size 4 must be accepted."
  }
}

# 200% of 3 is 6, so 5 has no room for the refresh.
run "rejects_max_size_one_below_200_percent" {
  command = plan

  variables {
    min_size = 3
    max_size = 5
  }

  expect_failures = [aws_autoscaling_group.this]
}

# min_size equal to max_size was allowed in Task 9; the refresh needs room.
run "rejects_max_size_equal_to_min_size" {
  command = plan

  variables {
    min_size = 2
    max_size = 2
  }

  expect_failures = [aws_autoscaling_group.this]
}

run "accepts_requests_per_target_of_1" {
  command = plan

  variables {
    requests_per_target = 1
  }

  assert {
    condition     = aws_autoscaling_policy.this.target_tracking_configuration[0].target_value == 1
    error_message = "A scaling target of 1 must be accepted."
  }
}

run "rejects_negative_requests_per_target" {
  command = plan

  variables {
    requests_per_target = -60
  }

  expect_failures = [var.requests_per_target]
}

run "accepts_warmup_of_30_seconds" {
  command = plan

  variables {
    instance_warmup_seconds = 30
  }

  assert {
    condition     = aws_autoscaling_group.this.default_instance_warmup == 30
    error_message = "A warmup of 30 seconds must be accepted."
  }
}

run "accepts_warmup_of_900_seconds" {
  command = plan

  variables {
    instance_warmup_seconds = 900
  }

  assert {
    condition     = tonumber(aws_autoscaling_group.this.instance_refresh[0].preferences[0].instance_warmup) == 900
    error_message = "A warmup of 900 seconds must be accepted."
  }
}

run "rejects_fractional_warmup" {
  command = plan

  variables {
    instance_warmup_seconds = 240.5
  }

  expect_failures = [var.instance_warmup_seconds]
}

run "rejects_alb_suffix_with_a_trailing_slash" {
  command = plan

  variables {
    alb_arn_suffix = "app/devop2-test-alb/0123456789abcdef/"
  }

  expect_failures = [var.alb_arn_suffix]
}

run "rejects_empty_target_group_suffix" {
  command = plan

  variables {
    target_group_arn_suffix = ""
  }

  expect_failures = [var.target_group_arn_suffix]
}

# A network load balancer suffix starts with net/; the metric needs an
# Application Load Balancer.
run "rejects_network_load_balancer_suffix" {
  command = plan

  variables {
    alb_arn_suffix = "net/devop2-test-nlb/0123456789abcdef"
  }

  expect_failures = [var.alb_arn_suffix]
}

# The label keeps the order <alb>/<target group> and has exactly one slash
# between the two suffixes: 6 parts in total.
run "resource_label_has_six_parts_in_order" {
  command = plan

  assert {
    condition = (
      length(split("/", output.scaling_resource_label)) == 6 &&
      startswith(output.scaling_resource_label, "app/") &&
      split("/", output.scaling_resource_label)[3] == "targetgroup"
    )
    error_message = "resource_label must be app/<name>/<id>/targetgroup/<name>/<id>."
  }
}

# The policy scales the group of this module, under its real name.
run "policy_targets_the_group_of_the_module" {
  command = plan

  variables {
    name_prefix = "devop2-prod"
  }

  assert {
    condition = (
      aws_autoscaling_policy.this.autoscaling_group_name == "devop2-prod-app" &&
      aws_autoscaling_policy.this.name == "devop2-prod-app-requests-per-target"
    )
    error_message = "The policy must use the group name and name prefix of the module."
  }
}

# The refresh must not roll back or wait on alarms that do not exist yet
# (alarms arrive in Task 12), and checkpoints would pause a deploy.
run "refresh_has_no_rollback_alarms_or_checkpoints" {
  command = plan

  assert {
    condition = (
      aws_autoscaling_group.this.instance_refresh[0].preferences[0].auto_rollback != true &&
      length(aws_autoscaling_group.this.instance_refresh[0].preferences[0].alarm_specification) == 0 &&
      (aws_autoscaling_group.this.instance_refresh[0].preferences[0].checkpoint_percentages == null ||
      length(aws_autoscaling_group.this.instance_refresh[0].preferences[0].checkpoint_percentages) == 0)
    )
    error_message = "The instance refresh must have no auto rollback, no alarm specification and no checkpoints."
  }
}
