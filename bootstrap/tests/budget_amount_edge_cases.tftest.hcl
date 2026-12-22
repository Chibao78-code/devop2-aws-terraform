# Extra edge case for the budget amount validation, added in round 2 of the
# Task 2 QA review (docs/qa/review-task-02.md, section 9). The AWS provider is
# mocked, so no credentials are needed. The random provider runs for real.
#
# The AWS Budgets API takes the amount as a string that matches
# ([0-9]*\.)?[0-9]+, so decimal amounts are valid:
# https://docs.aws.amazon.com/aws-cost-management/latest/APIReference/API_budgets_Spend.html

mock_provider "aws" {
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

run "accepts_decimal_budget" {
  command = plan

  variables {
    monthly_budget_usd = "20.5"
  }

  assert {
    condition     = aws_budgets_budget.monthly.limit_amount == "20.5"
    error_message = "A decimal amount such as 20.5 must pass validation and reach the budget unchanged."
  }
}

# Added in the Task 5 review (docs/qa/review-task-05.md, section 5) for the
# rule that follows the Budgets API amount pattern. Each value below passes or
# fails the pattern ^([0-9]*\.)?[0-9]+$ and the "greater than zero" rule as
# noted.

# Two decimal places: matches the pattern and is greater than zero.
run "accepts_two_decimal_places_budget" {
  command = plan

  variables {
    monthly_budget_usd = "20.50"
  }

  assert {
    condition     = aws_budgets_budget.monthly.limit_amount == "20.50"
    error_message = "An amount with two decimal places such as 20.50 must pass validation unchanged."
  }
}

# The smallest cent: matches the pattern and is greater than zero.
run "accepts_one_cent_budget" {
  command = plan

  variables {
    monthly_budget_usd = "0.01"
  }

  assert {
    condition     = aws_budgets_budget.monthly.limit_amount == "0.01"
    error_message = "0.01 matches the Budgets API pattern and is greater than zero, so it must pass."
  }
}

# Matches the pattern, but the amount is zero.
run "rejects_double_zero_budget" {
  command = plan

  variables {
    monthly_budget_usd = "00"
  }

  expect_failures = [var.monthly_budget_usd]
}

# Matches the pattern with a leading dot, but the amount is zero.
run "rejects_leading_dot_zero_budget" {
  command = plan

  variables {
    monthly_budget_usd = ".0"
  }

  expect_failures = [var.monthly_budget_usd]
}

# A space is not part of the Budgets API pattern.
run "rejects_budget_with_space" {
  command = plan

  variables {
    monthly_budget_usd = " 20"
  }

  expect_failures = [var.monthly_budget_usd]
}

# The pattern anchors with $, which in RE2 matches only at the end of the
# text, so a trailing newline is rejected.
run "rejects_budget_with_trailing_newline" {
  command = plan

  variables {
    monthly_budget_usd = "20\n"
  }

  expect_failures = [var.monthly_budget_usd]
}

run "rejects_empty_budget" {
  command = plan

  variables {
    monthly_budget_usd = ""
  }

  expect_failures = [var.monthly_budget_usd]
}

run "rejects_thousands_separator_budget" {
  command = plan

  variables {
    monthly_budget_usd = "1,000"
  }

  expect_failures = [var.monthly_budget_usd]
}

run "rejects_negative_zero_budget" {
  command = plan

  variables {
    monthly_budget_usd = "-0"
  }

  expect_failures = [var.monthly_budget_usd]
}
