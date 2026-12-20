# Runs without AWS credentials: the AWS provider is mocked.

mock_provider "aws" {}

variables {
  name_prefix         = "devop2-test"
  vpc_cidr            = "10.10.0.0/16"
  azs                 = ["ap-southeast-1a", "ap-southeast-1b"]
  public_subnet_cidrs = ["10.10.0.0/24", "10.10.1.0/24"]
}

run "public_network" {
  command = apply

  assert {
    condition     = aws_vpc.this.cidr_block == "10.10.0.0/16" && output.vpc_cidr == "10.10.0.0/16"
    error_message = "The VPC must use the vpc_cidr input."
  }

  assert {
    condition     = aws_vpc.this.enable_dns_support && aws_vpc.this.enable_dns_hostnames
    error_message = "DNS support and DNS hostnames must be enabled; SSM and VPC endpoints need them."
  }

  assert {
    condition     = length(aws_subnet.public) == 2
    error_message = "There must be one public subnet per Availability Zone."
  }

  assert {
    condition = (
      aws_subnet.public["ap-southeast-1a"].cidr_block == "10.10.0.0/24" &&
      aws_subnet.public["ap-southeast-1b"].cidr_block == "10.10.1.0/24"
    )
    error_message = "Each public subnet must get the CIDR block at the same position as its AZ."
  }

  assert {
    condition     = alltrue([for az, subnet in aws_subnet.public : subnet.availability_zone == az])
    error_message = "Each public subnet must be in the Availability Zone of its key."
  }

  assert {
    condition     = alltrue([for subnet in aws_subnet.public : subnet.map_public_ip_on_launch == false])
    error_message = "Public subnets must not assign public IPs automatically; only the ALB and NAT get public addresses."
  }

  assert {
    condition     = alltrue([for subnet in aws_subnet.public : subnet.tags["Tier"] == "public"])
    error_message = "Public subnets must carry the tag Tier = public."
  }

  assert {
    condition = (
      aws_route.public.route_table_id == aws_route_table.public.id &&
      aws_route.public.destination_cidr_block == "0.0.0.0/0" &&
      aws_route.public.gateway_id == aws_internet_gateway.this.id
    )
    error_message = "The public route table must send 0.0.0.0/0 to the internet gateway."
  }

  assert {
    condition = alltrue([
      for az, association in aws_route_table_association.public :
      association.subnet_id == aws_subnet.public[az].id && association.route_table_id == aws_route_table.public.id
    ])
    error_message = "Every public subnet must be associated with the public route table."
  }

  assert {
    condition     = length(aws_route_table_association.public) == 2
    error_message = "Both public subnets must have a route table association."
  }

  assert {
    condition     = length(aws_default_security_group.this.ingress) == 0 && length(aws_default_security_group.this.egress) == 0
    error_message = "The default security group must have no rules."
  }

  assert {
    condition = output.public_subnet_ids == [
      aws_subnet.public["ap-southeast-1a"].id,
      aws_subnet.public["ap-southeast-1b"].id,
    ]
    error_message = "public_subnet_ids must follow the order of azs."
  }
}

run "rejects_single_az" {
  command = plan

  variables {
    azs                 = ["ap-southeast-1a"]
    public_subnet_cidrs = ["10.10.0.0/24"]
  }

  expect_failures = [var.azs]
}

run "rejects_duplicate_azs" {
  command = plan

  variables {
    azs = ["ap-southeast-1a", "ap-southeast-1a"]
  }

  expect_failures = [var.azs]
}

run "rejects_public_cidr_count_mismatch" {
  command = plan

  variables {
    public_subnet_cidrs = ["10.10.0.0/24"]
  }

  expect_failures = [var.public_subnet_cidrs]
}

run "rejects_invalid_vpc_cidr" {
  command = plan

  variables {
    vpc_cidr = "10.10.0.0/33"
  }

  expect_failures = [var.vpc_cidr]
}
