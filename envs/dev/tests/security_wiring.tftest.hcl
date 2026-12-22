# QA check for the Task 5 review (docs/qa/review-task-05.md). The AWS
# provider is mocked, so no credentials are needed. This file has its own
# state.

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-1"
    }
  }

  # Added in Task 8: the app-iam module builds ARNs from the partition, and
  # the provider rejects a policy ARN with a random partition.
  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }

  # Added in Task 6: under command = apply the provider checks that the
  # listener of modules/alb receives real ARNs. 123456789012 is the example
  # account ID of the AWS documentation, not a real account.
  mock_resource "aws_lb" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:loadbalancer/app/devop2-dev-alb/0123456789abcdef"
      # Added in Task 10: the compute module checks the form of the ARN
      # suffixes that build the label of the scaling metric.
      arn_suffix = "app/devop2-dev-alb/0123456789abcdef"
    }
  }

  mock_resource "aws_lb_target_group" {
    defaults = {
      arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:targetgroup/devop2-dev-app/fedcba9876543210"
      arn_suffix = "targetgroup/devop2-dev-app/fedcba9876543210"
    }
  }

  # Added in Task 9: under command = apply the provider checks that the
  # Auto Scaling Group receives a launch template ID in the AWS format.
  mock_resource "aws_launch_template" {
    defaults = {
      id = "lt-0123456789abcdef0"
    }
  }
}

# Added in Task 7: the root reads the artifacts bucket name from an SSM
# parameter. A fixed, valid bucket name instead of a random mock string, so
# this check does not depend on how the mock builds strings.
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

# Added in Task 9: the compute module needs a valid AMI ID and the root
# volume of that AMI.
override_data {
  target = data.aws_ssm_parameter.ami
  values = {
    insecure_value = "ami-0123456789abcdef0"
  }
}

override_data {
  target = module.compute.data.aws_ami.this
  values = {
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

# The load balancer (Task 6) and the launch template (Task 9) read the group
# IDs from the root outputs or from the module. command = apply gives each
# group a mock ID, so a swapped output (alb_sg_id = module.security.app_sg_id)
# fails here; under plan both values are unknown and any wiring would pass.
run "root_outputs_follow_security_module" {
  command = apply

  assert {
    condition = (
      output.alb_sg_id == module.security.alb_sg_id &&
      output.app_sg_id == module.security.app_sg_id &&
      output.alb_sg_id != output.app_sg_id
    )
    error_message = "alb_sg_id and app_sg_id in the dev root must be the load balancer and app group IDs from the security module, not swapped."
  }
}
