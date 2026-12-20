variable "name" {
  type        = string
  description = "Bucket name. Must follow the S3 general purpose bucket naming rules. Periods are not allowed, because they break HTTPS virtual-hosted-style access."

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.name))
    error_message = "The bucket name must be 3-63 characters long, contain only lowercase letters, numbers and hyphens, and start and end with a letter or number."
  }

  validation {
    condition     = length(regexall("^(xn--|sthree-|amzn-s3-demo-)|(-s3alias|--ol-s3|--x-s3|--table-s3|-an)$", var.name)) == 0
    error_message = "The bucket name uses a prefix or suffix that Amazon S3 reserves."
  }
}

variable "noncurrent_version_expiration_days" {
  type        = number
  description = "Number of days S3 keeps a version after it stops being the current version. Older state versions are the recovery path after a bad apply."
  default     = 90

  validation {
    condition     = var.noncurrent_version_expiration_days >= 1
    error_message = "noncurrent_version_expiration_days must be at least 1."
  }
}
