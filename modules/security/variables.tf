variable "name_prefix" {
  type        = string
  description = "Prefix for the name and Name tag of each security group, for example devop2-dev."
}

variable "vpc_id" {
  type        = string
  description = "ID of the VPC that holds both security groups."
}

variable "app_port" {
  type        = number
  description = "TCP port that the app listens on. The load balancer sends traffic to the app on this port, and the app accepts it only from the load balancer."
  default     = 3000

  validation {
    condition     = var.app_port >= 1 && var.app_port <= 65535 && floor(var.app_port) == var.app_port
    error_message = "app_port must be a whole number from 1 to 65535."
  }

  validation {
    # The load balancer to app rules use app_port, so 22 would open SSH.
    # Engineers reach the instances through SSM Session Manager instead.
    condition     = var.app_port != 22
    error_message = "app_port must not be 22; no rule in this project opens SSH."
  }
}
