# QA tests for the fixes of the final audit in bootstrap/ (tester,
# docs/qa/review-final-audit.md): the third budget notification and the KMS
# statement of the workload boundary. The AWS provider is mocked, so no
# credentials are needed. The random provider runs for real.
#
# 123456789012 is the example account ID of the AWS documentation, not a real
# account.

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }

  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }

  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-1"
    }
  }

  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts"
    }
  }

  mock_resource "aws_iam_openid_connect_provider" {
    defaults = {
      arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
    }
  }

  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::123456789012:policy/devop2-workload-boundary"
    }
  }
}

variables {
  owner                      = "test-owner"
  repository_url             = "https://github.com/example/devop2-aws-terraform"
  budget_email               = "budget@example.com"
  alert_email                = "alerts@example.com"
  github_oidc_subject_prefix = "repo:example-owner@1000/example-repo@2000"
}

# The Budgets API rejects a second notification with the same type,
# operator, threshold and threshold type, and accepts at most five
# notifications per budget (AWS Budgets API reference, CreateBudget,
# NotificationsWithSubscribers, read 2026-12-24).
run "qa_budget_notifications_are_distinct_and_within_the_limit" {
  command = plan

  assert {
    condition = length(distinct([
      for n in aws_budgets_budget.monthly.notification :
      format("%s/%s/%s/%s", n.notification_type, n.comparison_operator, n.threshold, n.threshold_type)
    ])) == length(aws_budgets_budget.monthly.notification)
    error_message = "Two budget notifications have the same type, operator, threshold and threshold type."
  }

  assert {
    condition     = length(aws_budgets_budget.monthly.notification) <= 5
    error_message = "A budget accepts at most five notifications."
  }

  assert {
    condition = toset([
      for n in aws_budgets_budget.monthly.notification :
      format("%s/%s", n.notification_type, n.threshold)
    ]) == toset(["ACTUAL/80", "ACTUAL/100", "FORECASTED/100"])
    error_message = "The budget must alert at 80 and 100 percent of the actual cost and at 100 percent of the forecast."
  }

  assert {
    condition = alltrue([
      for n in aws_budgets_budget.monthly.notification :
      n.comparison_operator == "GREATER_THAN" &&
      n.threshold_type == "PERCENTAGE" &&
      try(length(n.subscriber_sns_topic_arns), 0) == 0 &&
      toset(n.subscriber_email_addresses) == toset([var.budget_email])
    ])
    error_message = "Every budget notification must email only budget_email, as a percentage above the threshold."
  }
}

# A customer managed policy may hold at most 6,144 characters, white space not
# counted (IAM User Guide, "IAM and AWS STS quotas", "IAM and STS character
# limits", read 2026-12-24). jsonencode() writes no white space. Every KMS
# action in the boundary needs kms:ViaService, so the boundary never allows a
# direct KMS call.
run "qa_workload_boundary_size_and_kms_conditions" {
  command = apply

  assert {
    condition     = length(aws_iam_policy.workload_boundary.policy) <= 6144
    error_message = "The workload boundary is longer than the 6,144 characters of a managed policy."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_policy.workload_boundary.policy).Statement :
      try(s.Condition.StringEquals["kms:ViaService"], "") == "s3.ap-southeast-1.amazonaws.com"
      if length([for a in flatten([s.Action]) : a if startswith(a, "kms:")]) > 0
    ])
    error_message = "Every boundary statement with a KMS action must limit it to requests through S3 of this Region (kms:ViaService)."
  }

  assert {
    condition = length([
      for s in jsondecode(aws_iam_policy.workload_boundary.policy).Statement : s
      if length([for a in flatten([s.Action]) : a if startswith(a, "kms:")]) > 0
    ]) == 1
    error_message = "The boundary must have exactly one statement with a KMS action."
  }
}
