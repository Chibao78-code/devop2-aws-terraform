variable "name_prefix" {
  type        = string
  description = "Prefix for the names, for example devop2-dev. The role and the instance profile are both <name_prefix>-app."

  # IAM role names have 1 to 64 characters from letters, digits and
  # + = , . @ _ - (IAM API reference, CreateRole, RoleName). "-app" adds 4.
  validation {
    condition     = length(var.name_prefix) >= 1 && length(var.name_prefix) <= 60
    error_message = "name_prefix must have 1 to 60 characters, so that <name_prefix>-app fits the 64-character limit of IAM role names."
  }

  validation {
    condition     = can(regex("^[A-Za-z0-9+=,.@_-]*$", var.name_prefix))
    error_message = "name_prefix may contain only letters, digits and + = , . @ _ -."
  }
}

variable "environment" {
  type        = string
  description = "Environment name, dev or prod. The role may read only the release keys under app/<environment>/ in the artifacts bucket."

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be dev or prod."
  }
}

variable "artifacts_bucket_name" {
  type        = string
  description = "Name of the artifacts bucket created by bootstrap/. The environment root reads it from the SSM parameter /devop2/artifacts-bucket-name."

  # A bucket name only: a wildcard or a slash here would widen the policy
  # resource beyond app/<environment>/.
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.artifacts_bucket_name))
    error_message = "artifacts_bucket_name must be an S3 bucket name: 3-63 lowercase letters, digits and hyphens, starting and ending with a letter or digit."
  }
}

variable "permissions_boundary_arn" {
  type        = string
  description = "ARN of a managed policy to set as the permissions boundary of the role, or null for no boundary. The role then has only the permissions that both its policies and the boundary allow."
  default     = null

  # The name and the optional path may hold only the characters that IAM
  # allows in policy names and paths (letters, digits and + = , . @ _ -), so
  # an ARN with a wildcard such as policy/* is rejected here
  # (IAM API reference, CreatePolicy, PolicyName and Path).
  validation {
    condition     = var.permissions_boundary_arn == null || can(regex("^arn:aws[a-z-]*:iam::([0-9]{12}|aws):policy/([A-Za-z0-9+=,.@_-]+/)*[A-Za-z0-9+=,.@_-]+$", var.permissions_boundary_arn))
    error_message = "permissions_boundary_arn must be null or the ARN of one IAM managed policy (arn:<partition>:iam::<account>:policy/<optional path/><name>), without wildcards."
  }
}
