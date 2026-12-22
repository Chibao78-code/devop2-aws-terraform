variable "name_prefix" {
  type        = string
  description = "Prefix for the Name tag of every resource, for example devop2-dev."
}

variable "vpc_cidr" {
  type        = string
  description = "IPv4 CIDR block of the VPC, for example 10.10.0.0/16."

  validation {
    # cidrnetmask accepts IPv4 blocks only. cidrsubnet(x, 0, 0) returns the
    # block written with its network address, so it equals the input only when
    # no host bits are set: 10.10.0.5/16 comes back as 10.10.0.0/16.
    condition     = can(cidrnetmask(var.vpc_cidr)) && try(cidrsubnet(var.vpc_cidr, 0, 0) == var.vpc_cidr, false)
    error_message = "vpc_cidr must be a valid IPv4 CIDR block written with its network address, for example 10.10.0.0/16. IPv6 blocks and blocks with host bits set, such as 10.10.0.5/16, are rejected."
  }
}

variable "azs" {
  type        = list(string)
  description = "Availability Zones to use, for example [\"ap-southeast-1a\", \"ap-southeast-1b\"]. Subnet CIDR lists follow the same order."

  validation {
    condition     = length(var.azs) >= 2
    error_message = "At least two Availability Zones are required; an ALB needs subnets in two AZs."
  }

  validation {
    condition     = length(distinct(var.azs)) == length(var.azs)
    error_message = "Each Availability Zone may appear only once."
  }
}

variable "public_subnet_cidrs" {
  type        = list(string)
  description = "One IPv4 CIDR block per Availability Zone for the public subnets, in the order of azs. Each block must be inside vpc_cidr and must not overlap another subnet block."

  validation {
    condition     = length(var.public_subnet_cidrs) == length(var.azs)
    error_message = "public_subnet_cidrs must have exactly one CIDR block per Availability Zone in azs."
  }

  validation {
    # The same IPv4 and network address rule as vpc_cidr.
    condition = alltrue([
      for cidr in var.public_subnet_cidrs :
      can(cidrnetmask(cidr)) && try(cidrsubnet(cidr, 0, 0) == cidr, false)
    ])
    error_message = "Every entry in public_subnet_cidrs must be a valid IPv4 CIDR block written with its network address, for example 10.10.0.0/24. IPv6 blocks and blocks with host bits set, such as 10.10.0.5/24, are rejected."
  }

  validation {
    # AWS accepts IPv4 subnet blocks from /16 to /28, and the AWS provider does
    # not check the size of aws_subnet.cidr_block:
    # https://docs.aws.amazon.com/vpc/latest/userguide/subnet-sizing.html
    # An entry without a prefix length cannot be checked here and passes
    # (try returns true); the IPv4 rule above reports it.
    condition = alltrue([
      for cidr in var.public_subnet_cidrs : try(
        tonumber(split("/", cidr)[1]) >= 16 && tonumber(split("/", cidr)[1]) <= 28,
        true
      )
    ])
    error_message = "Every entry in public_subnet_cidrs must have a prefix length from /16 to /28, the subnet sizes that AWS allows; for example 10.10.0.0/29 is too small."
  }

  validation {
    # A subnet block is inside the VPC block when its prefix is at least as
    # long as the VPC prefix, and both have the same network address at the
    # VPC prefix length. An entry that is not a valid CIDR block counts as
    # outside (try returns false); the rule above reports it too. A rule that
    # refers to another variable waits for that variable's rules, and Terraform
    # skips it when they fail, so vpc_cidr is a valid IPv4 block here.
    condition = alltrue([
      for cidr in var.public_subnet_cidrs : try(
        tonumber(split("/", cidr)[1]) >= tonumber(split("/", var.vpc_cidr)[1]) &&
        cidrhost("${cidrhost(cidr, 0)}/${split("/", var.vpc_cidr)[1]}", 0) == cidrhost(var.vpc_cidr, 0),
        false
      )
    ])
    error_message = "Every entry in public_subnet_cidrs must be inside vpc_cidr, for example 10.10.0.0/24 inside 10.10.0.0/16."
  }
}

variable "private_subnet_cidrs" {
  type        = list(string)
  description = "One IPv4 CIDR block per Availability Zone for the private subnets, in the order of azs. Each block must be inside vpc_cidr and must not overlap another subnet block."

  validation {
    condition     = length(var.private_subnet_cidrs) == length(var.azs)
    error_message = "private_subnet_cidrs must have exactly one CIDR block per Availability Zone in azs."
  }

  validation {
    # The same IPv4 and network address rule as vpc_cidr.
    condition = alltrue([
      for cidr in var.private_subnet_cidrs :
      can(cidrnetmask(cidr)) && try(cidrsubnet(cidr, 0, 0) == cidr, false)
    ])
    error_message = "Every entry in private_subnet_cidrs must be a valid IPv4 CIDR block written with its network address, for example 10.10.10.0/24. IPv6 blocks and blocks with host bits set, such as 10.10.10.5/24, are rejected."
  }

  validation {
    # The same size rule as public_subnet_cidrs: /16 to /28.
    condition = alltrue([
      for cidr in var.private_subnet_cidrs : try(
        tonumber(split("/", cidr)[1]) >= 16 && tonumber(split("/", cidr)[1]) <= 28,
        true
      )
    ])
    error_message = "Every entry in private_subnet_cidrs must have a prefix length from /16 to /28, the subnet sizes that AWS allows; for example 10.10.10.0/29 is too small."
  }

  validation {
    # The same containment rule as public_subnet_cidrs.
    condition = alltrue([
      for cidr in var.private_subnet_cidrs : try(
        tonumber(split("/", cidr)[1]) >= tonumber(split("/", var.vpc_cidr)[1]) &&
        cidrhost("${cidrhost(cidr, 0)}/${split("/", var.vpc_cidr)[1]}", 0) == cidrhost(var.vpc_cidr, 0),
        false
      )
    ])
    error_message = "Every entry in private_subnet_cidrs must be inside vpc_cidr, for example 10.10.10.0/24 inside 10.10.0.0/16."
  }

  validation {
    # Two CIDR blocks overlap when their network addresses are equal at the
    # shorter prefix length of the two: 10.10.2.0/23 and 10.10.3.0/24 are both
    # 10.10.2.0 at /23. The rule compares every pair of entries across both
    # lists by index, and skips each entry paired with itself. Terraform skips
    # this rule when public_subnet_cidrs fails its own rules, so every public
    # entry is valid here. A pair with an invalid private entry cannot be
    # compared and counts as not overlapping (try returns true). Otherwise a
    # typo such as 10.10.11.0 would also get the overlap message below; the
    # IPv4 rule above already reports it.
    condition = alltrue(flatten([
      for i, a in concat(var.public_subnet_cidrs, var.private_subnet_cidrs) : [
        for j, b in concat(var.public_subnet_cidrs, var.private_subnet_cidrs) : try(
          cidrhost("${cidrhost(a, 0)}/${min(tonumber(split("/", a)[1]), tonumber(split("/", b)[1]))}", 0) !=
          cidrhost("${cidrhost(b, 0)}/${min(tonumber(split("/", a)[1]), tonumber(split("/", b)[1]))}", 0),
          true
        ) if i != j
      ]
    ]))
    error_message = "No two CIDR blocks in public_subnet_cidrs and private_subnet_cidrs may overlap, not even partly; for example 10.10.2.0/23 overlaps 10.10.3.0/24. This rule checks both lists, so it also reports an overlap between two public blocks."
  }
}

variable "single_nat_gateway" {
  type        = bool
  description = "true: one NAT gateway in the first AZ of azs, shared by every private subnet (lower cost; outbound access fails with that AZ). false: one NAT gateway per AZ (high availability)."
  default     = true
}
