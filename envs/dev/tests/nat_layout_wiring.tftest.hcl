# QA check for the Task 4 review (docs/qa/review-task-04.md). The AWS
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

# dev sets single_nat_gateway = true, which is also the module default, so the
# dev inputs alone cannot show that the root passes the value to the module.
# prod (Task 11) reuses these files with single_nat_gateway = false.
run "root_passes_nat_layout_to_module" {
  command = plan

  variables {
    single_nat_gateway = false
  }

  assert {
    condition     = length(module.network.nat_gateway_ids) == 2 && length(output.nat_gateway_ids) == 2
    error_message = "With single_nat_gateway = false the root must create one NAT gateway per Availability Zone, so it must pass single_nat_gateway to the network module."
  }
}
