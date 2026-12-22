# QA edge cases for the subnet CIDR rules in modules/network/variables.tf
# (docs/qa/review-task-04.md, section 9). The AWS provider is mocked, so no
# credentials are needed. Every run only plans: Terraform checks the input
# rules before it plans any resource, and the CIDR block outputs are known at
# plan time.
#
# expect_failures cannot tell which rule of an input failed, so each reject
# run breaks one rule only, and its comment names the rule. A run also fails
# when an input that it does not list fails, so a run that lists only
# public_subnet_cidrs proves that private_subnet_cidrs did not report an error.

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-1"
    }
  }
}

# The dev IP plan from docs/conventions.md. Each run overrides only the inputs
# it lists.
variables {
  name_prefix          = "devop2-qa"
  vpc_cidr             = "10.10.0.0/16"
  azs                  = ["ap-southeast-1a", "ap-southeast-1b"]
  public_subnet_cidrs  = ["10.10.0.0/24", "10.10.1.0/24"]
  private_subnet_cidrs = ["10.10.10.0/24", "10.10.11.0/24"]
}

# Blocks that touch but do not overlap must pass. Each block starts right
# after the one before it: 10.10.0.0/25 and 10.10.0.128/25 are the two halves
# of 10.10.0.0/24, 10.10.1.0/24 follows, and 10.10.2.0/23 starts after that.
# A rule that compared every pair at one fixed length, such as /24, would
# reject the two halves.
run "accepts_adjacent_blocks" {
  command = plan

  variables {
    public_subnet_cidrs  = ["10.10.0.0/25", "10.10.0.128/25"]
    private_subnet_cidrs = ["10.10.1.0/24", "10.10.2.0/23"]
  }

  assert {
    condition = (
      output.public_subnet_cidr_blocks == ["10.10.0.0/25", "10.10.0.128/25"] &&
      output.private_subnet_cidr_blocks == ["10.10.1.0/24", "10.10.2.0/23"]
    )
    error_message = "Subnet blocks that touch but do not overlap must be accepted, for example the two halves of 10.10.0.0/24."
  }
}

# Overlap rule. 10.10.2.0/23 covers 10.10.2.0 to 10.10.3.255, so it contains
# 10.10.3.0/24, which starts at another address. network.tftest.hcl has a
# private /23 around a public /24; here the larger block is public.
run "rejects_private_block_inside_public_block" {
  command = plan

  variables {
    public_subnet_cidrs  = ["10.10.0.0/24", "10.10.2.0/23"]
    private_subnet_cidrs = ["10.10.3.0/24", "10.10.11.0/24"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

# Overlap rule, both blocks private. 10.10.10.0/23 covers 10.10.10.0 to
# 10.10.11.255. network.tftest.hcl covers public with public and private with
# public, not private with private.
run "rejects_overlapping_private_blocks" {
  command = plan

  variables {
    private_subnet_cidrs = ["10.10.10.0/23", "10.10.11.0/24"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

# AWS lets one subnet use the whole VPC block, so the public rules accept
# 10.10.0.0/16: inside means equal or smaller. The module always has at least
# four subnets, so that block overlaps every other one, and the overlap rule
# on private_subnet_cidrs rejects it. If the public rules rejected it, this run
# would fail, because public_subnet_cidrs is not listed below.
run "rejects_public_block_equal_to_vpc" {
  command = plan

  variables {
    public_subnet_cidrs = ["10.10.0.0/16", "10.10.1.0/24"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

# Containment rule, prefix length part. 10.10.0.0/15 has the network address
# of the VPC at /16, but it is twice as large as the VPC. Without the prefix
# length comparison the public rules would accept it, and the error would move
# to the overlap rule on private_subnet_cidrs.
run "rejects_public_block_larger_than_vpc" {
  command = plan

  variables {
    public_subnet_cidrs = ["10.10.0.0/15", "10.10.1.0/24"]
  }

  expect_failures = [var.public_subnet_cidrs]
}

# Containment rule at the upper end of the VPC: 10.10.255.0/24 is the last /24
# inside 10.10.0.0/16 and must pass; 10.11.0.0/24 starts one address after the
# end of the VPC and must fail.
run "accepts_last_block_of_vpc" {
  command = plan

  variables {
    private_subnet_cidrs = ["10.10.10.0/24", "10.10.255.0/24"]
  }

  assert {
    condition     = output.private_subnet_cidr_blocks == ["10.10.10.0/24", "10.10.255.0/24"]
    error_message = "The last /24 of the VPC (10.10.255.0/24) is inside 10.10.0.0/16 and must be accepted."
  }
}

run "rejects_first_block_after_vpc" {
  command = plan

  variables {
    private_subnet_cidrs = ["10.10.10.0/24", "10.11.0.0/24"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

# The prod IP plan from docs/conventions.md, with one NAT gateway per AZ. The
# prod root (Task 11) will pass these values, so the rules must accept them.
run "accepts_prod_ip_plan" {
  command = plan

  variables {
    vpc_cidr             = "10.20.0.0/16"
    public_subnet_cidrs  = ["10.20.0.0/24", "10.20.1.0/24"]
    private_subnet_cidrs = ["10.20.10.0/24", "10.20.11.0/24"]
    single_nat_gateway   = false
  }

  assert {
    condition = (
      output.vpc_cidr == "10.20.0.0/16" &&
      output.public_subnet_cidr_blocks == ["10.20.0.0/24", "10.20.1.0/24"] &&
      output.private_subnet_cidr_blocks == ["10.20.10.0/24", "10.20.11.0/24"] &&
      length(aws_nat_gateway.this) == 2
    )
    error_message = "The prod IP plan in docs/conventions.md (10.20.0.0/16) must pass the input rules, with one NAT gateway per AZ."
  }
}

# Three AZs: only the last entries of both lists overlap (10.10.2.128/25 is the
# second half of 10.10.2.0/24), so the rule must compare every index of both
# lists, not only the first two.
run "rejects_overlap_in_third_az" {
  command = plan

  variables {
    azs                  = ["ap-southeast-1a", "ap-southeast-1b", "ap-southeast-1c"]
    public_subnet_cidrs  = ["10.10.0.0/24", "10.10.1.0/24", "10.10.2.0/24"]
    private_subnet_cidrs = ["10.10.10.0/24", "10.10.11.0/24", "10.10.2.128/25"]
  }

  expect_failures = [var.private_subnet_cidrs]
}

# Terraform checks the rules of an input only after the rules of every input
# that they refer to have passed (modules/network/README.md, "Inputs"), and the
# comments in variables.tf rely on this order. In each run below a second input
# is also wrong, and only the first one may be reported. If a Terraform upgrade
# makes these runs fail, update the README and those comments; the rules still
# reject the wrong inputs.
run "vpc_cidr_error_hides_subnet_errors" {
  command = plan

  variables {
    # Host bits set. The subnets are outside 10.20.0.0/16, so the containment
    # rules would also fail if Terraform checked them.
    vpc_cidr = "10.20.0.5/16"
  }

  expect_failures = [var.vpc_cidr]
}

run "public_error_hides_private_errors" {
  command = plan

  variables {
    # The second public block is outside the VPC. The private list has one
    # block for two AZs, and that block repeats the first public block.
    public_subnet_cidrs  = ["10.10.0.0/24", "10.99.1.0/24"]
    private_subnet_cidrs = ["10.10.0.0/24"]
  }

  expect_failures = [var.public_subnet_cidrs]
}
