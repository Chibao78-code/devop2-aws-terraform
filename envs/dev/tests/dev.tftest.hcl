# Checks that the dev root wires the modules with the dev inputs from
# terraform.tfvars. The AWS provider is mocked, so no credentials are needed.

mock_provider "aws" {}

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
    condition     = local.name_prefix == "devop2-dev"
    error_message = "Resource names in dev must start with devop2-dev (devop2-<env>-<component>)."
  }

  assert {
    condition     = output.vpc_cidr == "10.10.0.0/16" && length(output.public_subnet_ids) == 2
    error_message = "The root must output the VPC CIDR and both public subnet IDs."
  }
}
