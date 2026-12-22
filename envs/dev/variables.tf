variable "region" {
  type        = string
  description = "AWS Region of the environment."
}

variable "environment" {
  type        = string
  description = "Environment name. Used in resource names and in the Environment tag."

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be dev or prod."
  }
}

variable "owner" {
  type        = string
  description = "Person or team responsible for the resources. Stored in the Owner tag."
}

variable "repository_url" {
  type        = string
  description = "URL of the Git repository that manages the resources. Stored in the Repository tag."
}

variable "vpc_cidr" {
  type        = string
  description = "IPv4 CIDR block of the VPC."
}

variable "azs" {
  type        = list(string)
  description = "Availability Zones to use, in the order of the subnet CIDR lists."
}

variable "public_subnet_cidrs" {
  type        = list(string)
  description = "IPv4 CIDR blocks of the public subnets, one per Availability Zone."
}

variable "private_subnet_cidrs" {
  type        = list(string)
  description = "IPv4 CIDR blocks of the private subnets, one per Availability Zone."
}

variable "single_nat_gateway" {
  type        = bool
  description = "true: one NAT gateway shared by every private subnet (lower cost). false: one NAT gateway per Availability Zone (high availability). See ADR 0003."
}

variable "app_port" {
  type        = number
  description = "TCP port that the app listens on. Only the load balancer security group may reach the app on this port."
}

variable "alb_deletion_protection" {
  type        = bool
  description = "true: AWS refuses to delete the load balancer until the setting is turned off (prod). false: the environment can be torn down at the end of a session (dev)."

  # An explicit null must stop the plan here, at the root, and not reach the
  # load balancer (docs/qa/review-task-06.md, R6-01). A validation rule, not
  # nullable = false, so that terraform test can check it with
  # expect_failures.
  validation {
    condition     = var.alb_deletion_protection != null
    error_message = "alb_deletion_protection must be true or false, not null."
  }
}

variable "instance_type" {
  type        = string
  description = "EC2 instance type of the app instances: t3.micro in dev, t3.small in prod (docs/conventions.md). The AMI is x86_64, so the type must be x86_64 too."
}

variable "asg_min_size" {
  type        = number
  description = "Smallest number of app instances. At least 2, one per Availability Zone, so that one instance or zone can fail."

  # The compute module checks this too; the root checks it itself, so the
  # error names the variable of terraform.tfvars.
  validation {
    condition     = var.asg_min_size >= 2
    error_message = "asg_min_size must be at least 2, one instance per Availability Zone."
  }
}

variable "asg_max_size" {
  type        = number
  description = "Largest number of app instances that scaling may reach: 4 in dev, 6 in prod. At least twice asg_min_size, the room that an instance refresh needs."
}

variable "requests_per_target" {
  type        = number
  description = "Scaling target in requests per instance per minute: 60 in dev, 500 in prod (docs/conventions.md). Above it the group adds instances, below it the group removes them."
}
