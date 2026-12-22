variable "environment" {
  type        = string
  description = "Environment name, dev or prod. The artifact key is app/<environment>/app-<version>.zip, and the instance role of each environment may read only its own prefix (Task 8)."

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be dev or prod."
  }
}

variable "bucket_name" {
  type        = string
  description = "Name of the artifacts bucket created by bootstrap/. The environment root reads it from the SSM parameter /devop2/artifacts-bucket-name."

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.bucket_name))
    error_message = "bucket_name must be an S3 bucket name: 3-63 lowercase letters, digits and hyphens, starting and ending with a letter or digit."
  }
}

variable "source_dir" {
  type        = string
  description = "Folder of the app to package, for example \"$${path.root}/../../app\". Every file that matches none of var.excludes goes into the release."

  validation {
    condition = length(setsubtract(
      fileset(var.source_dir, "**"),
      flatten([for pattern in var.excludes : tolist(fileset(var.source_dir, pattern))]),
    )) > 0
    error_message = "source_dir must contain at least one file that matches none of the excludes."
  }
}

variable "excludes" {
  type        = list(string)
  description = "fileset() patterns, relative to source_dir, of files left out of both the version and the zip. The default leaves out the tests, installed dependencies, every file or folder whose name starts with a dot (.env, .git, editor settings) and log files, so a working copy gives the same release as a clean checkout."
  default = [
    "test/**",
    "node_modules/**",
    "**/.*",
    "**/.*/**",
    "**/*.log",
  ]

  validation {
    condition     = alltrue([for pattern in var.excludes : trimspace(pattern) != ""])
    error_message = "excludes must not contain an empty pattern."
  }

  validation {
    condition     = alltrue([for pattern in var.excludes : !strcontains(pattern, "\\")])
    error_message = "excludes patterns use forward slashes; a backslash would match differently on Windows and Linux."
  }
}

variable "output_dir" {
  type        = string
  description = "Folder where the zip is written during the plan, for example \"$${path.root}/build\". It must be ignored by Git; the zip must still exist when the plan is deployed."

  validation {
    condition     = trimspace(var.output_dir) != ""
    error_message = "output_dir must not be empty."
  }
}
