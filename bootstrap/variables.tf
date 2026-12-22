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
