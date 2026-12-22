variable "name_prefix" {
  type        = string
  description = "Prefix for the names and Name tags, for example devop2-dev. The launch template, the Auto Scaling Group, the instances and their volumes are all <name_prefix>-app."

  validation {
    condition     = length(var.name_prefix) >= 1 && length(var.name_prefix) <= 60 && can(regex("^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?$", var.name_prefix))
    error_message = "name_prefix must have 1 to 60 characters, only letters, digits and hyphens, and must not start or end with a hyphen."
  }
}

variable "ami_id" {
  type        = string
  description = "ID of the AMI that the instances boot from. The environment roots read the latest Amazon Linux 2023 AMI for x86_64 from its public SSM parameter. The architecture must match the instance type."

  validation {
    condition     = can(regex("^ami-([0-9a-f]{8}|[0-9a-f]{17})$", var.ami_id))
    error_message = "ami_id must be an AMI ID such as ami-0123456789abcdef0, not a parameter name or an AMI name."
  }
}

variable "instance_type" {
  type        = string
  description = "EC2 instance type, for example t3.micro (dev) or t3.small (prod)."

  # <family>.<size>, lower case, for example t3.micro or m7i-flex.large.
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*\\.[a-z0-9]+$", var.instance_type))
    error_message = "instance_type must look like <family>.<size> in lower case, for example t3.micro."
  }
}

variable "instance_profile_name" {
  type        = string
  description = "Name of the instance profile of the app role (instance_profile_name of modules/app-iam)."

  # Instance profile names: 1 to 128 letters, digits and + = , . @ _ -
  # (IAM API reference, CreateInstanceProfile).
  validation {
    condition     = can(regex("^[A-Za-z0-9+=,.@_-]{1,128}$", var.instance_profile_name))
    error_message = "instance_profile_name must be an instance profile name (1 to 128 letters, digits and + = , . @ _ -), not an ARN."
  }
}

variable "app_sg_id" {
  type        = string
  description = "ID of the app security group (app_sg_id of modules/security). It is the only security group of the instances."
}

variable "private_subnet_ids" {
  type        = list(string)
  description = "IDs of the private subnets for the instances, one per Availability Zone. The group spreads its instances across them."

  # Two different subnets in two Availability Zones, so one zone failure
  # leaves instances running in the other.
  validation {
    condition     = length(distinct(var.private_subnet_ids)) >= 2
    error_message = "private_subnet_ids must contain at least 2 different subnets, one per Availability Zone."
  }
}

variable "target_group_arn" {
  type        = string
  description = "ARN of the target group of the load balancer (target_group_arn of modules/alb). The group registers every instance in it."
}

variable "min_size" {
  type        = number
  description = "Smallest number of instances in the group, at least 2: one per Availability Zone, so that one instance or one zone can fail and the site keeps answering. The group starts with this many; the scaling policy changes the desired capacity between min_size and max_size."

  validation {
    condition     = var.min_size >= 2 && floor(var.min_size) == var.min_size
    error_message = "min_size must be a whole number of at least 2, one instance per Availability Zone."
  }
}

variable "max_size" {
  type        = number
  description = "Largest number of instances in the group."

  validation {
    condition     = floor(var.max_size) == var.max_size && var.max_size >= var.min_size
    error_message = "max_size must be a whole number and at least min_size."
  }
}

variable "health_check_grace_period_seconds" {
  type        = number
  description = "Seconds after an instance starts before the group acts on a failed load balancer health check. It must cover the boot: dnf install, the download and the app start."
  default     = 300

  # Below 60 seconds a slow boot would make the group replace healthy new
  # instances; above 30 minutes a broken instance stays in the group too long.
  validation {
    condition = (
      var.health_check_grace_period_seconds >= 60 &&
      var.health_check_grace_period_seconds <= 1800 &&
      floor(var.health_check_grace_period_seconds) == var.health_check_grace_period_seconds
    )
    error_message = "health_check_grace_period_seconds must be a whole number from 60 to 1800."
  }
}

variable "root_volume_size_gib" {
  type        = number
  description = "Size of the root volume in GiB. It must be at least the size of the root snapshot of the AMI, which the module checks before the plan ends."
  default     = 8

  validation {
    condition     = var.root_volume_size_gib >= 8 && var.root_volume_size_gib <= 64 && floor(var.root_volume_size_gib) == var.root_volume_size_gib
    error_message = "root_volume_size_gib must be a whole number from 8 to 64."
  }
}

variable "artifacts_bucket_name" {
  type        = string
  description = "Name of the artifacts bucket that holds the release zip."

  # Goes into the boot script, so only an S3 bucket name is accepted.
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.artifacts_bucket_name))
    error_message = "artifacts_bucket_name must be an S3 bucket name: 3-63 lowercase letters, digits and hyphens, starting and ending with a letter or digit."
  }
}

variable "artifact_key" {
  type        = string
  description = "S3 key of the release zip (artifact_key of modules/release), for example app/dev/app-<version>.zip."

  # Goes into the boot script inside single quotes, so quotes, spaces and
  # other characters that a shell interprets are rejected.
  validation {
    condition     = can(regex("^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*\\.zip$", var.artifact_key))
    error_message = "artifact_key must be a path of letters, digits, dots, underscores and hyphens, separated by slashes, ending in .zip."
  }
}

variable "app_version" {
  type        = string
  description = "Version of the release (artifact_version of modules/release). The app shows it at GET /, and the release is unpacked into /opt/app/<app_version>."

  # Goes into a directory name and a systemd Environment= line.
  validation {
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$", var.app_version))
    error_message = "app_version must have 1 to 64 letters, digits, dots, underscores and hyphens, and start with a letter or digit."
  }
}

variable "app_port" {
  type        = number
  description = "TCP port that the app listens on. The same port as the target group and the app security group rule."
  default     = 3000

  # The app runs as the unprivileged user app, which cannot listen on a port
  # below 1024.
  validation {
    condition     = var.app_port >= 1024 && var.app_port <= 65535 && floor(var.app_port) == var.app_port
    error_message = "app_port must be a whole number from 1024 to 65535, because the app does not run as root."
  }
}

variable "tags" {
  type        = map(string)
  description = "Tags for the instances and their volumes, usually the same map as the default_tags of the provider. default_tags do not reach what an Auto Scaling Group launches, so the launch template sets these through tag_specifications."
  default     = {}
}
