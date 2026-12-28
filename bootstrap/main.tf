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

  # AWS needs about 5 weeks of usage data before it sends forecast alerts,
  # and it sends an actual alert only once per budget period (AWS Billing and
  # Cost Management User Guide, "Best practices for AWS Budgets", "Setting
  # budget alerts", read 2026-12-24). Without this alert, a new account would
  # get one email at 80 percent and none when the actual cost passes the
  # budget.
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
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
# No KMS statement: the backends send no encryption header, so the state and
# lock objects get the bucket default, SSE-KMS with the AWS managed key
# aws/s3, whose key policy lets every principal of the account use it through
# S3 (the same reasoning as modules/app-iam). The first CI run confirms it.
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

# --- CI deployments (Task 14) -------------------------------------------------
# One deployment role per environment. A deployment creates the instance role
# of modules/app-iam, so the role needs some IAM write permissions. They are
# limited to names that start with devop2-<env>-, and every role that a
# deployment creates must carry the permissions boundary below, so a change
# in the pipeline or in the Terraform code cannot create a role with more
# rights than the boundary. See docs/adr/0006-ci-apply-roles-and-plan-encryption.md.

locals {
  ci_apply_environments = toset(["dev", "prod"])

  # The environment that a deployment role must never touch.
  other_environment = { dev = "prod", prod = "dev" }

  iam_arn_prefix       = "arn:${local.partition}:iam::${local.account_id}"
  artifacts_bucket_arn = "arn:${local.partition}:s3:::${module.artifacts_bucket.id}"
  ssm_core_policy_arn  = "arn:${local.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# The upper limit for every role that a deployment role creates. A role with
# a boundary has only the permissions that both its own policies and the
# boundary allow (IAM User Guide, "Permissions boundaries for IAM entities").
# The boundary allows what the app role of modules/app-iam needs and nothing
# more: Session Manager, reading releases and decrypting them through S3. It
# has no IAM action, so a role under it can never create or change another
# role.
#
# The first three statements are the actions of the AWS managed policy
# AmazonSSMManagedInstanceCore, policy version v2, with Resource "*" as in
# that policy (AWS managed policy reference,
# https://docs.aws.amazon.com/aws-managed-policy/latest/reference/AmazonSSMManagedInstanceCore.html,
# read 2026-12-22). The boundary grants nothing by itself; the app role still
# gets these actions only from that managed policy.
resource "aws_iam_policy" "workload_boundary" {
  # checkov:skip=CKV_AWS_355: False positive. The check reads every aws_iam_policy as a policy that grants permissions; this one is only used as a permissions boundary, which grants nothing. Resource "*" copies AmazonSSMManagedInstanceCore, the policy that the app role really gets.
  # checkov:skip=CKV_AWS_290: False positive, as for CKV_AWS_355. The write actions without constraints (ssm:PutInventory, ssm:UpdateInstanceInformation, ec2messages:*) are those of AmazonSSMManagedInstanceCore, which the SSM Agent needs.
  # checkov:skip=CKV_AWS_288: False positive, as for CKV_AWS_355. ssm:GetParameter and ssm:GetParameters on "*" come from AmazonSSMManagedInstanceCore; the boundary only caps the app role, it does not add them.
  name        = "devop2-workload-boundary"
  description = "Permissions boundary for the roles that CI deployments create: Session Manager, reading app releases, and decrypting them through S3. No IAM action."

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "SystemsManagerCore"
        Effect = "Allow"
        Action = [
          "ssm:DescribeAssociation",
          "ssm:GetDeployablePatchSnapshotForInstance",
          "ssm:GetDocument",
          "ssm:DescribeDocument",
          "ssm:GetManifest",
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:ListAssociations",
          "ssm:ListInstanceAssociations",
          "ssm:PutInventory",
          "ssm:PutComplianceItems",
          "ssm:PutConfigurePackageResult",
          "ssm:UpdateAssociationStatus",
          "ssm:UpdateInstanceAssociationStatus",
          "ssm:UpdateInstanceInformation",
        ]
        Resource = "*"
      },
      {
        Sid    = "SessionManagerChannels"
        Effect = "Allow"
        Action = [
          "ssmmessages:CreateControlChannel",
          "ssmmessages:CreateDataChannel",
          "ssmmessages:OpenControlChannel",
          "ssmmessages:OpenDataChannel",
        ]
        Resource = "*"
      },
      {
        Sid    = "Ec2Messages"
        Effect = "Allow"
        Action = [
          "ec2messages:AcknowledgeMessage",
          "ec2messages:DeleteMessage",
          "ec2messages:FailMessage",
          "ec2messages:GetEndpoint",
          "ec2messages:GetMessages",
          "ec2messages:SendReply",
        ]
        Resource = "*"
      },
      {
        # The app role of each environment reads app/<env>/*, a part of this
        # resource.
        Sid      = "ReadAppReleases"
        Effect   = "Allow"
        Action   = "s3:GetObject"
        Resource = "${local.artifacts_bucket_arn}/app/*"
      },
      {
        # The release zips are encrypted with the AWS managed key aws/s3
        # (modules/secure-bucket). Its key policy lets every principal of the
        # account decrypt through S3, and the app role has no kms:Decrypt in
        # its own policies. A role with a boundary has only the permissions
        # that the boundary also allows (IAM User Guide, "Permissions
        # boundaries for IAM entities"), so without this statement the
        # boundary could cap the key policy grant and the release download
        # would fail. The statement grants nothing by itself. It covers only
        # keys of this account and Region, and only requests that S3 makes
        # for a caller of this account (AWS KMS condition keys
        # kms:ViaService and kms:CallerAccount).
        Sid      = "DecryptReleasesThroughS3"
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = "arn:${local.partition}:kms:${local.region}:${local.account_id}:key/*"
        Condition = {
          StringEquals = {
            "kms:ViaService"    = "s3.${local.region}.amazonaws.com"
            "kms:CallerAccount" = local.account_id
          }
        }
      },
    ]
  })
}

resource "aws_iam_role" "ci_apply" {
  for_each = local.ci_apply_environments

  name                 = "devop2-ci-apply-${each.key}"
  description          = "GitHub Actions deployments of ${each.key}: PowerUserAccess, IAM limited to devop2-${each.key}-* roles with the workload boundary, and the state of ${each.key}."
  max_session_duration = 3600

  # Exactly one subject: a job that runs in the GitHub environment of the same
  # name (GitHub OIDC reference, "Example subject claims"). The environment
  # allows deployments from main only, and prod waits for a reviewer, so the
  # token exists only for a reviewed deployment from main.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "GitHubActionsDeployment${title(each.key)}"
        Effect    = "Allow"
        Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
        Action    = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${local.github_oidc_host}:aud" = "sts.amazonaws.com"
            "${local.github_oidc_host}:sub" = "${var.github_oidc_subject_prefix}:environment:${each.key}"
          }
        }
      },
    ]
  })
}

# All services except most of IAM, Organizations and Account (AWS managed
# policy reference, PowerUserAccess, policy version v12, read 2026-12-22). Of
# IAM it keeps iam:CreateServiceLinkedRole, iam:DeleteServiceLinkedRole and
# iam:ListRoles, which the load balancer and Auto Scaling need.
resource "aws_iam_role_policy_attachment" "ci_apply_power_user" {
  for_each = local.ci_apply_environments

  role       = aws_iam_role.ci_apply[each.key].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/PowerUserAccess"
}

# The IAM calls of modules/app-iam and of data "aws_iam_policy", and nothing
# else. Action names and condition keys from the Service Authorization
# Reference, "Actions defined by AWS Identity and Access Management (IAM)"
# (read 2026-12-22); the calls from the provider source, v6.75.0
# (internal/service/iam/role.go and policy_data_source.go).
resource "aws_iam_role_policy" "ci_apply_iam" {
  for_each = local.ci_apply_environments

  name = "manage-workload-roles"
  role = aws_iam_role.ci_apply[each.key].name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # iam:PermissionsBoundary is the boundary in the request for
        # CreateRole and PutRolePermissionsBoundary, and the boundary that the
        # role already has for the other actions. A role without the boundary
        # cannot be created, given permissions or given a new trust policy.
        Sid    = "ChangeRolesThatHaveTheBoundary"
        Effect = "Allow"
        Action = [
          "iam:CreateRole",
          "iam:PutRolePermissionsBoundary",
          "iam:PutRolePolicy",
          "iam:DeleteRolePolicy",
          "iam:DetachRolePolicy",
          "iam:UpdateAssumeRolePolicy",
        ]
        Resource = "${local.iam_arn_prefix}:role/devop2-${each.key}-*"
        Condition = {
          StringEquals = { "iam:PermissionsBoundary" = aws_iam_policy.workload_boundary.arn }
        }
      },
      {
        # The only managed policy that a deployment may attach.
        Sid      = "AttachOnlyTheSystemsManagerPolicy"
        Effect   = "Allow"
        Action   = "iam:AttachRolePolicy"
        Resource = "${local.iam_arn_prefix}:role/devop2-${each.key}-*"
        Condition = {
          StringEquals = {
            "iam:PolicyARN"           = local.ssm_core_policy_arn
            "iam:PermissionsBoundary" = aws_iam_policy.workload_boundary.arn
          }
        }
      },
      {
        # Reads, tags and the removal of a role. Tags are needed because
        # CreateRole with tags also checks iam:TagRole. None of these
        # actions changes what a role may do.
        Sid    = "ManageWorkloadRoles"
        Effect = "Allow"
        Action = [
          "iam:GetRole",
          "iam:GetRolePolicy",
          "iam:ListRolePolicies",
          "iam:ListAttachedRolePolicies",
          "iam:ListInstanceProfilesForRole",
          "iam:ListRoleTags",
          "iam:TagRole",
          "iam:UntagRole",
          "iam:UpdateRole",
          "iam:UpdateRoleDescription",
          "iam:DeleteRole",
        ]
        Resource = "${local.iam_arn_prefix}:role/devop2-${each.key}-*"
      },
      {
        Sid    = "ManageWorkloadInstanceProfiles"
        Effect = "Allow"
        Action = [
          "iam:CreateInstanceProfile",
          "iam:GetInstanceProfile",
          "iam:ListInstanceProfileTags",
          "iam:TagInstanceProfile",
          "iam:UntagInstanceProfile",
          "iam:AddRoleToInstanceProfile",
          "iam:RemoveRoleFromInstanceProfile",
          "iam:DeleteInstanceProfile",
        ]
        Resource = "${local.iam_arn_prefix}:instance-profile/devop2-${each.key}-*"
      },
      {
        # AddRoleToInstanceProfile and the launch template pass the app role
        # to EC2; no other service may receive it.
        Sid      = "PassWorkloadRolesToEc2"
        Effect   = "Allow"
        Action   = "iam:PassRole"
        Resource = "${local.iam_arn_prefix}:role/devop2-${each.key}-*"
        Condition = {
          StringEquals = { "iam:PassedToService" = "ec2.amazonaws.com" }
        }
      },
      {
        # data "aws_iam_policy" of the roots reads the boundary, and the
        # attachment refers to the managed policy.
        Sid    = "ReadTheBoundaryAndTheSystemsManagerPolicy"
        Effect = "Allow"
        Action = [
          "iam:GetPolicy",
          "iam:GetPolicyVersion",
          "iam:ListPolicyTags",
        ]
        Resource = [
          aws_iam_policy.workload_boundary.arn,
          local.ssm_core_policy_arn,
        ]
      },
      {
        # data "aws_iam_policy" finds the boundary by name with ListPolicies,
        # an action without a resource type, so Resource must be "*".
        Sid      = "FindPoliciesByName"
        Effect   = "Allow"
        Action   = "iam:ListPolicies"
        Resource = "*"
      },
      {
        # Explicit Deny wins over every Allow, also over a policy that someone
        # might attach to this role later.
        Sid      = "DenyBoundaryRemoval"
        Effect   = "Deny"
        Action   = "iam:DeleteRolePermissionsBoundary"
        Resource = "*"
      },
      {
        Sid    = "DenyBoundaryChanges"
        Effect = "Deny"
        Action = [
          "iam:CreatePolicyVersion",
          "iam:DeletePolicy",
          "iam:DeletePolicyVersion",
          "iam:SetDefaultPolicyVersion",
        ]
        Resource = aws_iam_policy.workload_boundary.arn
      },
    ]
  })
}

# The S3 backend permissions of a deployment (Terraform documentation, S3
# backend, "S3 Bucket Permissions"): list the bucket, read and write the
# state, and read, write and delete the lock object. PowerUserAccess already
# allows all of S3, so the Allow statements only document the need; the Deny
# statements are what keeps a role away from the bootstrap state and from
# the state and releases of the other environment.
resource "aws_iam_role_policy" "ci_apply_state" {
  for_each = local.ci_apply_environments

  name = "terraform-state"
  role = aws_iam_role.ci_apply[each.key].name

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
        Sid      = "ReadAndWriteEnvironmentState"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = ["${local.state_bucket_arn}/${each.key}/terraform.tfstate"]
      },
      {
        Sid      = "LockEnvironmentState"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = ["${local.state_bucket_arn}/${each.key}/terraform.tfstate.tflock"]
      },
      local.deny_bootstrap_state_statement,
      {
        Sid    = "DenyOtherEnvironment"
        Effect = "Deny"
        Action = [
          "s3:GetObject",
          "s3:GetObjectVersion",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:DeleteObjectVersion",
        ]
        Resource = [
          "${local.state_bucket_arn}/${local.other_environment[each.key]}/*",
          "${local.artifacts_bucket_arn}/app/${local.other_environment[each.key]}/*",
        ]
      },
    ]
  })
}

# PowerUserAccess reaches every bootstrap resource outside IAM, and a policy
# attached later could reach the IAM ones too. A deployment of dev or prod
# never needs to change them: the roots only read the parameter, the topic
# and the boundary through data sources. These Deny statements win over every
# Allow, so a deployment role cannot weaken the state and artifacts buckets,
# silence the alerts, point the environments at another bucket, remove the
# budget or change the CI roles and their OIDC provider. Two more statements
# deny account-level settings that no deployment needs: the S3 Block Public
# Access of the account and the activation of cost allocation tags.
#
# Action names and resource types from the Service Authorization Reference
# for Amazon S3, AWS KMS, Amazon SNS, AWS Systems Manager, AWS Budget Service,
# AWS Cost Explorer Service and IAM, and the AWS Billing User Guide for
# aws-portal (read 2026-12-22). Every ARN comes from a
# resource of this root.
resource "aws_iam_role_policy" "ci_apply_protect_bootstrap" {
  for_each = local.ci_apply_environments

  name = "protect-bootstrap"
  role = aws_iam_role.ci_apply[each.key].name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Bucket-level writes only, on the bucket ARNs without /*: the objects
        # stay writable, so a deployment still uploads app/<env>/* and writes
        # its state. Several APIs share one action: DeleteBucketLifecycle
        # needs s3:PutLifecycleConfiguration, DeleteBucketEncryption
        # s3:PutEncryptionConfiguration, DeletePublicAccessBlock
        # s3:PutBucketPublicAccessBlock and DeleteBucketReplication
        # s3:PutReplicationConfiguration.
        Sid    = "DenyBootstrapBucketSettings"
        Effect = "Deny"
        Action = [
          "s3:DeleteBucket*",
          "s3:PutBucket*",
          "s3:PutAccelerateConfiguration",
          "s3:PutAnalyticsConfiguration",
          "s3:PutEncryptionConfiguration",
          "s3:PutIntelligentTieringConfiguration",
          "s3:PutInventoryConfiguration",
          "s3:PutLifecycleConfiguration",
          "s3:PutMetricsConfiguration",
          "s3:PutReplicationConfiguration",
        ]
        Resource = [local.state_bucket_arn, local.artifacts_bucket_arn]
      },
      {
        # DeleteAlias and UpdateAlias are checked on the alias and on the key.
        # A grant lets another principal use the key without a change to the
        # key policy; CreateGrant, RetireGrant and RevokeGrant have the
        # resource type key.
        Sid    = "DenyAlertKeyChanges"
        Effect = "Deny"
        Action = [
          "kms:CreateGrant",
          "kms:DeleteAlias",
          "kms:DisableKey",
          "kms:DisableKeyRotation",
          "kms:PutKeyPolicy",
          "kms:RetireGrant",
          "kms:RevokeGrant",
          "kms:ScheduleKeyDeletion",
          "kms:UpdateAlias",
        ]
        Resource = [aws_kms_key.alerts.arn, aws_kms_alias.alerts.arn]
      },
      {
        # SetSubscriptionAttributes too: a filter policy on the email
        # subscription would drop every alarm without an error.
        Sid    = "DenyAlertTopicChanges"
        Effect = "Deny"
        Action = [
          "sns:AddPermission",
          "sns:DeleteTopic",
          "sns:RemovePermission",
          "sns:SetSubscriptionAttributes",
          "sns:SetTopicAttributes",
          "sns:Subscribe",
          "sns:Unsubscribe",
        ]
        Resource = [aws_sns_topic.alerts.arn]
      },
      {
        # The roots read this parameter to find the artifacts bucket.
        Sid    = "DenyArtifactsParameterChanges"
        Effect = "Deny"
        Action = [
          "ssm:DeleteParameter",
          "ssm:DeleteParameters",
          "ssm:PutParameter",
        ]
        Resource = [aws_ssm_parameter.artifacts_bucket_name.arn]
      },
      {
        # Budgets supports resource-level permissions: budget/<name>, and
        # budget/<name>/action/<id> for budget actions. ModifyBudget covers
        # creating, updating and deleting the budget, its notifications and
        # its subscribers.
        Sid    = "DenyBudgetChanges"
        Effect = "Deny"
        Action = [
          "budgets:CreateBudgetAction",
          "budgets:DeleteBudgetAction",
          "budgets:ExecuteBudgetAction",
          "budgets:ModifyBudget",
          "budgets:TagResource",
          "budgets:UntagResource",
          "budgets:UpdateBudgetAction",
        ]
        Resource = [aws_budgets_budget.monthly.arn, "${aws_budgets_budget.monthly.arn}/action/*"]
      },
      {
        # The CI roles, the deployment role itself included. The Allow
        # statements of manage-workload-roles name devop2-<env>-* only; this
        # Deny also holds against a policy attached by hand later.
        Sid    = "DenyCiRoleChanges"
        Effect = "Deny"
        Action = [
          "iam:AttachRolePolicy",
          "iam:CreateRole",
          "iam:DeleteRole",
          "iam:DeleteRolePermissionsBoundary",
          "iam:DeleteRolePolicy",
          "iam:DetachRolePolicy",
          "iam:PassRole",
          "iam:PutRolePermissionsBoundary",
          "iam:PutRolePolicy",
          "iam:TagRole",
          "iam:UntagRole",
          "iam:UpdateAssumeRolePolicy",
          "iam:UpdateRole",
          "iam:UpdateRoleDescription",
        ]
        Resource = ["${local.iam_arn_prefix}:role/devop2-ci-*"]
      },
      {
        # Every write with the resource type oidc-provider, except the create
        # action. UpdateOpenIDConnectProvider changes the Identity Center
        # settings of the provider; PowerUserAccess leaves out iam:*, so this
        # holds against a policy attached later.
        Sid    = "DenyOidcProviderChanges"
        Effect = "Deny"
        Action = [
          "iam:AddClientIDToOpenIDConnectProvider",
          "iam:DeleteOpenIDConnectProvider",
          "iam:RemoveClientIDFromOpenIDConnectProvider",
          "iam:TagOpenIDConnectProvider",
          "iam:UntagOpenIDConnectProvider",
          "iam:UpdateOpenIDConnectProvider",
          "iam:UpdateOpenIDConnectProviderThumbprint",
        ]
        Resource = [aws_iam_openid_connect_provider.github.arn]
      },
      {
        # Account operations of S3 have no resource type, so "*" is the only
        # resource that matches. The account-level DeletePublicAccessBlock
        # also needs s3:PutAccountPublicAccessBlock; S3 has no separate
        # delete action (S3 User Guide, "Required permissions for Amazon S3
        # API operations", account operations). The bucket-level setting is
        # s3:PutBucketPublicAccessBlock and stays allowed for buckets that
        # bootstrap/ does not own.
        Sid      = "DenyAccountPublicAccessBlockChanges"
        Effect   = "Deny"
        Action   = ["s3:PutAccountPublicAccessBlock"]
        Resource = ["*"]
      },
      {
        # bootstrap/ activates the cost allocation tags. Cost Explorer lists
        # no resource type for UpdateCostAllocationTagsStatus, so the Deny
        # names "*". Its table of API operations lists two IAM actions for
        # this call: ce:UpdateCostAllocationTagsStatus and the older billing
        # action aws-portal:ModifyBilling, which the Billing User Guide maps
        # to the newer actions (aws-portal reached the end of standard
        # support in July 2023). Both are denied, so the Deny also holds in
        # an account that still evaluates the older action. No deployment
        # changes a billing setting.
        Sid    = "DenyCostAllocationTagChanges"
        Effect = "Deny"
        Action = [
          "aws-portal:ModifyBilling",
          "ce:UpdateCostAllocationTagsStatus",
        ]
        Resource = ["*"]
      },
    ]
  })
}

resource "aws_iam_role_policy_attachments_exclusive" "ci_apply" {
  for_each = local.ci_apply_environments

  role_name   = aws_iam_role.ci_apply[each.key].name
  policy_arns = [aws_iam_role_policy_attachment.ci_apply_power_user[each.key].policy_arn]
}

resource "aws_iam_role_policies_exclusive" "ci_apply" {
  for_each = local.ci_apply_environments

  role_name = aws_iam_role.ci_apply[each.key].name
  policy_names = [
    aws_iam_role_policy.ci_apply_iam[each.key].name,
    aws_iam_role_policy.ci_apply_state[each.key].name,
    aws_iam_role_policy.ci_apply_protect_bootstrap[each.key].name,
  ]
}
