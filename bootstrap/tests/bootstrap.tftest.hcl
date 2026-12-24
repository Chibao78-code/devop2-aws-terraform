# The AWS provider is mocked, so no credentials are needed.
# The random provider runs for real.

mock_provider "aws" {
  # Under command = apply the provider checks that the alert subscription
  # (Task 12) gets a topic ARN in the AWS format. 123456789012 is the example
  # account ID of the AWS documentation, not a real account.
  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts"
    }
  }

  # The policy ARN of the CI plan role (Task 13) is built from the partition,
  # and the provider checks that the partition is aws or aws-<name>.
  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }
}

variables {
  owner          = "test-owner"
  repository_url = "https://github.com/example/devop2-aws-terraform"
  budget_email   = "alerts@example.com"
  alert_email    = "alerts@example.com"
}

run "creates_state_bucket_and_budget" {
  command = apply

  assert {
    condition     = aws_budgets_budget.monthly.name == "devop2-bootstrap-monthly-budget"
    error_message = "The budget name must follow devop2-<env>-<component> with the bootstrap environment: devop2-bootstrap-monthly-budget."
  }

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
    condition     = length(aws_budgets_budget.monthly.notification) == 3
    error_message = "The budget must have exactly three notifications."
  }

  assert {
    condition = anytrue([
      for n in aws_budgets_budget.monthly.notification :
      n.notification_type == "ACTUAL" &&
      n.comparison_operator == "GREATER_THAN" &&
      n.threshold == 80 &&
      n.threshold_type == "PERCENTAGE" &&
      length(n.subscriber_email_addresses) == 1 &&
      contains(n.subscriber_email_addresses, var.budget_email)
    ])
    error_message = "The budget must email budget_email, and only that address, when actual cost is greater than 80 percent."
  }

  # AWS needs about 5 weeks of usage data before it sends forecast alerts, so
  # in the first weeks only an ACTUAL alert reports the cost passing the
  # budget (AWS Budgets best practices, "Setting budget alerts").
  assert {
    condition = anytrue([
      for n in aws_budgets_budget.monthly.notification :
      n.notification_type == "ACTUAL" &&
      n.comparison_operator == "GREATER_THAN" &&
      n.threshold == 100 &&
      n.threshold_type == "PERCENTAGE" &&
      length(n.subscriber_email_addresses) == 1 &&
      contains(n.subscriber_email_addresses, var.budget_email)
    ])
    error_message = "The budget must email budget_email, and only that address, when actual cost is greater than 100 percent."
  }

  assert {
    condition = anytrue([
      for n in aws_budgets_budget.monthly.notification :
      n.notification_type == "FORECASTED" &&
      n.comparison_operator == "GREATER_THAN" &&
      n.threshold == 100 &&
      n.threshold_type == "PERCENTAGE" &&
      length(n.subscriber_email_addresses) == 1 &&
      contains(n.subscriber_email_addresses, var.budget_email)
    ])
    error_message = "The budget must email budget_email, and only that address, when forecasted cost is greater than 100 percent."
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

run "rejects_zero_budget" {
  command = plan

  variables {
    monthly_budget_usd = "0"
  }

  expect_failures = [var.monthly_budget_usd]
}

run "rejects_negative_budget" {
  command = plan

  variables {
    monthly_budget_usd = "-5"
  }

  expect_failures = [var.monthly_budget_usd]
}

# The AWS Budgets API takes the amount as a string that matches
# ([0-9]*\.)?[0-9]+. tonumber() accepts more than that, so each of the next
# runs passes tonumber() but must still be rejected during the plan, not by
# AWS during the deployment (docs/qa/review-task-02.md, R2-13).
run "rejects_exponent_budget" {
  command = plan

  variables {
    monthly_budget_usd = "1e3"
  }

  expect_failures = [var.monthly_budget_usd]
}

run "rejects_plus_sign_budget" {
  command = plan

  variables {
    monthly_budget_usd = "+20"
  }

  expect_failures = [var.monthly_budget_usd]
}

run "rejects_trailing_dot_budget" {
  command = plan

  variables {
    monthly_budget_usd = "20."
  }

  expect_failures = [var.monthly_budget_usd]
}

run "rejects_infinite_budget" {
  command = plan

  variables {
    monthly_budget_usd = "Inf"
  }

  expect_failures = [var.monthly_budget_usd]
}

# The pattern alone accepts "0.0" and "00"; the amount must also be greater
# than zero.
run "rejects_zero_decimal_budget" {
  command = plan

  variables {
    monthly_budget_usd = "0.0"
  }

  expect_failures = [var.monthly_budget_usd]
}

# A leading dot matches the API pattern, so ".5" is a valid amount.
run "accepts_leading_dot_budget" {
  command = plan

  variables {
    monthly_budget_usd = ".5"
  }

  assert {
    condition     = aws_budgets_budget.monthly.limit_amount == ".5"
    error_message = "An amount that matches the Budgets API pattern, such as .5, must pass validation unchanged."
  }
}
