# Checks the limits of the two instance refresh percentages. AWS accepts a
# minimum healthy percentage of 0 to 100, a maximum of 100 to 200, and at
# most 100 between them (Amazon EC2 Auto Scaling User Guide, "Instance
# maintenance policies"). The module rejects other values in the plan, not
# during the deployment. The AWS provider is mocked, so no credentials are
# needed.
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
}

# The defaults launch before they terminate: 100 and 200.
run "defaults_are_100_and_200" {
  command = plan

  assert {
    condition = (
      aws_autoscaling_group.this.instance_refresh[0].preferences[0].min_healthy_percentage == 100 &&
      aws_autoscaling_group.this.instance_refresh[0].preferences[0].max_healthy_percentage == 200
    )
    error_message = "Without inputs, the instance refresh must keep 100% healthy and may grow to 200%."
  }
}

# 110 and 200 are only 90 apart, so only the upper limit of the minimum can
# stop this value.
run "rejects_min_healthy_percentage_above_100" {
  command = plan

  variables {
    refresh_min_healthy_percentage = 110
    refresh_max_healthy_percentage = 200
  }

  expect_failures = [var.refresh_min_healthy_percentage]
}

run "rejects_negative_min_healthy_percentage" {
  command = plan

  variables {
    refresh_min_healthy_percentage = -10
    refresh_max_healthy_percentage = 90
  }

  expect_failures = [var.refresh_min_healthy_percentage, var.refresh_max_healthy_percentage]
}

run "rejects_max_healthy_percentage_above_200" {
  command = plan

  variables {
    refresh_max_healthy_percentage = 210
  }

  expect_failures = [var.refresh_max_healthy_percentage]
}

run "rejects_max_healthy_percentage_below_100" {
  command = plan

  variables {
    refresh_min_healthy_percentage = 50
    refresh_max_healthy_percentage = 90
  }

  expect_failures = [var.refresh_max_healthy_percentage]
}

# Each value is in its own range, but 90 to 200 is a gap of 110.
run "rejects_gap_above_100" {
  command = plan

  variables {
    refresh_min_healthy_percentage = 90
    refresh_max_healthy_percentage = 200
  }

  expect_failures = [aws_autoscaling_group.this]
}

# The ends of both ranges, 100 apart: accepted. max_size 4 is still at least
# 100% of min_size 2.
run "accepts_0_and_100" {
  command = plan

  variables {
    refresh_min_healthy_percentage = 0
    refresh_max_healthy_percentage = 100
  }

  assert {
    condition = (
      aws_autoscaling_group.this.instance_refresh[0].preferences[0].min_healthy_percentage == 0 &&
      aws_autoscaling_group.this.instance_refresh[0].preferences[0].max_healthy_percentage == 100
    )
    error_message = "0 and 100 must be accepted and reach the instance refresh."
  }
}
