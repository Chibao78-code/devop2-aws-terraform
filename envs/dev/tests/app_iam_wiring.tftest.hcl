# Checks that the dev root creates the instance role and passes it the
# artifacts bucket named in the SSM parameter that bootstrap/ creates. The AWS
# provider is mocked and override_data replaces the parameter, so no
# credentials are needed.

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

# Task 14: the permissions boundary that bootstrap/ creates. Its ARN contains
# the account ID, so the root finds it by name.
override_data {
  target = data.aws_iam_policy.workload_boundary
  values = {
    arn = "arn:aws:iam::123456789012:policy/devop2-workload-boundary"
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

run "dev_app_iam" {
  command = plan

  assert {
    condition     = output.app_role_name == "devop2-dev-app"
    error_message = "The app_role_name output must be devop2-dev-app."
  }

  assert {
    condition     = output.app_instance_profile_name == "devop2-dev-app"
    error_message = "The app_instance_profile_name output must be devop2-dev-app."
  }

  assert {
    condition     = module.app_iam.artifacts_read_arn == "arn:aws:s3:::devop2-artifacts-abc123/app/dev/*"
    error_message = "The role must read app/dev/* in the bucket named in the SSM parameter."
  }

  # The release and the role must use the same bucket.
  assert {
    condition     = startswith(module.app_iam.artifacts_read_arn, "arn:aws:s3:::${module.release.artifact_bucket}/")
    error_message = "The role must read the bucket that the release uploads to."
  }

  # The deployment roles of CI may create devop2-dev-* roles only with this
  # boundary (Task 14), so the root must pass the policy found by name.
  assert {
    condition     = module.app_iam.permissions_boundary_arn == "arn:aws:iam::123456789012:policy/devop2-workload-boundary"
    error_message = "The app role must carry the boundary devop2-workload-boundary that the root reads by name."
  }

  assert {
    condition     = data.aws_iam_policy.workload_boundary.name == "devop2-workload-boundary"
    error_message = "The root must look the boundary up by the name devop2-workload-boundary."
  }
}

# dev uses environment = "dev", so the run above cannot tell a passed value
# from a hard-coded one.
run "root_passes_environment_to_app_iam_module" {
  command = plan

  variables {
    environment = "prod"
  }

  assert {
    condition     = output.app_role_name == "devop2-prod-app"
    error_message = "The dev root must pass its name prefix to the app-iam module."
  }

  assert {
    condition     = module.app_iam.artifacts_read_arn == "arn:aws:s3:::devop2-artifacts-abc123/app/prod/*"
    error_message = "The dev root must pass var.environment to the app-iam module."
  }
}

# Every other test of this folder uses the same boundary ARN, so an ARN
# written into main.tf would pass them. With another account in the ARN of
# the data source, the boundary of the role must follow (Task 14).
# 111122223333 is another example account ID of the AWS documentation.
run "boundary_follows_the_policy_found_by_name" {
  command = plan

  override_data {
    target = data.aws_iam_policy.workload_boundary
    values = {
      arn = "arn:aws:iam::111122223333:policy/devop2-workload-boundary"
    }
  }

  assert {
    condition     = module.app_iam.permissions_boundary_arn == "arn:aws:iam::111122223333:policy/devop2-workload-boundary"
    error_message = "The dev root must pass the ARN of data.aws_iam_policy.workload_boundary to the app-iam module."
  }
}
