variable "region" {
  type        = string
  description = "AWS Region for the account-level resources."
  default     = "ap-southeast-1"
}

variable "owner" {
  type        = string
  description = "Person or team responsible for the resources. Stored in the Owner tag."
}

variable "repository_url" {
  type        = string
  description = "URL of the Git repository that manages the resources. Stored in the Repository tag."
}

variable "monthly_budget_usd" {
  type        = string
  description = "Monthly cost budget in USD, greater than zero. AWS Budgets takes the amount as a string of digits with an optional decimal part, for example \"20\" or \"20.5\"."
  default     = "20"

  validation {
    # The Budgets API accepts amounts that match ([0-9]*\.)?[0-9]+:
    # https://docs.aws.amazon.com/aws-cost-management/latest/APIReference/API_budgets_Spend.html
    # tonumber() alone also accepts "1e3", "+20", "20." and "Inf", which the
    # API rejects only during the deployment. The pattern also accepts "0" and
    # "0.0", so the amount must be greater than zero as well.
    condition = (
      can(regex("^([0-9]*\\.)?[0-9]+$", var.monthly_budget_usd)) &&
      try(tonumber(var.monthly_budget_usd) > 0, false)
    )
    error_message = "monthly_budget_usd must be digits with an optional decimal part, greater than zero, for example \"20\" or \"20.5\". Signs, exponents, a trailing dot and \"Inf\" are rejected."
  }
}

variable "budget_email" {
  type        = string
  description = "Email address that receives budget alerts. Set it with the TF_VAR_budget_email environment variable; never commit it."
  sensitive   = true
}

variable "alert_email" {
  type        = string
  description = "Email address that the devop2-alerts topic sends CloudWatch alarm notifications to. Set it with the TF_VAR_alert_email environment variable; never commit it."
  sensitive   = true

  validation {
    # One @, no spaces, and a dot in the domain part. AWS checks the address
    # itself by sending a confirmation email; this rule only catches typos
    # during the plan.
    condition     = can(regex("^[^@[:space:]]+@[^@[:space:]]+\\.[^@[:space:]]+$", var.alert_email))
    error_message = "alert_email must look like name@example.com: one @, no spaces, and a dot in the domain."
  }
}

variable "activate_cost_allocation_tags" {
  type        = bool
  description = "Activate the tags Project and Environment as cost allocation tags. Leave false until AWS lists the tags in the Billing console, about 24 hours after the first deployment that uses them."
  default     = false
  nullable    = false
}

variable "github_oidc_subject_prefix" {
  type        = string
  description = "Start of the sub claim in the GitHub Actions OIDC tokens of this repository, in the immutable format repo:<owner>@<owner ID>/<repository>@<repository ID>. The CI roles add the rest, for example :pull_request. The IDs are public (owner.id and id in https://api.github.com/repos/<owner>/<repository>) and never change; the prefix also holds the names, so it changes when the repository is renamed (repository name), transferred (owner name and owner ID) or created again (repository ID)."

  validation {
    # GitHub puts @ between a name and its ID because @ cannot appear in a
    # user, organization or repository name
    # (https://docs.github.com/en/actions/reference/security/oidc). Owner
    # names hold letters, digits and hyphens; repository names may also hold
    # dots and underscores. The pattern leaves no room for * or ?, the
    # wildcards of IAM string conditions, nor for a claim after the
    # repository.
    condition     = can(regex("^repo:[A-Za-z0-9-]+@[0-9]+/[A-Za-z0-9._-]+@[0-9]+$", var.github_oidc_subject_prefix))
    error_message = "github_oidc_subject_prefix must look like repo:<owner>@<owner ID>/<repository>@<repository ID>, for example repo:octo-org@123456/octo-repo@456789: digits only as IDs, no wildcard, nothing after the repository ID."
  }
}
