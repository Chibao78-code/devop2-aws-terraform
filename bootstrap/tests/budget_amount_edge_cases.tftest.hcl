# Extra edge case for the budget amount validation, added in round 2 of the
# Task 2 QA review (docs/qa/review-task-02.md, section 9). The AWS provider is
# mocked, so no credentials are needed. The random provider runs for real.
#
# The AWS Budgets API takes the amount as a string that matches
# ([0-9]*\.)?[0-9]+, so decimal amounts are valid:
# https://docs.aws.amazon.com/aws-cost-management/latest/APIReference/API_budgets_Spend.html

mock_provider "aws" {}

variables {
  owner          = "test-owner"
  repository_url = "https://github.com/example/devop2-aws-terraform"
  budget_email   = "alerts@example.com"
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
