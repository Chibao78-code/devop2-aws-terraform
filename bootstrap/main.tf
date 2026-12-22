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

# Release zips of the app (Task 7). Same settings as the state bucket, same
# random suffix.
module "artifacts_bucket" {
  source = "../modules/secure-bucket"

  name = "devop2-artifacts-${random_id.suffix.hex}"
}

# The environments find the artifacts bucket by this name, so neither the
# bucket name nor the account ID (part of every ARN) goes into
# terraform.tfvars in a public repository.
resource "aws_ssm_parameter" "artifacts_bucket_name" {
  # checkov:skip=CKV2_AWS_34: The value is a bucket name, not a secret. A SecureString would hide it in every plan and add a KMS decrypt to every read; access to the bucket is controlled by IAM and the bucket policy, not by keeping its name secret.
  name        = "/devop2/artifacts-bucket-name"
  description = "Name of the S3 bucket that holds the app release zips. Read by envs/dev and envs/prod."
  type        = "String"
  tier        = "Standard"

  # insecure_value keeps the name readable in the plan; value is always
  # marked sensitive (provider documentation of aws_ssm_parameter, v6.75.0).
  insecure_value = module.artifacts_bucket.id
}

resource "aws_budgets_budget" "monthly" {
  # devop2-<env>-<component>, with bootstrap as the environment
  # (docs/conventions.md, "Naming"; QA finding R2-02).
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
