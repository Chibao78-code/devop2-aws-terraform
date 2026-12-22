# Runs without AWS credentials: the AWS provider is mocked.

mock_provider "aws" {
  # The S3 endpoint builds its service name from the Region of the provider.
  # A mocked data source returns a random string, so pin the Region here.
  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-1"
    }
  }
}

variables {
  name_prefix          = "devop2-test"
  vpc_cidr             = "10.10.0.0/16"
  azs                  = ["ap-southeast-1a", "ap-southeast-1b"]
  public_subnet_cidrs  = ["10.10.0.0/24", "10.10.1.0/24"]
  private_subnet_cidrs = ["10.10.10.0/24", "10.10.11.0/24"]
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

  assert {
    condition     = output.public_subnet_cidr_blocks == ["10.10.0.0/24", "10.10.1.0/24"]
    error_message = "public_subnet_cidr_blocks must list the CIDR blocks of the public subnets in the order of azs."
  }
}

run "private_subnets" {
  command = apply

  assert {
    condition     = length(aws_subnet.private) == 2
    error_message = "There must be one private subnet per Availability Zone."
  }

  assert {
    condition = (
      aws_subnet.private["ap-southeast-1a"].cidr_block == "10.10.10.0/24" &&
      aws_subnet.private["ap-southeast-1b"].cidr_block == "10.10.11.0/24"
    )
    error_message = "Each private subnet must get the CIDR block at the same position as its AZ."
  }

  assert {
    condition = alltrue([
      for az, subnet in aws_subnet.private :
      subnet.availability_zone == az && subnet.vpc_id == aws_vpc.this.id
    ])
    error_message = "Each private subnet must be in the VPC and in the Availability Zone of its key."
  }

  assert {
    condition     = alltrue([for subnet in aws_subnet.private : subnet.map_public_ip_on_launch == false])
    error_message = "Private subnets must never assign public IPs; the app servers stay unreachable from the internet."
  }

  assert {
    condition     = alltrue([for subnet in aws_subnet.private : subnet.tags["Tier"] == "private"])
    error_message = "Private subnets must carry the tag Tier = private."
  }

  assert {
    condition = (
      aws_subnet.private["ap-southeast-1a"].tags["Name"] == "devop2-test-private-ap-southeast-1a" &&
      aws_subnet.private["ap-southeast-1b"].tags["Name"] == "devop2-test-private-ap-southeast-1b"
    )
    error_message = "Private subnets must be named <name_prefix>-private-<az>."
  }

  assert {
    condition = length(aws_route_table.private) == 2 && alltrue([
      for az, route_table in aws_route_table.private :
      route_table.vpc_id == aws_vpc.this.id && route_table.tags["Name"] == "devop2-test-private-${az}"
    ])
    error_message = "There must be one private route table per Availability Zone, in the VPC, named <name_prefix>-private-<az>."
  }

  assert {
    condition = length(aws_route_table_association.private) == 2 && alltrue([
      for az, association in aws_route_table_association.private :
      association.subnet_id == aws_subnet.private[az].id && association.route_table_id == aws_route_table.private[az].id
    ])
    error_message = "Each private subnet must be associated with the private route table of its own AZ."
  }

  assert {
    condition     = alltrue([for route in aws_route.private : route.gateway_id == null])
    error_message = "Private route tables must not route to the internet gateway."
  }

  assert {
    condition = output.private_subnet_ids == [
      aws_subnet.private["ap-southeast-1a"].id,
      aws_subnet.private["ap-southeast-1b"].id,
    ]
    error_message = "private_subnet_ids must follow the order of azs."
  }

  assert {
    condition = output.private_route_table_ids == [
      aws_route_table.private["ap-southeast-1a"].id,
      aws_route_table.private["ap-southeast-1b"].id,
    ]
    error_message = "private_route_table_ids must follow the order of azs."
  }

  assert {
    condition     = output.private_subnet_cidr_blocks == ["10.10.10.0/24", "10.10.11.0/24"]
    error_message = "private_subnet_cidr_blocks must list the CIDR blocks of the private subnets in the order of azs."
  }
}

# single_nat_gateway is not set, so this run also checks the default (true).
run "single_nat" {
  command = apply

  assert {
    condition     = length(aws_nat_gateway.this) == 1 && length(aws_eip.nat) == 1
    error_message = "By default (single_nat_gateway = true) there must be exactly one NAT gateway and one Elastic IP."
  }

  assert {
    condition     = aws_nat_gateway.this["ap-southeast-1a"].subnet_id == aws_subnet.public["ap-southeast-1a"].id
    error_message = "The single NAT gateway must be in the public subnet of the first AZ (ap-southeast-1a)."
  }

  assert {
    condition = (
      aws_nat_gateway.this["ap-southeast-1a"].allocation_id == aws_eip.nat["ap-southeast-1a"].allocation_id &&
      aws_eip.nat["ap-southeast-1a"].domain == "vpc"
    )
    error_message = "The NAT gateway must use the Elastic IP of its AZ, allocated for use in a VPC."
  }

  assert {
    condition     = alltrue([for nat in aws_nat_gateway.this : nat.connectivity_type == "public"])
    error_message = "Every NAT gateway must set connectivity_type = \"public\"; the private subnets reach the internet through it."
  }

  assert {
    condition = (
      aws_nat_gateway.this["ap-southeast-1a"].tags["Name"] == "devop2-test-nat-ap-southeast-1a" &&
      aws_eip.nat["ap-southeast-1a"].tags["Name"] == "devop2-test-nat-ap-southeast-1a"
    )
    error_message = "The NAT gateway and its Elastic IP must be named <name_prefix>-nat-<az>."
  }

  assert {
    condition = length(aws_route.private) == 2 && alltrue([
      for az, route in aws_route.private :
      route.route_table_id == aws_route_table.private[az].id &&
      route.destination_cidr_block == "0.0.0.0/0" &&
      route.nat_gateway_id == aws_nat_gateway.this["ap-southeast-1a"].id
    ])
    error_message = "Both private route tables must send 0.0.0.0/0 to the single NAT gateway."
  }

  assert {
    condition     = output.nat_gateway_ids == [aws_nat_gateway.this["ap-southeast-1a"].id]
    error_message = "nat_gateway_ids must contain only the single NAT gateway."
  }
}

run "s3_endpoint" {
  command = apply

  assert {
    condition     = aws_vpc_endpoint.s3.vpc_endpoint_type == "Gateway" && aws_vpc_endpoint.s3.vpc_id == aws_vpc.this.id
    error_message = "The S3 endpoint must be a Gateway endpoint in the VPC."
  }

  assert {
    condition     = aws_vpc_endpoint.s3.service_name == "com.amazonaws.ap-southeast-1.s3"
    error_message = "The S3 endpoint must use the S3 service in the Region of the provider."
  }

  assert {
    condition = aws_vpc_endpoint.s3.route_table_ids == toset([
      aws_route_table.private["ap-southeast-1a"].id,
      aws_route_table.private["ap-southeast-1b"].id,
    ])
    error_message = "The S3 endpoint must be attached to both private route tables and to no other route table."
  }

  assert {
    condition     = !contains(aws_vpc_endpoint.s3.route_table_ids, aws_route_table.public.id)
    error_message = "The S3 endpoint must not be attached to the public route table."
  }

  assert {
    condition     = aws_vpc_endpoint.s3.tags["Name"] == "devop2-test-s3"
    error_message = "The S3 endpoint must be named <name_prefix>-s3."
  }

  assert {
    condition     = output.s3_endpoint_id == aws_vpc_endpoint.s3.id
    error_message = "s3_endpoint_id must be the ID of the S3 endpoint."
  }
}

run "nat_per_az" {
  command = apply

  variables {
    single_nat_gateway = false
  }

  assert {
    condition     = length(aws_nat_gateway.this) == 2 && length(aws_eip.nat) == 2
    error_message = "With single_nat_gateway = false there must be one NAT gateway and one Elastic IP per AZ."
  }

  assert {
    condition = alltrue([
      for az in ["ap-southeast-1a", "ap-southeast-1b"] :
      aws_nat_gateway.this[az].subnet_id == aws_subnet.public[az].id &&
      aws_nat_gateway.this[az].allocation_id == aws_eip.nat[az].allocation_id
    ])
    error_message = "Each NAT gateway must be in the public subnet of its own AZ and use the Elastic IP of that AZ."
  }

  assert {
    condition     = alltrue([for nat in aws_nat_gateway.this : nat.connectivity_type == "public"])
    error_message = "Every NAT gateway must set connectivity_type = \"public\"; the private subnets reach the internet through it."
  }

  assert {
    condition = alltrue([
      for az in ["ap-southeast-1a", "ap-southeast-1b"] :
      aws_route.private[az].route_table_id == aws_route_table.private[az].id &&
      aws_route.private[az].destination_cidr_block == "0.0.0.0/0" &&
      aws_route.private[az].nat_gateway_id == aws_nat_gateway.this[az].id
    ])
    error_message = "Each private route table must send 0.0.0.0/0 to the NAT gateway in its own AZ."
  }

  assert {
    condition = output.nat_gateway_ids == [
      aws_nat_gateway.this["ap-southeast-1a"].id,
      aws_nat_gateway.this["ap-southeast-1b"].id,
    ]
    error_message = "nat_gateway_ids must follow the order of azs."
  }
}

# The AZs above are already in alphabetical order, so the runs above cannot
# tell an output in the order of azs from an output sorted by AZ name. This
# run lists the AZs and both CIDR lists in reverse.
run "cidr_block_outputs_follow_azs_order" {
  command = plan

  variables {
    azs                  = ["ap-southeast-1b", "ap-southeast-1a"]
    public_subnet_cidrs  = ["10.10.1.0/24", "10.10.0.0/24"]
    private_subnet_cidrs = ["10.10.11.0/24", "10.10.10.0/24"]
  }

  assert {
    condition = (
      output.public_subnet_cidr_blocks == ["10.10.1.0/24", "10.10.0.0/24"] &&
      output.private_subnet_cidr_blocks == ["10.10.11.0/24", "10.10.10.0/24"]
    )
    error_message = "public_subnet_cidr_blocks and private_subnet_cidr_blocks must follow the order of azs, not the alphabetical order of the AZ names."
  }
}

run "rejects_single_az" {
  command = plan

  variables {
    azs                  = ["ap-southeast-1a"]
    public_subnet_cidrs  = ["10.10.0.0/24"]
    private_subnet_cidrs = ["10.10.10.0/24"]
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

run "rejects_private_cidr_count_mismatch" {
  command = plan

  variables {
    private_subnet_cidrs = ["10.10.10.0/24"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

run "rejects_invalid_private_cidr" {
  command = plan

  variables {
    # The prefix length is missing.
    private_subnet_cidrs = ["10.10.10.0/24", "10.10.11.0"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

run "rejects_invalid_vpc_cidr" {
  command = plan

  variables {
    vpc_cidr = "10.10.0.0/33"
  }

  expect_failures = [var.vpc_cidr]
}

# Every CIDR input must be an IPv4 block written with its network address. The
# module used to accept IPv6 blocks and blocks with host bits set, and only the
# AWS provider stopped them, with an error that pointed to main.tf instead of
# the input (docs/qa/review-task-04.md, R4-03).
run "rejects_ipv6_vpc_cidr" {
  command = plan

  variables {
    vpc_cidr = "2001:db8::/56"
  }

  expect_failures = [var.vpc_cidr]
}

run "rejects_vpc_cidr_with_host_bits" {
  command = plan

  variables {
    # Host bits set: the network address of this block is 10.10.0.0/16.
    vpc_cidr = "10.10.0.5/16"
  }

  expect_failures = [var.vpc_cidr]
}

run "rejects_ipv6_public_cidr" {
  command = plan

  variables {
    public_subnet_cidrs = ["10.10.0.0/24", "2001:db8:0:1::/64"]
  }

  expect_failures = [var.public_subnet_cidrs]
}

run "rejects_public_cidr_with_host_bits" {
  command = plan

  variables {
    # Host bits set: the network address of this block is 10.10.1.0/24.
    public_subnet_cidrs = ["10.10.0.0/24", "10.10.1.5/24"]
  }

  expect_failures = [var.public_subnet_cidrs]
}

run "rejects_ipv6_private_cidr" {
  command = plan

  variables {
    private_subnet_cidrs = ["10.10.10.0/24", "2001:db8::/64"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

run "rejects_private_cidr_with_host_bits" {
  command = plan

  variables {
    # Host bits set: the network address of this block is 10.10.10.0/24.
    private_subnet_cidrs = ["10.10.10.5/24", "10.10.11.0/24"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

# Every subnet CIDR block must be inside vpc_cidr, and no two subnet blocks may
# overlap. Without these rules only AWS rejects such subnets, during the
# deployment, when the Elastic IP and the NAT gateway may already exist
# (docs/qa/review-task-04.md, R4-02).
run "rejects_public_cidr_outside_vpc" {
  command = plan

  variables {
    # A valid IPv4 block, but outside 10.10.0.0/16.
    public_subnet_cidrs = ["10.10.0.0/24", "10.99.1.0/24"]
  }

  expect_failures = [var.public_subnet_cidrs]
}

run "rejects_private_cidr_outside_vpc" {
  command = plan

  variables {
    # A valid IPv4 block, but outside 10.10.0.0/16.
    private_subnet_cidrs = ["10.10.10.0/24", "10.99.11.0/24"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

run "rejects_private_cidr_equal_to_public" {
  command = plan

  variables {
    # 10.10.0.0/24 is also the first public block.
    private_subnet_cidrs = ["10.10.0.0/24", "10.10.11.0/24"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

run "rejects_private_cidr_covering_public" {
  command = plan

  variables {
    # 10.10.2.0/23 covers 10.10.2.0 to 10.10.3.255, so it contains the public
    # block 10.10.3.0/24. The two blocks start at different addresses, so only
    # a comparison at the shorter prefix length (/23) finds the overlap.
    public_subnet_cidrs  = ["10.10.0.0/24", "10.10.3.0/24"]
    private_subnet_cidrs = ["10.10.2.0/23", "10.10.11.0/24"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

run "rejects_overlapping_public_cidrs" {
  command = plan

  variables {
    # Both overlapping blocks are public. The overlap rule sits on
    # private_subnet_cidrs, so the error is reported there.
    public_subnet_cidrs = ["10.10.0.0/24", "10.10.0.0/25"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

# AWS accepts IPv4 subnet blocks from /16 to /28, and the AWS provider does not
# check the size of a subnet block, so without a rule a /29 block passes the
# plan and fails only during the deployment (docs/qa/review-task-04.md, R4-07):
# https://docs.aws.amazon.com/vpc/latest/userguide/subnet-sizing.html
# Each block below is inside the VPC, written with its network address and
# overlaps nothing, so only the size rule can reject it.
run "rejects_public_cidr_smaller_than_28" {
  command = plan

  variables {
    public_subnet_cidrs = ["10.10.0.0/24", "10.10.1.0/29"]
  }

  expect_failures = [var.public_subnet_cidrs]
}

run "rejects_private_cidr_smaller_than_28" {
  command = plan

  variables {
    private_subnet_cidrs = ["10.10.10.0/24", "10.10.11.0/29"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

run "rejects_private_cidr_with_32_bits" {
  command = plan

  variables {
    # A single address: /32 has no host bits, so the network address rule
    # accepts it.
    private_subnet_cidrs = ["10.10.10.10/32", "10.10.11.0/24"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

run "accepts_smallest_subnets" {
  command = plan

  variables {
    public_subnet_cidrs  = ["10.10.0.0/28", "10.10.1.0/28"]
    private_subnet_cidrs = ["10.10.10.0/28", "10.10.11.240/28"]
  }

  assert {
    condition = (
      output.public_subnet_cidr_blocks == ["10.10.0.0/28", "10.10.1.0/28"] &&
      output.private_subnet_cidr_blocks == ["10.10.10.0/28", "10.10.11.240/28"]
    )
    error_message = "A /28 subnet block, the smallest size that AWS allows, must be accepted."
  }
}
