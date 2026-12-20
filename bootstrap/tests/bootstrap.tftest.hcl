# The AWS provider is mocked, so no credentials are needed.
# The random provider runs for real.

mock_provider "aws" {}

variables {
  owner          = "test-owner"
  repository_url = "https://github.com/example/devop2-aws-terraform"
  budget_email   = "alerts@example.com"
}

run "creates_state_bucket_and_budget" {
  command = apply

  assert {
    condition     = startswith(module.state_bucket.id, "devop2-tfstate-")
    error_message = "The state bucket name must start with devop2-tfstate-."
  }

  assert {
    condition     = can(regex("^devop2-tfstate-[0-9a-f]{6}$", output.state_bucket_name))
    error_message = "The state_bucket_name output must be devop2-tfstate- followed by 6 hex characters."
  }

  assert {
    condition     = aws_budgets_budget.monthly.budget_type == "COST"
    error_message = "The budget must track cost."
  }

  assert {
    condition     = tonumber(aws_budgets_budget.monthly.limit_amount) == 20
    error_message = "The default monthly budget must be 20 USD."
  }

  assert {
    condition     = aws_budgets_budget.monthly.limit_unit == "USD"
    error_message = "The budget limit must be in USD."
  }

  assert {
    condition     = aws_budgets_budget.monthly.time_unit == "MONTHLY"
    error_message = "The budget must reset every month."
  }

  assert {
    condition     = length(aws_budgets_budget.monthly.notification) == 2
    error_message = "The budget must have exactly two notifications."
  }

  assert {
    condition = anytrue([
      for n in aws_budgets_budget.monthly.notification :
      n.notification_type == "ACTUAL" && n.threshold == 80 && n.threshold_type == "PERCENTAGE"
    ])
    error_message = "The budget must notify when actual cost reaches 80 percent."
  }

  assert {
    condition = anytrue([
      for n in aws_budgets_budget.monthly.notification :
      n.notification_type == "FORECASTED" && n.threshold == 100 && n.threshold_type == "PERCENTAGE"
    ])
    error_message = "The budget must notify when forecasted cost reaches 100 percent."
  }

  assert {
    condition     = aws_budgets_budget.monthly.cost_types[0].include_credit == false
    error_message = "The budget must not subtract credits, otherwise it never alerts while credits remain."
  }
}

run "rejects_non_numeric_budget" {
  command = plan

  variables {
    monthly_budget_usd = "twenty"
  }

  expect_failures = [var.monthly_budget_usd]
}
