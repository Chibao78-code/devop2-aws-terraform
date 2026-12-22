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

# --- Alerts (Task 12) ---------------------------------------------------------
# One SNS topic for every environment. The CloudWatch alarms of envs/dev and
# envs/prod find it by name, because its ARN contains the account ID.

data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

data "aws_region" "current" {}

locals {
  alerts_topic_name = "devop2-alerts"
  account_id        = data.aws_caller_identity.current.account_id
  partition         = data.aws_partition.current.partition
  region            = data.aws_region.current.region

  # Built from its parts, so the topic policy can name the topic it belongs
  # to. Every alarm of this account and Region matches alarms_arn_pattern.
  alerts_topic_arn   = "arn:${local.partition}:sns:${local.region}:${local.account_id}:${local.alerts_topic_name}"
  alarms_arn_pattern = "arn:${local.partition}:cloudwatch:${local.region}:${local.account_id}:alarm:*"

  # Limits a service principal to requests made for the alarms of this
  # account and Region (confused deputy protection).
  cloudwatch_alarm_condition = {
    StringEquals = { "aws:SourceAccount" = local.account_id }
    ArnLike      = { "aws:SourceArn" = local.alarms_arn_pattern }
  }
}

# CloudWatch can publish to an encrypted topic only when the key is a customer
# managed key whose key policy lets CloudWatch use it. The AWS managed key
# aws/sns does not work, because its key policy cannot be changed
# (https://repost.aws/knowledge-center/cloudwatch-configure-alarm-sns).
# See docs/adr/0008-alert-topic-encryption.md.
resource "aws_kms_key" "alerts" {
  description             = "Encrypts the devop2-alerts SNS topic. CloudWatch alarms may use it to publish."
  enable_key_rotation     = true
  deletion_window_in_days = 7

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Without this statement nobody, not even the account, can manage or
        # delete the key. "Resource": "*" in a key policy means this key.
        Sid       = "AccountManagesTheKey"
        Effect    = "Allow"
        Principal = { AWS = "arn:${local.partition}:iam::${local.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "CloudWatchAlarmsUseTheKey"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey*"]
        Resource  = "*"
        Condition = local.cloudwatch_alarm_condition
      },
    ]
  })
}

resource "aws_kms_alias" "alerts" {
  name          = "alias/devop2-alerts"
  target_key_id = aws_kms_key.alerts.key_id
}

resource "aws_sns_topic" "alerts" {
  name              = local.alerts_topic_name
  kms_master_key_id = aws_kms_key.alerts.arn

  # Replaces the default topic policy, which lets any principal of the account
  # use the topic. Principals of this account still manage the topic through
  # their IAM policies; this policy only adds CloudWatch alarms as publishers,
  # as the AWS re:Post article above recommends.
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "CloudWatchAlarmsPublish"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = local.alerts_topic_arn
        Condition = local.cloudwatch_alarm_condition
      },
    ]
  })
}

# AWS sends a confirmation email; the subscription stays "Pending
# confirmation" until the recipient clicks the link. Terraform cannot do that.
resource "aws_sns_topic_subscription" "alert_email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# --- Cost allocation tags (Task 12) -------------------------------------------
# AWS lists a user-defined tag for activation only after it has seen the tag
# on a resource, up to 24 hours after the first deployment that uses it
# (provider documentation of aws_ce_cost_allocation_tag, v6.75.0). The switch
# stays off until then. The two tags have an identity each, so for_each keys
# them by name; the switch decides whether the set is empty.
resource "aws_ce_cost_allocation_tag" "this" {
  for_each = var.activate_cost_allocation_tags ? toset(["Project", "Environment"]) : toset([])

  tag_key = each.key
  status  = "Active"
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

# --- CI with GitHub Actions OIDC (Task 13) ------------------------------------
# GitHub Actions gets short-lived AWS credentials in exchange for the OIDC
# token of the job, so no access key is stored in GitHub. IAM trusts the token
# only for the subjects listed in each role. See
# docs/adr/0005-github-oidc-for-ci.md.

locals {
  github_oidc_host = "token.actions.githubusercontent.com"

  # The two subjects of jobs that only read: pull requests, and jobs on main
  # that run without a GitHub environment (GitHub OIDC reference, "Example
  # subject claims"). A job in a GitHub environment, a tag, another branch or
  # another repository gets a different sub and cannot use this role.
  ci_plan_subjects = [
    "${var.github_oidc_subject_prefix}:pull_request",
    "${var.github_oidc_subject_prefix}:ref:refs/heads/main",
  ]

  # State objects of the roots that CI plans. With use_lockfile the lock is
  # the object <key>.tflock next to the state.
  ci_state_keys    = ["dev/terraform.tfstate", "prod/terraform.tfstate"]
  state_bucket_arn = "arn:${local.partition}:s3:::${module.state_bucket.id}"
  ci_state_arns    = [for key in local.ci_state_keys : "${local.state_bucket_arn}/${key}"]
  ci_lock_arns     = [for key in local.ci_state_keys : "${local.state_bucket_arn}/${key}.tflock"]

  # The bootstrap state holds the alert and budget email addresses in plain
  # text (sensitive only hides them in plan output). CI never plans or
  # deploys bootstrap/, so every CI role gets this explicit Deny, which wins
  # over any Allow, including ReadOnlyAccess and PowerUserAccess.
  # s3:GetObjectVersion covers the older versions that versioning keeps.
  deny_bootstrap_state_statement = {
    Sid    = "DenyBootstrapState"
    Effect = "Deny"
    Action = [
      "s3:GetObject",
      "s3:GetObjectVersion",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:DeleteObjectVersion",
    ]
    Resource = ["${local.state_bucket_arn}/bootstrap/*"]
  }
}

# No thumbprint_list: it is optional in provider 6.75.0, and for GitHub AWS
# validates the certificate with its own trusted root CAs and ignores any
# thumbprint (provider documentation of aws_iam_openid_connect_provider,
# v6.75.0).
resource "aws_iam_openid_connect_provider" "github" {
  url = "https://${local.github_oidc_host}"

  # The audience that aws-actions/configure-aws-credentials asks for by
  # default.
  client_id_list = ["sts.amazonaws.com"]
}

resource "aws_iam_role" "ci_plan" {
  name                 = "devop2-ci-plan"
  description          = "GitHub Actions plans of dev and prod: read-only access, plus the lock objects of their state."
  max_session_duration = 3600

  # StringEquals with a list matches any one of the listed values exactly. No
  # StringLike and no wildcard: a token matches only if its sub is one of the
  # two subjects, character for character.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "GitHubActionsPlanJobs"
        Effect    = "Allow"
        Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
        Action    = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${local.github_oidc_host}:aud" = "sts.amazonaws.com"
            "${local.github_oidc_host}:sub" = local.ci_plan_subjects
          }
        }
      },
    ]
  })
}

# Read access to the resources and data sources that a plan refreshes, in
# every service (AWS managed policy reference, ReadOnlyAccess).
resource "aws_iam_role_policy_attachment" "ci_plan_read_only" {
  role       = aws_iam_role.ci_plan.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/ReadOnlyAccess"
}

# The S3 backend permissions of a plan (Terraform documentation, S3 backend,
# "S3 Bucket Permissions"): list the bucket, read the state, and read, write
# and delete the lock object. No s3:PutObject on the state: a plan never
# writes it. ReadOnlyAccess already grants the reads; they are listed here so
# the role keeps them if that policy changes.
#
# No KMS statement: the bucket encrypts with the AWS managed key aws/s3, whose
# key policy lets every principal of the account use it through S3 (the same
# reasoning as modules/app-iam). The first CI run confirms it.
resource "aws_iam_role_policy" "ci_plan_state" {
  name = "terraform-state-lock"
  role = aws_iam_role.ci_plan.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListStateBucket"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = [local.state_bucket_arn]
      },
      {
        Sid      = "ReadEnvironmentState"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = local.ci_state_arns
      },
      {
        Sid      = "LockEnvironmentState"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = local.ci_lock_arns
      },
    ]
  })
}

# A separate policy, so terraform-state-lock keeps only Allow statements.
resource "aws_iam_role_policy" "ci_plan_deny_bootstrap_state" {
  name = "deny-bootstrap-state"
  role = aws_iam_role.ci_plan.name

  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [local.deny_bootstrap_state_statement]
  })
}

# The role keeps only the policies named here. A policy attached by hand in
# the console shows up in the next plan and is removed by the next
# deployment (provider documentation, aws_iam_role_policy_attachments_exclusive
# and aws_iam_role_policies_exclusive, v6.75.0).
resource "aws_iam_role_policy_attachments_exclusive" "ci_plan" {
  role_name   = aws_iam_role.ci_plan.name
  policy_arns = [aws_iam_role_policy_attachment.ci_plan_read_only.policy_arn]
}

resource "aws_iam_role_policies_exclusive" "ci_plan" {
  role_name = aws_iam_role.ci_plan.name
  policy_names = [
    aws_iam_role_policy.ci_plan_state.name,
    aws_iam_role_policy.ci_plan_deny_bootstrap_state.name,
  ]
}
