# Checks that the dev root wires the modules with the dev inputs from
# terraform.tfvars. The AWS provider is mocked, so no credentials are needed.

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

  # Under command = apply the provider checks that the listener receives real
  # ARNs, so the mock sets ARNs in the AWS format. 123456789012 is the example
  # account ID of the AWS documentation, not a real account.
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

  # The Auto Scaling Group checks that it receives a launch template ID in
  # the AWS format.
  mock_resource "aws_launch_template" {
    defaults = {
      id = "lt-0123456789abcdef0"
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

# The release module reads the artifacts bucket name from this parameter
# (Task 7). A fixed value instead of a random mock string.
override_data {
  target = data.aws_ssm_parameter.artifacts_bucket
  values = {
    insecure_value = "devop2-artifacts-abc123"
  }
}

# The compute module (Task 9) needs a valid AMI ID and the root volume of
# that AMI.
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

run "dev_network" {
  command = plan

  assert {
    condition     = module.network.vpc_cidr == "10.10.0.0/16"
    error_message = "dev must use the VPC CIDR 10.10.0.0/16 from docs/conventions.md."
  }

  assert {
    condition     = length(module.network.public_subnet_ids) == 2
    error_message = "dev must have one public subnet in each of the two Availability Zones."
  }

  assert {
    condition     = var.environment == "dev"
    error_message = "The dev root must set environment = \"dev\"."
  }

  assert {
    condition     = var.azs == tolist(["ap-southeast-1a", "ap-southeast-1b"])
    error_message = "dev must use ap-southeast-1a and ap-southeast-1b, in that order."
  }

  assert {
    condition     = var.public_subnet_cidrs == tolist(["10.10.0.0/24", "10.10.1.0/24"])
    error_message = "dev public subnets must follow the IP plan in docs/conventions.md."
  }

  assert {
    condition     = var.private_subnet_cidrs == tolist(["10.10.10.0/24", "10.10.11.0/24"])
    error_message = "dev private subnets must follow the IP plan in docs/conventions.md."
  }

  # The two asserts above read terraform.tfvars. These two read the CIDR blocks
  # of the subnets inside the network module, so they also fail when main.tf
  # passes a list to the wrong module input, for example public and private
  # swapped (docs/qa/review-task-04.md, R4-01).
  assert {
    condition     = module.network.public_subnet_cidr_blocks == ["10.10.0.0/24", "10.10.1.0/24"]
    error_message = "The public subnets in the network module must use the dev IP plan in docs/conventions.md: 10.10.0.0/24 and 10.10.1.0/24."
  }

  assert {
    condition     = module.network.private_subnet_cidr_blocks == ["10.10.10.0/24", "10.10.11.0/24"]
    error_message = "The private subnets in the network module must use the dev IP plan in docs/conventions.md: 10.10.10.0/24 and 10.10.11.0/24."
  }

  assert {
    condition     = var.single_nat_gateway == true
    error_message = "dev must share one NAT gateway between the Availability Zones to save cost (ADR 0003)."
  }

  assert {
    condition     = length(module.network.private_subnet_ids) == 2
    error_message = "dev must have one private subnet in each of the two Availability Zones."
  }

  assert {
    condition     = length(module.network.nat_gateway_ids) == 1
    error_message = "dev must have exactly one NAT gateway."
  }

  assert {
    condition     = local.name_prefix == "devop2-dev"
    error_message = "Resource names in dev must start with devop2-dev (devop2-<env>-<component>)."
  }

  assert {
    condition     = output.vpc_cidr == "10.10.0.0/16" && length(output.public_subnet_ids) == 2
    error_message = "The root must output the VPC CIDR and both public subnet IDs."
  }

  assert {
    condition = (
      length(output.private_subnet_ids) == 2 &&
      length(output.private_route_table_ids) == 2 &&
      length(output.nat_gateway_ids) == 1
    )
    error_message = "The root must output both private subnet IDs, both private route table IDs and the single NAT gateway ID."
  }
}

run "dev_security" {
  command = plan

  assert {
    condition     = var.app_port == 3000
    error_message = "dev must set app_port = 3000 in terraform.tfvars (docs/conventions.md)."
  }

  # Reads the port of the app ingress rule inside the security module, so it
  # also fails when main.tf does not pass var.app_port to the module and the
  # module default is used instead.
  assert {
    condition     = module.security.app_port == var.app_port
    error_message = "The security module must receive app_port from the dev root."
  }
}

# The module default is also 3000, so the run above cannot tell a missing
# app_port argument from a passed one. This run uses another port.
run "root_passes_app_port_to_security_module" {
  command = plan

  variables {
    app_port = 8080
  }

  assert {
    condition     = module.security.app_port == 8080
    error_message = "The dev root must pass var.app_port to the security module."
  }
}

run "dev_alb" {
  command = plan

  assert {
    condition     = var.alb_deletion_protection == false
    error_message = "dev must set alb_deletion_protection = false in terraform.tfvars, so the environment can be torn down at the end of a session."
  }

  # Read from the load balancer inside the module, so it also fails when
  # main.tf passes another value than var.alb_deletion_protection.
  assert {
    condition     = module.alb.deletion_protection == false
    error_message = "The load balancer in dev must have deletion protection off."
  }

  assert {
    condition     = module.alb.app_port == var.app_port && module.alb.app_port == module.security.app_port
    error_message = "The target group must use the same app_port as the security group rules."
  }
}

# dev uses false and 3000, so the run above cannot tell a hard-coded value
# from a passed one. prod (Task 11) reuses these files with true.
run "root_passes_inputs_to_alb_module" {
  command = plan

  variables {
    alb_deletion_protection = true
    app_port                = 8080
  }

  assert {
    condition     = module.alb.deletion_protection == true
    error_message = "The dev root must pass var.alb_deletion_protection to the alb module."
  }

  assert {
    condition     = module.alb.app_port == 8080 && module.security.app_port == 8080
    error_message = "The dev root must pass var.app_port to both the alb and the security module."
  }
}

# Under command = plan the VPC ID is unknown, so any wiring would pass.
# command = apply gives the VPC a mock ID that the security groups must carry
# (docs/qa/review-task-05.md, R5-02).
run "security_groups_use_the_dev_vpc" {
  command = apply

  assert {
    condition     = module.security.vpc_id == module.network.vpc_id
    error_message = "The dev root must pass the VPC ID of the network module to the security module."
  }

  # Same check for the target group of the alb module
  # (docs/qa/review-task-06.md, R6-02).
  assert {
    condition     = module.alb.vpc_id == module.network.vpc_id
    error_message = "The dev root must pass the VPC ID of the network module to the alb module."
  }
}

# An explicit null must fail in the root too, not reach the load balancer
# (docs/qa/review-task-06.md, R6-01).
run "rejects_null_alb_deletion_protection" {
  command = plan

  variables {
    alb_deletion_protection = null
  }

  expect_failures = [var.alb_deletion_protection]
}

# Subnet and security group IDs are unknown under plan, so this run uses
# command = apply and compares the mock IDs.
run "alb_uses_public_subnets_and_alb_security_group" {
  command = apply

  assert {
    condition     = module.alb.subnet_ids == toset(module.network.public_subnet_ids)
    error_message = "The load balancer must use exactly the public subnets of the network module."
  }

  assert {
    condition     = module.alb.security_group_ids == toset([module.security.alb_sg_id])
    error_message = "The load balancer must have only the load balancer security group of the security module."
  }

  assert {
    condition     = output.alb_dns_name == module.alb.alb_dns_name
    error_message = "The root must output the DNS name of the load balancer."
  }
}
