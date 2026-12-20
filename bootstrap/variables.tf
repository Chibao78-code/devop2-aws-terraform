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
  description = "Monthly cost budget in USD. AWS Budgets takes the amount as a string."
  default     = "20"

  validation {
    condition     = try(tonumber(var.monthly_budget_usd) > 0, false)
    error_message = "monthly_budget_usd must be a positive number, for example \"20\"."
  }
}

variable "budget_email" {
  type        = string
  description = "Email address that receives budget alerts. Set it with the TF_VAR_budget_email environment variable; never commit it."
  sensitive   = true
}
