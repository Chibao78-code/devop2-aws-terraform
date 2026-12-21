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
  description = "One IPv4 CIDR block per Availability Zone for the public subnets, in the order of azs."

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
}

variable "private_subnet_cidrs" {
  type        = list(string)
  description = "One IPv4 CIDR block per Availability Zone for the private subnets, in the order of azs."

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
}

variable "single_nat_gateway" {
  type        = bool
  description = "true: one NAT gateway in the first AZ of azs, shared by every private subnet (lower cost; outbound access fails with that AZ). false: one NAT gateway per AZ (high availability)."
  default     = true
}
