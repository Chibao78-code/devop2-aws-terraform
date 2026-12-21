variable "name_prefix" {
  type        = string
  description = "Prefix for the Name tag of every resource, for example devop2-dev."
}

variable "vpc_cidr" {
  type        = string
  description = "IPv4 CIDR block of the VPC, for example 10.10.0.0/16."

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr must be a valid IPv4 CIDR block, for example 10.10.0.0/16."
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
    condition     = alltrue([for cidr in var.public_subnet_cidrs : can(cidrhost(cidr, 0))])
    error_message = "Every entry in public_subnet_cidrs must be a valid IPv4 CIDR block."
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
    condition     = alltrue([for cidr in var.private_subnet_cidrs : can(cidrhost(cidr, 0))])
    error_message = "Every entry in private_subnet_cidrs must be a valid IPv4 CIDR block."
  }
}

variable "single_nat_gateway" {
  type        = bool
  description = "true: one NAT gateway in the first AZ of azs, shared by every private subnet (lower cost; outbound access fails with that AZ). false: one NAT gateway per AZ (high availability)."
  default     = true
}
