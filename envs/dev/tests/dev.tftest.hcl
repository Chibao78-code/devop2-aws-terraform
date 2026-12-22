# Checks that the dev root wires the modules with the dev inputs from
# terraform.tfvars. The AWS provider is mocked, so no credentials are needed.

mock_provider "aws" {
  # The network module reads the Region for the S3 endpoint service name.
  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-1"
    }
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

# Under command = plan the VPC ID is unknown, so any wiring would pass.
# command = apply gives the VPC a mock ID that the security groups must carry
# (docs/qa/review-task-05.md, R5-02).
run "security_groups_use_the_dev_vpc" {
  command = apply

  assert {
    condition     = module.security.vpc_id == module.network.vpc_id
    error_message = "The dev root must pass the VPC ID of the network module to the security module."
  }
}
