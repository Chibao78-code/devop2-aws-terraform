# Account-level resources. Applied by hand, rarely changed.

# A random suffix keeps bucket names globally unique without putting the
# account ID in a public repository.
resource "random_id" "suffix" {
  byte_length = 3
}

module "state_bucket" {
  source = "../modules/secure-bucket"

  name = "devop2-tfstate-${random_id.suffix.hex}"
}

resource "aws_budgets_budget" "monthly" {
  # devop2-<env>-<component>, with bootstrap as the environment
  # (docs/conventions.md, "Naming"; decision D-11, QA finding R2-02).
  name         = "devop2-bootstrap-monthly-budget"
  budget_type  = "COST"
  limit_amount = var.monthly_budget_usd
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  # By default AWS Budgets subtracts credits. While promotional credits remain,
  # the reported cost stays near zero and the budget would never alert.
  cost_types {
    include_credit = false
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.budget_email]
  }
}
