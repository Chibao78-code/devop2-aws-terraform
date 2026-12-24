# Checks that the prod root, built from the same root files as dev, gets the
# prod inputs from terraform.tfvars (docs/conventions.md, "Environments and
# IP plan"). It reads module outputs only, because a root test cannot read
# the resources inside a module. The AWS provider is mocked and override_data
# replaces the SSM parameters and the AMI, so no credentials are needed. The
# archive provider runs for real and writes the zip into envs/prod/build/
# (ignored by Git).
#
# 123456789012 is the example account ID of the AWS documentation, not a real
# account.

mock_provider "aws" {
  # The network module reads the Region for the S3 endpoint service name.
  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-1"
    }
  }

  # The app-iam module builds ARNs from the partition, and the provider
  # rejects a policy ARN with a random partition.
  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }

  # Under command = apply the provider checks the ARNs that the listener and
  # the group receive, and the launch template ID that the group receives.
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

# The alarms notify the topic that bootstrap/ creates (Task 12). Its ARN
# contains the account ID, so the root reads it by name.
override_data {
  target = data.aws_sns_topic.alerts
  values = {
    arn = "arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts"
  }
}

# The release and the instance role read the artifacts bucket name from the
# parameter that bootstrap/ creates.
override_data {
  target = data.aws_ssm_parameter.artifacts_bucket
  values = {
    name           = "/devop2/artifacts-bucket-name"
    type           = "String"
    insecure_value = "devop2-artifacts-abc123"
  }
}

# The compute module needs a valid AMI ID and the root volume of that AMI.
override_data {
  target = data.aws_ssm_parameter.ami
  values = {
    insecure_value = "ami-0123456789abcdef0"
  }
}

# Task 14: the permissions boundary that bootstrap/ creates, found by name
# because its ARN contains the account ID.
override_data {
  target = data.aws_iam_policy.workload_boundary
  values = {
    arn = "arn:aws:iam::123456789012:policy/devop2-workload-boundary"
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

run "prod_network" {
  command = plan

  assert {
    condition     = var.environment == "prod"
    error_message = "The prod root must set environment = \"prod\"."
  }

  assert {
    condition     = var.region == "ap-southeast-1" && var.azs == tolist(["ap-southeast-1a", "ap-southeast-1b"])
    error_message = "prod must use ap-southeast-1 with ap-southeast-1a and ap-southeast-1b, in that order, like dev."
  }

  assert {
    condition     = module.network.vpc_cidr == "10.20.0.0/16" && output.vpc_cidr == "10.20.0.0/16"
    error_message = "prod must use the VPC CIDR 10.20.0.0/16 from docs/conventions.md."
  }

  # Read from the subnets inside the network module, so a list passed to the
  # wrong module input fails too.
  assert {
    condition     = module.network.public_subnet_cidr_blocks == ["10.20.0.0/24", "10.20.1.0/24"]
    error_message = "The public subnets of prod must be 10.20.0.0/24 and 10.20.1.0/24 (docs/conventions.md)."
  }

  assert {
    condition     = module.network.private_subnet_cidr_blocks == ["10.20.10.0/24", "10.20.11.0/24"]
    error_message = "The private subnets of prod must be 10.20.10.0/24 and 10.20.11.0/24 (docs/conventions.md)."
  }

  assert {
    condition     = var.single_nat_gateway == false
    error_message = "prod must set single_nat_gateway = false: one NAT gateway per Availability Zone (ADR 0003)."
  }

  assert {
    condition = (
      length(module.network.nat_gateway_ids) == 2 &&
      length(output.nat_gateway_ids) == 2 &&
      length(module.network.private_route_table_ids) == 2
    )
    error_message = "prod must have 2 NAT gateways, one per Availability Zone, and one private route table per zone."
  }
}

# NAT gateway IDs are unknown under plan. Under apply the mock gives each one
# an ID, so two different IDs show two gateways, not one listed twice. That
# each private route table uses the gateway of its own zone is checked in
# modules/network (run nat_per_az), because the routes are inside the module.
run "prod_nat_gateways_are_two_different_gateways" {
  command = apply

  assert {
    condition     = length(distinct(module.network.nat_gateway_ids)) == 2
    error_message = "prod must have 2 different NAT gateways."
  }
}

run "prod_alb" {
  command = plan

  assert {
    condition     = var.alb_deletion_protection == true
    error_message = "prod must set alb_deletion_protection = true in terraform.tfvars."
  }

  # Read from the load balancer inside the module.
  assert {
    condition     = module.alb.deletion_protection == true
    error_message = "The load balancer of prod must have deletion protection on."
  }

  assert {
    condition     = var.app_port == 3000 && module.alb.app_port == 3000 && module.security.app_port == 3000
    error_message = "prod must use app_port 3000 for the target group and the security group rules (docs/conventions.md)."
  }
}

run "prod_compute" {
  command = plan

  # Read from the launch template, the group and the scaling policy inside
  # the compute module.
  assert {
    condition     = module.compute.instance_type == "t3.small"
    error_message = "prod must use t3.small (docs/conventions.md)."
  }

  assert {
    condition     = module.compute.min_size == 2 && module.compute.max_size == 6
    error_message = "The group of prod must have 2 to 6 instances (docs/conventions.md)."
  }

  assert {
    condition     = module.compute.requests_per_target == 500
    error_message = "prod must scale at 500 requests per instance per minute (docs/conventions.md)."
  }
}

run "prod_release_and_role" {
  command = plan

  assert {
    condition     = can(regex("^app/prod/app-[0-9a-f]{12}\\.zip$", output.artifact_key)) && output.artifact_key == module.release.artifact_key
    error_message = "The release of prod must be app/prod/app-<12 hex characters>.zip."
  }

  assert {
    condition     = module.app_iam.artifacts_read_arn == "arn:aws:s3:::devop2-artifacts-abc123/app/prod/*"
    error_message = "The role of prod must read only app/prod/* in the artifacts bucket."
  }

  # The instances download the release that the role may read.
  assert {
    condition     = strcontains(module.compute.user_data_script, "'s3://devop2-artifacts-abc123/${module.release.artifact_key}'")
    error_message = "The boot script of prod must download the prod release."
  }

  # The deployment role of prod may create devop2-prod-* roles only with this
  # boundary (Task 14).
  assert {
    condition     = module.app_iam.permissions_boundary_arn == "arn:aws:iam::123456789012:policy/devop2-workload-boundary"
    error_message = "The app role of prod must carry the boundary devop2-workload-boundary that the root reads by name."
  }
}

run "prod_names_and_tags" {
  command = plan

  assert {
    condition     = local.name_prefix == "devop2-prod"
    error_message = "Resource names in prod must start with devop2-prod (devop2-<env>-<component>)."
  }

  assert {
    condition = (
      output.asg_name == "devop2-prod-app" &&
      output.app_role_name == "devop2-prod-app" &&
      output.app_instance_profile_name == "devop2-prod-app" &&
      module.compute.scaling_policy_name == "devop2-prod-app-requests-per-target"
    )
    error_message = "The group, the role, the instance profile and the scaling policy of prod must be named devop2-prod-app..."
  }

  assert {
    condition = (
      local.tags["Environment"] == "prod" &&
      module.compute.instance_tags["Environment"] == "prod" &&
      module.compute.instance_tags["Name"] == "devop2-prod-app"
    )
    error_message = "The instances of prod must get Environment = prod and Name = devop2-prod-app."
  }
}

# Task 12: the four alarms of prod, on the prod load balancer and group, all
# notifying the shared topic devop2-alerts.
run "prod_alarms" {
  command = apply

  assert {
    condition = output.alarm_names == {
      low_healthy_hosts = "devop2-prod-low-healthy-hosts"
      target_5xx        = "devop2-prod-target-5xx"
      elb_5xx           = "devop2-prod-elb-5xx"
      cpu_high          = "devop2-prod-cpu-high"
    }
    error_message = "The four alarm names of prod must start with devop2-prod-."
  }

  assert {
    condition = alltrue([
      for a in module.monitoring.alarms :
      a.alarm_actions == toset(["arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts"]) &&
      a.ok_actions == toset(["arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts"])
    ])
    error_message = "Every alarm of prod must send ALARM and OK to devop2-alerts."
  }

  assert {
    condition = (
      module.monitoring.alarms["elb_5xx"].dimensions["LoadBalancer"] == "app/devop2-prod-alb/0123456789abcdef" &&
      module.monitoring.alarms["low_healthy_hosts"].dimensions["TargetGroup"] == "targetgroup/devop2-prod-app/fedcba9876543210" &&
      module.monitoring.alarms["cpu_high"].dimensions["AutoScalingGroupName"] == "devop2-prod-app"
    )
    error_message = "The alarms of prod must watch the prod load balancer, target group and group."
  }

  # prod keeps at least asg_min_size (2) healthy targets.
  assert {
    condition = (
      module.monitoring.alarms["low_healthy_hosts"].comparison_operator == "LessThanThreshold" &&
      module.monitoring.alarms["low_healthy_hosts"].threshold == var.asg_min_size &&
      module.monitoring.alarms["low_healthy_hosts"].threshold == 2
    )
    error_message = "The low-healthy-hosts alarm of prod must fire below asg_min_size (2) healthy targets."
  }
}
