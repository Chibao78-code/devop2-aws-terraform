# QA edge cases for the Task 4 network module (docs/qa/review-task-04.md).
# The AWS provider is mocked, so no credentials are needed. This file has its
# own state: the runs build on each other and never touch the state of
# network.tftest.hcl.

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-1"
    }
  }
}

# Three AZs in the order a, b, c. ap-southeast-1 has three AZs.
variables {
  name_prefix          = "devop2-qa"
  vpc_cidr             = "10.10.0.0/16"
  azs                  = ["ap-southeast-1a", "ap-southeast-1b", "ap-southeast-1c"]
  public_subnet_cidrs  = ["10.10.0.0/24", "10.10.1.0/24", "10.10.2.0/24"]
  private_subnet_cidrs = ["10.10.10.0/24", "10.10.11.0/24", "10.10.12.0/24"]
}

run "three_azs_single_nat" {
  command = apply

  assert {
    condition     = tolist(keys(aws_nat_gateway.this)) == tolist(["ap-southeast-1a"]) && tolist(keys(aws_eip.nat)) == tolist(["ap-southeast-1a"])
    error_message = "With three AZs and single_nat_gateway = true there must be one NAT gateway and one Elastic IP, both in the first AZ."
  }

  assert {
    condition     = aws_nat_gateway.this["ap-southeast-1a"].subnet_id == aws_subnet.public["ap-southeast-1a"].id
    error_message = "The single NAT gateway must sit in the public subnet of the first AZ."
  }

  assert {
    condition = length(aws_route.private) == 3 && alltrue([
      for az, route in aws_route.private :
      route.route_table_id == aws_route_table.private[az].id &&
      route.destination_cidr_block == "0.0.0.0/0" &&
      route.nat_gateway_id == aws_nat_gateway.this["ap-southeast-1a"].id
    ])
    error_message = "All three private route tables must send 0.0.0.0/0 to the single NAT gateway."
  }

  assert {
    condition = (
      aws_subnet.private["ap-southeast-1a"].cidr_block == "10.10.10.0/24" &&
      aws_subnet.private["ap-southeast-1b"].cidr_block == "10.10.11.0/24" &&
      aws_subnet.private["ap-southeast-1c"].cidr_block == "10.10.12.0/24"
    )
    error_message = "Each of the three private subnets must get the CIDR block at the same position as its AZ."
  }

  assert {
    condition = length(aws_route_table_association.private) == 3 && alltrue([
      for az, association in aws_route_table_association.private :
      association.subnet_id == aws_subnet.private[az].id && association.route_table_id == aws_route_table.private[az].id
    ])
    error_message = "Each of the three private subnets must use the private route table of its own AZ."
  }

  assert {
    condition = aws_vpc_endpoint.s3.route_table_ids == toset([
      aws_route_table.private["ap-southeast-1a"].id,
      aws_route_table.private["ap-southeast-1b"].id,
      aws_route_table.private["ap-southeast-1c"].id,
    ])
    error_message = "The S3 endpoint must be attached to all three private route tables and to no other route table."
  }

  assert {
    condition = (
      length(output.private_subnet_ids) == 3 &&
      length(output.private_route_table_ids) == 3 &&
      output.nat_gateway_ids == [aws_nat_gateway.this["ap-southeast-1a"].id]
    )
    error_message = "The outputs must list three private subnets, three private route tables and the single NAT gateway."
  }
}

# Subnets and route tables are keyed by AZ, so listing the AZs (and both CIDR
# lists) in another order must not replace any of them, and every list output
# must follow the new order. With a single NAT gateway, the NAT gateway follows
# azs[0], so it moves to ap-southeast-1c (see docs/qa/review-task-04.md).
run "reordered_azs_single_nat" {
  command = apply

  variables {
    azs                  = ["ap-southeast-1c", "ap-southeast-1b", "ap-southeast-1a"]
    public_subnet_cidrs  = ["10.10.2.0/24", "10.10.1.0/24", "10.10.0.0/24"]
    private_subnet_cidrs = ["10.10.12.0/24", "10.10.11.0/24", "10.10.10.0/24"]
  }

  assert {
    condition = (
      tolist(output.public_subnet_ids) == tolist(reverse(run.three_azs_single_nat.public_subnet_ids)) &&
      tolist(output.private_subnet_ids) == tolist(reverse(run.three_azs_single_nat.private_subnet_ids)) &&
      tolist(output.private_route_table_ids) == tolist(reverse(run.three_azs_single_nat.private_route_table_ids))
    )
    error_message = "Reordering azs must keep every subnet and private route table (same IDs), and the list outputs must follow the new order of azs."
  }

  assert {
    condition = (
      aws_subnet.public["ap-southeast-1c"].cidr_block == "10.10.2.0/24" &&
      aws_subnet.private["ap-southeast-1c"].cidr_block == "10.10.12.0/24" &&
      aws_subnet.private["ap-southeast-1a"].cidr_block == "10.10.10.0/24"
    )
    error_message = "Each subnet must keep the CIDR block of its AZ when the lists are reordered together."
  }

  assert {
    condition     = tolist(keys(aws_nat_gateway.this)) == tolist(["ap-southeast-1c"]) && tolist(keys(aws_eip.nat)) == tolist(["ap-southeast-1c"])
    error_message = "With single_nat_gateway = true the NAT gateway and its Elastic IP must be in the new azs[0] (ap-southeast-1c)."
  }

  assert {
    condition = alltrue([
      for route in aws_route.private : route.nat_gateway_id == aws_nat_gateway.this["ap-southeast-1c"].id
    ])
    error_message = "Every private route table must use the NAT gateway in the new azs[0]."
  }

  assert {
    condition     = output.s3_endpoint_id == run.three_azs_single_nat.s3_endpoint_id
    error_message = "Reordering azs must not replace the S3 endpoint."
  }
}

# Changing the layout only adds NAT gateways and Elastic IPs and changes routes
# (ADR 0003): the subnets, the private route tables, the S3 endpoint and the
# NAT gateway that already exists stay. azs is back in the order a, b, c.
run "three_azs_nat_per_az" {
  command = apply

  variables {
    single_nat_gateway = false
  }

  assert {
    condition     = length(aws_nat_gateway.this) == 3 && length(aws_eip.nat) == 3
    error_message = "With three AZs and single_nat_gateway = false there must be three NAT gateways and three Elastic IPs."
  }

  assert {
    condition = alltrue([
      for az in ["ap-southeast-1a", "ap-southeast-1b", "ap-southeast-1c"] :
      aws_nat_gateway.this[az].subnet_id == aws_subnet.public[az].id &&
      aws_nat_gateway.this[az].allocation_id == aws_eip.nat[az].allocation_id &&
      aws_route.private[az].nat_gateway_id == aws_nat_gateway.this[az].id
    ])
    error_message = "Each AZ must have its own NAT gateway in its public subnet, and its private route table must use that NAT gateway."
  }

  assert {
    condition = output.nat_gateway_ids == [
      aws_nat_gateway.this["ap-southeast-1a"].id,
      aws_nat_gateway.this["ap-southeast-1b"].id,
      aws_nat_gateway.this["ap-southeast-1c"].id,
    ]
    error_message = "nat_gateway_ids must follow the order of azs."
  }

  assert {
    condition = (
      output.private_subnet_ids == run.three_azs_single_nat.private_subnet_ids &&
      output.private_route_table_ids == run.three_azs_single_nat.private_route_table_ids &&
      output.s3_endpoint_id == run.three_azs_single_nat.s3_endpoint_id
    )
    error_message = "Changing the NAT layout must not replace the subnets, the private route tables or the S3 endpoint (ADR 0003)."
  }

  assert {
    condition     = aws_nat_gateway.this["ap-southeast-1c"].id == run.reordered_azs_single_nat.nat_gateway_ids[0]
    error_message = "The NAT gateway that already exists (ap-southeast-1c) must be kept when the layout changes."
  }
}

# With one NAT gateway per AZ every resource is keyed by AZ, so listing the AZs
# in another order replaces nothing, and nat_gateway_ids follows the new order.
run "reordered_azs_nat_per_az" {
  command = apply

  variables {
    azs                  = ["ap-southeast-1c", "ap-southeast-1b", "ap-southeast-1a"]
    public_subnet_cidrs  = ["10.10.2.0/24", "10.10.1.0/24", "10.10.0.0/24"]
    private_subnet_cidrs = ["10.10.12.0/24", "10.10.11.0/24", "10.10.10.0/24"]
    single_nat_gateway   = false
  }

  assert {
    condition     = tolist(output.nat_gateway_ids) == tolist(reverse(run.three_azs_nat_per_az.nat_gateway_ids))
    error_message = "With one NAT gateway per AZ, reordering azs must keep every NAT gateway (same IDs), and nat_gateway_ids must follow the new order of azs."
  }

  assert {
    condition = alltrue([
      for az in ["ap-southeast-1a", "ap-southeast-1b", "ap-southeast-1c"] :
      aws_route.private[az].nat_gateway_id == aws_nat_gateway.this[az].id
    ])
    error_message = "Each private route table must still use the NAT gateway in its own AZ."
  }
}

# The mock above pins the Region to ap-southeast-1, the same Region that
# network.tftest.hcl expects, so a hard-coded Region would also pass there.
# This run reads another Region.
run "s3_endpoint_follows_provider_region" {
  command = plan

  override_data {
    target = data.aws_region.current
    values = {
      region = "eu-west-1"
    }
  }

  assert {
    condition     = aws_vpc_endpoint.s3.service_name == "com.amazonaws.eu-west-1.s3"
    error_message = "The S3 endpoint service name must use the Region of the provider configuration."
  }
}

# network.tftest.hcl rejects invalid VPC and private CIDR blocks. This run
# covers the same validation for the public subnets.
run "rejects_invalid_public_cidr" {
  command = plan

  variables {
    # The prefix length is missing.
    public_subnet_cidrs = ["10.10.0.0/24", "10.10.1.0/24", "10.10.2.0"]
  }

  expect_failures = [var.public_subnet_cidrs]
}
