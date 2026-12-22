# QA check for the Task 10 review: the dev root must pass the ARN suffixes
# of module.alb to the compute module, not a fixed value. Each run gives the
# load balancer and the target group other suffixes through
# override_resource, so a suffix written into envs/dev/main.tf by hand fails
# at least one run, even when it equals the mock value of another test file.
# The AWS provider is mocked and override_data replaces the SSM parameters
# and the AMI, so no credentials are needed.
#
# 123456789012 is the example account ID of the AWS documentation, not a real
# account.

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-1"
    }
  }

  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }

  # Under command = apply the provider checks the ARNs that the listener and
  # the group receive, and the launch template ID that the group receives.
  mock_resource "aws_lb" {
    defaults = {
      arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:loadbalancer/app/devop2-dev-alb/0123456789abcdef"
      arn_suffix = "app/devop2-dev-alb/0123456789abcdef"
    }
  }

  mock_resource "aws_lb_target_group" {
    defaults = {
      arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:targetgroup/devop2-dev-app/fedcba9876543210"
      arn_suffix = "targetgroup/devop2-dev-app/fedcba9876543210"
    }
  }

  mock_resource "aws_launch_template" {
    defaults = {
      id             = "lt-0123456789abcdef0"
      latest_version = 1
    }
  }
}

# Task 14: the app-iam module checks that it gets a policy ARN as its
# permissions boundary.
override_data {
  target = data.aws_iam_policy.workload_boundary
  values = {
    arn = "arn:aws:iam::123456789012:policy/devop2-workload-boundary"
  }
}

# The monitoring module (Task 12) checks that it gets an SNS topic ARN.
override_data {
  target = data.aws_sns_topic.alerts
  values = {
    arn = "arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts"
  }
}

override_data {
  target = data.aws_ssm_parameter.artifacts_bucket
  values = {
    insecure_value = "devop2-artifacts-abc123"
  }
}

override_data {
  target = data.aws_ssm_parameter.ami
  values = {
    insecure_value = "ami-0123456789abcdef0"
  }
}

override_data {
  target = module.compute.data.aws_ami.this
  values = {
    architecture     = "x86_64"
    root_device_name = "/dev/xvda"
    block_device_mappings = [
      {
        device_name  = "/dev/xvda"
        ebs          = { volume_size = "8", volume_type = "gp3", encrypted = "false", delete_on_termination = "true", iops = "3000", snapshot_id = "snap-0123456789abcdef0", throughput = "125" }
        no_device    = ""
        virtual_name = ""
      },
    ]
  }
}

run "label_follows_the_load_balancer_suffixes" {
  command = apply

  override_resource {
    target = module.alb.aws_lb.this
    values = {
      arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:loadbalancer/app/devop2-dev-alb/a1b2c3d4e5f60718"
      arn_suffix = "app/devop2-dev-alb/a1b2c3d4e5f60718"
    }
  }

  override_resource {
    target = module.alb.aws_lb_target_group.app
    values = {
      arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:targetgroup/devop2-dev-app/9f8e7d6c5b4a3921"
      arn_suffix = "targetgroup/devop2-dev-app/9f8e7d6c5b4a3921"
    }
  }

  assert {
    condition     = module.alb.alb_arn_suffix == "app/devop2-dev-alb/a1b2c3d4e5f60718" && module.alb.target_group_arn_suffix == "targetgroup/devop2-dev-app/9f8e7d6c5b4a3921"
    error_message = "The override must reach the outputs of the alb module."
  }

  assert {
    condition     = module.compute.scaling_resource_label == "app/devop2-dev-alb/a1b2c3d4e5f60718/targetgroup/devop2-dev-app/9f8e7d6c5b4a3921"
    error_message = "The scaling policy must use the ARN suffixes of module.alb, not fixed values."
  }
}

# Other suffixes again, so a root that copies the values of the run above
# also fails. A separate state, because in the state of the run above the
# load balancer already exists and keeps its first suffix.
run "label_follows_other_suffixes" {
  command   = apply
  state_key = "other_suffixes"

  override_resource {
    target = module.alb.aws_lb.this
    values = {
      arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:loadbalancer/app/devop2-dev-alb/1122334455667788"
      arn_suffix = "app/devop2-dev-alb/1122334455667788"
    }
  }

  override_resource {
    target = module.alb.aws_lb_target_group.app
    values = {
      arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:targetgroup/devop2-dev-app/8877665544332211"
      arn_suffix = "targetgroup/devop2-dev-app/8877665544332211"
    }
  }

  assert {
    condition     = module.compute.scaling_resource_label == "app/devop2-dev-alb/1122334455667788/targetgroup/devop2-dev-app/8877665544332211"
    error_message = "The scaling policy must follow the ARN suffixes of module.alb in every run."
  }

  assert {
    condition     = module.compute.requests_per_target == 60 && module.compute.asg_name == "devop2-dev-app"
    error_message = "The dev policy must target 60 requests per instance per minute on devop2-dev-app."
  }
}
