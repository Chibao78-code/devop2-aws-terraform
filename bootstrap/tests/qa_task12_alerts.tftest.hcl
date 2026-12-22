# QA tests for the alert topic, its key and the cost allocation switch
# (Task 12). They add cases that tests/alerts.tftest.hcl does not cover. The
# AWS provider is mocked, so no credentials are needed.
#
# 123456789012 and 111122223333 are example account IDs of the AWS
# documentation, not real accounts.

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

  mock_resource "aws_kms_key" {
    defaults = {
      arn    = "arn:aws:kms:ap-southeast-1:123456789012:key/0123abcd-01ab-23cd-45ef-0123456789ab"
      key_id = "0123abcd-01ab-23cd-45ef-0123456789ab"
    }
  }
}

variables {
  owner          = "test-owner"
  repository_url = "https://github.com/example/devop2-aws-terraform"
  budget_email   = "budget@example.com"
  alert_email    = "alerts@example.com"
}

# The existing tests use one account and one Region and compare literal
# strings, so an account ID or Region written into main.tf would pass them.
# Here the data sources return another account and Region.
run "qa_policies_follow_the_account_and_region_of_the_provider" {
  command = plan

  override_data {
    target = data.aws_caller_identity.current
    values = {
      account_id = "111122223333"
    }
  }

  override_data {
    target = data.aws_region.current
    values = {
      region = "us-west-2"
    }
  }

  assert {
    condition = anytrue([
      for s in jsondecode(aws_kms_key.alerts.policy).Statement :
      s.Principal == { AWS = "arn:aws:iam::111122223333:root" }
    ])
    error_message = "The key policy must name the account of the provider, not a fixed account ID."
  }

  assert {
    condition = alltrue([
      for s in concat(jsondecode(aws_kms_key.alerts.policy).Statement, jsondecode(aws_sns_topic.alerts.policy).Statement) :
      try(s.Principal.Service, null) != "cloudwatch.amazonaws.com" || (
        try(s.Condition.StringEquals["aws:SourceAccount"], null) == "111122223333" &&
        try(s.Condition.ArnLike["aws:SourceArn"], null) == "arn:aws:cloudwatch:us-west-2:111122223333:alarm:*"
      )
    ])
    error_message = "The CloudWatch conditions must use the account and Region of the provider."
  }

  assert {
    condition     = jsondecode(aws_sns_topic.alerts.policy).Statement[0].Resource == "arn:aws:sns:us-west-2:111122223333:devop2-alerts"
    error_message = "The topic policy must name the topic in the account and Region of the provider."
  }
}

# Neither policy may open the key or the topic to every principal.
run "qa_no_wildcard_principal_in_key_or_topic_policy" {
  command = plan

  assert {
    condition = alltrue([
      for s in concat(jsondecode(aws_kms_key.alerts.policy).Statement, jsondecode(aws_sns_topic.alerts.policy).Statement) :
      s.Effect == "Allow" &&
      can(s.Principal) &&
      try(s.Principal, "*") != "*" &&
      try(s.Principal.AWS, null) != "*" &&
      !can(s.NotPrincipal) &&
      !can(s.NotAction) &&
      !can(s.NotResource)
    ])
    error_message = "Every statement of the key policy and the topic policy must allow a named principal; no \"*\" principal and no Not* elements."
  }

  # The CloudWatch statement of the key policy has the confused deputy
  # conditions, and the account statement has none: it delegates to IAM.
  assert {
    condition = alltrue([
      for s in jsondecode(aws_kms_key.alerts.policy).Statement :
      can(s.Principal.Service) ? can(s.Condition) : !can(s.Condition)
    ])
    error_message = "Only the service statement of the key policy may carry a condition, and it must have one."
  }
}

# The topic policy names the same ARN that AWS gives the topic, so the
# statement applies to this topic (mock ARN under apply).
run "qa_topic_policy_names_the_topic_itself" {
  command = apply

  assert {
    condition     = jsondecode(aws_sns_topic.alerts.policy).Statement[0].Resource == aws_sns_topic.alerts.arn
    error_message = "The Resource of the topic policy must be the ARN of the topic itself."
  }
}

# SNS supports only symmetric encryption KMS keys
# (https://docs.aws.amazon.com/sns/latest/dg/sns-server-side-encryption.html).
run "qa_alerts_key_is_a_symmetric_encryption_key" {
  command = plan

  assert {
    condition = (
      (aws_kms_key.alerts.customer_master_key_spec == null || aws_kms_key.alerts.customer_master_key_spec == "SYMMETRIC_DEFAULT") &&
      (aws_kms_key.alerts.key_usage == null || aws_kms_key.alerts.key_usage == "ENCRYPT_DECRYPT")
    )
    error_message = "The alerts key must be a symmetric encryption key (SYMMETRIC_DEFAULT, ENCRYPT_DECRYPT); SNS accepts no other key type."
  }

  assert {
    condition     = aws_kms_key.alerts.is_enabled == null || aws_kms_key.alerts.is_enabled == true
    error_message = "The alerts key must be enabled, or CloudWatch cannot publish."
  }
}

# nullable = false: null falls back to the default, so no tag is managed.
run "qa_null_cost_allocation_switch_means_off" {
  command = plan

  variables {
    activate_cost_allocation_tags = null
  }

  assert {
    condition     = length(aws_ce_cost_allocation_tag.this) == 0
    error_message = "activate_cost_allocation_tags = null must behave like false."
  }
}

run "qa_accepts_alert_email_with_plus_and_subdomain" {
  command = plan

  variables {
    alert_email = "team+alerts@mail.example.co.uk"
  }

  assert {
    condition     = aws_sns_topic_subscription.alert_email.endpoint == "team+alerts@mail.example.co.uk"
    error_message = "A valid address with + and a subdomain must reach the subscription."
  }
}

run "qa_rejects_alert_email_with_two_at_signs" {
  command = plan

  variables {
    alert_email = "alerts@team@example.com"
  }

  expect_failures = [var.alert_email]
}

run "qa_rejects_alert_email_with_leading_space" {
  command = plan

  variables {
    alert_email = " alerts@example.com"
  }

  expect_failures = [var.alert_email]
}
