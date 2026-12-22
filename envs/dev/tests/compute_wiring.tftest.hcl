# Checks that the dev root launches the app instances from the latest
# Amazon Linux 2023 AMI with the dev sizes, and passes the compute module the
# outputs of the other modules. The AWS provider is mocked and override_data
# replaces the SSM parameters and the AMI, so no credentials are needed.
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

run "dev_compute" {
  command = plan

  assert {
    condition     = data.aws_ssm_parameter.ami.name == "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
    error_message = "The dev root must read the public parameter of the latest Amazon Linux 2023 AMI for x86_64."
  }

  assert {
    condition     = module.compute.image_id == "ami-0123456789abcdef0"
    error_message = "The launch template must use the AMI from the SSM parameter."
  }

  assert {
    condition     = output.asg_name == "devop2-dev-app" && module.compute.asg_name == "devop2-dev-app"
    error_message = "The group must be named devop2-dev-app, and the root must output its name."
  }

  assert {
    condition = (
      var.instance_type == "t3.micro" && var.asg_min_size == 2 && var.asg_max_size == 4 &&
      module.compute.instance_type == "t3.micro" &&
      module.compute.min_size == 2 &&
      module.compute.max_size == 4
    )
    error_message = "dev must use t3.micro with a group of 2 to 4 instances (docs/conventions.md)."
  }

  assert {
    condition     = var.requests_per_target == 60 && module.compute.requests_per_target == 60
    error_message = "dev must scale at 60 requests per instance per minute (docs/conventions.md)."
  }

  assert {
    condition     = module.compute.scaling_policy_name == "devop2-dev-app-requests-per-target"
    error_message = "The scaling policy of dev must be devop2-dev-app-requests-per-target."
  }

  assert {
    condition     = module.compute.instance_profile_name == module.app_iam.instance_profile_name && module.compute.instance_profile_name == "devop2-dev-app"
    error_message = "The launch template must use the instance profile of the app-iam module."
  }

  assert {
    condition = local.tags == {
      Project     = "devop2"
      Environment = "dev"
      Owner       = var.owner
      ManagedBy   = "terraform"
      Repository  = var.repository_url
    }
    error_message = "local.tags must hold Project, Environment, Owner, ManagedBy and Repository."
  }

  assert {
    condition     = module.compute.instance_tags == tomap(merge(local.tags, { Name = "devop2-dev-app" }))
    error_message = "The instances must get local.tags and the Name tag devop2-dev-app through the launch template."
  }

  assert {
    condition = (
      strcontains(module.compute.user_data_script, "'s3://devop2-artifacts-abc123/${module.release.artifact_key}'") &&
      strcontains(module.compute.user_data_script, "\nEnvironment=APP_VERSION=${module.release.artifact_version}\n") &&
      strcontains(module.compute.user_data_script, "\nEnvironment=PORT=3000\n") &&
      strcontains(module.compute.user_data_script, "--region 'ap-southeast-1'")
    )
    error_message = "The boot script must download the release of the release module from the bucket in the SSM parameter, and run it with that version on app_port."
  }
}

# IDs and ARNs are unknown under plan, so this run uses command = apply and
# compares the mock values.
run "compute_uses_private_subnets_app_sg_and_target_group" {
  command = apply

  assert {
    condition     = module.compute.subnet_ids == toset(module.network.private_subnet_ids)
    error_message = "The group must use exactly the private subnets of the network module."
  }

  assert {
    condition     = module.compute.security_group_ids == toset([module.security.app_sg_id])
    error_message = "The instances must get only the app security group of the security module."
  }

  assert {
    condition     = module.compute.target_group_arns == toset([module.alb.target_group_arn])
    error_message = "The group must register its instances in the target group of the alb module."
  }

  # The scaling metric must count the requests of this load balancer and
  # this target group. The suffixes are unknown under plan.
  assert {
    condition = (
      module.compute.scaling_resource_label == "${module.alb.alb_arn_suffix}/${module.alb.target_group_arn_suffix}" &&
      module.compute.scaling_resource_label == "app/devop2-dev-alb/0123456789abcdef/targetgroup/devop2-dev-app/fedcba9876543210"
    )
    error_message = "The scaling policy must use <alb_arn_suffix>/<target_group_arn_suffix> of the alb module."
  }
}

# dev uses t3.micro, 2, 4 and 3000, so the runs above cannot tell passed
# values from hard-coded ones. prod (Task 11) reuses these files.
run "root_passes_inputs_to_compute_module" {
  command = plan

  variables {
    environment         = "prod"
    instance_type       = "t3.small"
    asg_min_size        = 3
    asg_max_size        = 6
    app_port            = 8080
    requests_per_target = 500
  }

  assert {
    condition = (
      module.compute.instance_type == "t3.small" &&
      module.compute.min_size == 3 &&
      module.compute.max_size == 6
    )
    error_message = "The dev root must pass instance_type, asg_min_size and asg_max_size to the compute module."
  }

  assert {
    condition     = module.compute.requests_per_target == 500
    error_message = "The dev root must pass requests_per_target to the compute module."
  }

  assert {
    condition     = output.asg_name == "devop2-prod-app" && module.compute.instance_tags["Environment"] == "prod"
    error_message = "The dev root must pass its name prefix and the Environment tag to the compute module."
  }

  assert {
    condition     = strcontains(module.compute.user_data_script, "\nEnvironment=PORT=8080\n") && strcontains(module.compute.user_data_script, "/app/prod/app-")
    error_message = "The dev root must pass app_port and the release of its environment to the compute module."
  }
}

# One instance lives in one Availability Zone. The root rejects it itself,
# so prod, which reuses these files, cannot set it either.
run "rejects_asg_min_size_of_1" {
  command = plan

  variables {
    asg_min_size = 1
  }

  expect_failures = [var.asg_min_size]
}
