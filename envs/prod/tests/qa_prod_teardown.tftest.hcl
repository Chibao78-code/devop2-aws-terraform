# QA tests (Task 11): the teardown override of docs/runbook.md, "Tear down
# prod (Task 11)", and invalid prod inputs. The first run creates prod with
# the mock provider; the next runs plan on that state, as the runbook does on
# a deployed prod. The AWS provider is mocked, so no credentials are needed.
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

  mock_resource "aws_lb" {
    defaults = {
      arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:loadbalancer/app/devop2-prod-alb/0123456789abcdef"
      arn_suffix = "app/devop2-prod-alb/0123456789abcdef"
    }
  }

  mock_resource "aws_lb_target_group" {
    defaults = {
      arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:targetgroup/devop2-prod-app/fedcba9876543210"
      arn_suffix = "targetgroup/devop2-prod-app/fedcba9876543210"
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
    name           = "/devop2/artifacts-bucket-name"
    type           = "String"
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

# prod as deployed from terraform.tfvars: protection on.
run "qa_prod_deployed_with_protection_on" {
  command = apply

  assert {
    condition     = module.alb.deletion_protection == true
    error_message = "prod must be deployed with deletion protection on."
  }
}

# Step 2 of the runbook: the command-line override turns protection off and
# changes no other prod input. The mock plan of this run shows
# "Plan: 0 to add, 1 to change, 0 to destroy." (measured with -verbose).
run "qa_teardown_override_changes_only_protection" {
  command = plan

  variables {
    alb_deletion_protection = false
  }

  assert {
    condition     = module.alb.deletion_protection == false
    error_message = "The override alb_deletion_protection=false must turn deletion protection off."
  }

  assert {
    condition = (
      module.network.vpc_cidr == "10.20.0.0/16" &&
      length(module.network.nat_gateway_ids) == 2 &&
      module.compute.instance_type == "t3.small" &&
      module.compute.min_size == 2 &&
      module.compute.max_size == 6 &&
      module.compute.requests_per_target == 500 &&
      startswith(output.artifact_key, "app/prod/app-") &&
      output.asg_name == "devop2-prod-app"
    )
    error_message = "The override must change only deletion protection; every other prod input stays as in terraform.tfvars."
  }
}

# An explicit null must stop the plan at the root variable.
run "qa_rejects_null_deletion_protection" {
  command = plan

  variables {
    alb_deletion_protection = null
  }

  expect_failures = [
    var.alb_deletion_protection,
  ]
}

# Only dev and prod are valid environment names.
run "qa_rejects_unknown_environment" {
  command = plan

  variables {
    environment = "staging"
  }

  expect_failures = [
    var.environment,
  ]
}

# prod keeps at least one instance per AZ.
run "qa_rejects_min_size_below_two" {
  command = plan

  variables {
    asg_min_size = 1
  }

  expect_failures = [
    var.asg_min_size,
  ]
}
