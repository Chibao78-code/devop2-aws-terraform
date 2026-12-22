variable "name_prefix" {
  type        = string
  description = "Prefix for the names and Name tags, for example devop2-dev. The load balancer is <name_prefix>-alb and the target group <name_prefix>-app."

  # AWS allows load balancer and target group names of at most 32 characters,
  # only letters, digits and hyphens, not starting or ending with a hyphen, and
  # a load balancer name must not start with "internal-" (Elastic Load
  # Balancing API, CreateLoadBalancer and CreateTargetGroup). The suffixes add
  # 4 characters, so the prefix may have at most 28.
  validation {
    condition     = length(var.name_prefix) <= 28
    error_message = "name_prefix must have at most 28 characters, so that <name_prefix>-alb and <name_prefix>-app fit the 32-character limit of AWS."
  }

  validation {
    condition     = can(regex("^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?$", var.name_prefix))
    error_message = "name_prefix must contain only letters, digits and hyphens, and must not start or end with a hyphen."
  }

  validation {
    condition     = !startswith(lower("${var.name_prefix}-"), "internal-")
    error_message = "The load balancer name must not start with \"internal-\", so name_prefix must not be \"internal\" or start with \"internal-\"."
  }
}

variable "vpc_id" {
  type        = string
  description = "ID of the VPC that holds the target group. It must be the VPC of the subnets."
}

variable "subnet_ids" {
  type        = list(string)
  description = "IDs of the public subnets for the load balancer, one per Availability Zone."

  # An Application Load Balancer needs subnets in at least two Availability
  # Zones (Elastic Load Balancing API, CreateLoadBalancer).
  validation {
    condition     = length(distinct(var.subnet_ids)) >= 2
    error_message = "subnet_ids must contain at least 2 different subnets, one per Availability Zone."
  }
}

variable "security_group_id" {
  type        = string
  description = "ID of the load balancer security group (alb_sg_id of modules/security). It is the only security group of the load balancer."
}

variable "app_port" {
  type        = number
  description = "TCP port that the app listens on. The target group sends requests and health checks to the targets on this port."
  default     = 3000

  validation {
    condition     = var.app_port >= 1 && var.app_port <= 65535 && floor(var.app_port) == var.app_port
    error_message = "app_port must be a whole number from 1 to 65535."
  }
}

variable "deletion_protection" {
  type        = bool
  description = "true: AWS refuses to delete the load balancer until the setting is turned off (prod). false: the environment can be torn down at the end of a session (dev). No default, so every environment sets it."

  # An explicit null used to pass and leave deletion protection to the AWS
  # default, off (docs/qa/review-task-06.md, R6-01). A validation rule is used
  # instead of nullable = false: both stop the plan, but only a validation
  # failure can be checked with expect_failures in terraform test.
  validation {
    condition     = var.deletion_protection != null
    error_message = "deletion_protection must be true or false, not null."
  }
}

variable "deregistration_delay_seconds" {
  type        = number
  description = "Seconds the load balancer keeps sending in-flight requests to a target that is being removed, before it drops the target. The provider default of 300 would hold every old instance for 5 minutes during an instance refresh (Task 10)."
  default     = 30

  validation {
    condition = (
      var.deregistration_delay_seconds >= 0 &&
      var.deregistration_delay_seconds <= 3600 &&
      floor(var.deregistration_delay_seconds) == var.deregistration_delay_seconds
    )
    error_message = "deregistration_delay_seconds must be a whole number from 0 to 3600."
  }
}
