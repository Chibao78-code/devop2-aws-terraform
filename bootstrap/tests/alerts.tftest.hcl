# The alert topic, its KMS key, the email subscription and the cost
# allocation tags (Task 12). The AWS provider is mocked, so no credentials
# are needed. The random provider runs for real.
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

  # Under command = apply the provider checks that the subscription gets a
  # topic ARN in the AWS format.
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

run "alerts_key_topic_and_subscription" {
  command = apply

  assert {
    condition     = aws_kms_key.alerts.enable_key_rotation == true
    error_message = "The alerts key must rotate its key material every year."
  }

  assert {
    condition     = aws_kms_key.alerts.deletion_window_in_days == 7
    error_message = "The alerts key must have a deletion window of 7 days."
  }

  assert {
    condition     = aws_kms_alias.alerts.name == "alias/devop2-alerts" && aws_kms_alias.alerts.target_key_id == aws_kms_key.alerts.key_id
    error_message = "The alias alias/devop2-alerts must point to the alerts key."
  }

  assert {
    condition     = aws_sns_topic.alerts.name == "devop2-alerts" && output.alerts_topic_name == "devop2-alerts"
    error_message = "The topic must be devop2-alerts, and the root must output its name; envs/* find it by this name."
  }

  assert {
    condition     = aws_sns_topic.alerts.kms_master_key_id == aws_kms_key.alerts.arn
    error_message = "The topic must be encrypted with the alerts key, not with aws/sns."
  }

  assert {
    condition     = aws_sns_topic_subscription.alert_email.protocol == "email"
    error_message = "The subscription must use the email protocol."
  }

  assert {
    condition     = aws_sns_topic_subscription.alert_email.endpoint == var.alert_email
    error_message = "The subscription must send to alert_email."
  }

  assert {
    condition     = aws_sns_topic_subscription.alert_email.topic_arn == aws_sns_topic.alerts.arn
    error_message = "The subscription must belong to the alerts topic."
  }
}

# The policies are plain JSON strings, so the asserts decode them.
run "key_policy_lets_the_account_manage_and_cloudwatch_use_the_key" {
  command = plan

  assert {
    condition = anytrue([
      for s in jsondecode(aws_kms_key.alerts.policy).Statement :
      s.Effect == "Allow" &&
      s.Principal == { AWS = "arn:aws:iam::123456789012:root" } &&
      s.Action == "kms:*" &&
      s.Resource == "*"
    ])
    error_message = "The key policy must give the account (arn:aws:iam::<account>:root) full control of the key, or nobody can manage it."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(aws_kms_key.alerts.policy).Statement :
      s.Effect == "Allow" &&
      s.Principal == { Service = "cloudwatch.amazonaws.com" } &&
      toset(s.Action) == toset(["kms:Decrypt", "kms:GenerateDataKey*"]) &&
      try(s.Condition.StringEquals["aws:SourceAccount"], null) == "123456789012" &&
      try(s.Condition.ArnLike["aws:SourceArn"], null) == "arn:aws:cloudwatch:ap-southeast-1:123456789012:alarm:*"
    ])
    error_message = "The key policy must let cloudwatch.amazonaws.com use kms:Decrypt and kms:GenerateDataKey*, only for alarms of this account and Region."
  }

  # Only these two statements: no other principal may use the key.
  assert {
    condition     = length(jsondecode(aws_kms_key.alerts.policy).Statement) == 2
    error_message = "The key policy must have exactly two statements: the account and CloudWatch."
  }
}

run "topic_policy_lets_only_cloudwatch_alarms_of_this_account_publish" {
  command = plan

  assert {
    condition     = length(jsondecode(aws_sns_topic.alerts.policy).Statement) == 1
    error_message = "The topic policy must have exactly one statement."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_sns_topic.alerts.policy).Statement :
      s.Effect == "Allow" &&
      s.Principal == { Service = "cloudwatch.amazonaws.com" } &&
      s.Action == "sns:Publish" &&
      s.Resource == "arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts" &&
      try(s.Condition.StringEquals["aws:SourceAccount"], null) == "123456789012" &&
      try(s.Condition.ArnLike["aws:SourceArn"], null) == "arn:aws:cloudwatch:ap-southeast-1:123456789012:alarm:*"
    ])
    error_message = "The topic policy must let cloudwatch.amazonaws.com publish to devop2-alerts, only for alarms of this account and Region."
  }
}

run "cost_allocation_tags_are_off_by_default" {
  command = plan

  assert {
    condition     = var.activate_cost_allocation_tags == false
    error_message = "activate_cost_allocation_tags must default to false: AWS lists a tag for activation only about 24 hours after it first sees it."
  }

  assert {
    condition     = length(aws_ce_cost_allocation_tag.this) == 0
    error_message = "No cost allocation tag may be managed while activate_cost_allocation_tags is false."
  }
}

run "cost_allocation_tags_are_active_when_switched_on" {
  command = plan

  variables {
    activate_cost_allocation_tags = true
  }

  assert {
    condition     = toset(keys(aws_ce_cost_allocation_tag.this)) == toset(["Project", "Environment"])
    error_message = "With activate_cost_allocation_tags = true there must be exactly the tags Project and Environment."
  }

  assert {
    condition = alltrue([
      for k, t in aws_ce_cost_allocation_tag.this : t.tag_key == k && t.status == "Active"
    ])
    error_message = "Each cost allocation tag must use its own key and status Active."
  }
}

run "rejects_alert_email_without_at_sign" {
  command = plan

  variables {
    alert_email = "alerts.example.com"
  }

  expect_failures = [var.alert_email]
}

run "rejects_alert_email_without_domain_dot" {
  command = plan

  variables {
    alert_email = "alerts@example"
  }

  expect_failures = [var.alert_email]
}

run "rejects_alert_email_with_space" {
  command = plan

  variables {
    alert_email = "alerts @example.com"
  }

  expect_failures = [var.alert_email]
}

run "rejects_empty_alert_email" {
  command = plan

  variables {
    alert_email = ""
  }

  expect_failures = [var.alert_email]
}
