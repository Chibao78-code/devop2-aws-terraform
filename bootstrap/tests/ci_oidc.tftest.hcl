# The GitHub Actions OIDC provider and the read-only plan role for pull
# requests (Task 13). The AWS provider is mocked, so no credentials are
# needed. The random provider runs for real.
#
# 123456789012 is the example account ID of the AWS documentation, not a real
# account. The subject prefix below is an example in the immutable format
# repo:<owner>@<owner id>/<repo>@<repo id>
# (https://docs.github.com/en/actions/reference/security/oidc).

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

  # Under command = apply the provider checks that the alert subscription
  # (Task 12) gets a topic ARN in the AWS format.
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

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::123456789012:role/devop2-ci-plan"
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

run "oidc_provider_for_github_actions" {
  command = apply

  assert {
    condition     = aws_iam_openid_connect_provider.github.url == "https://token.actions.githubusercontent.com"
    error_message = "The OIDC provider must use the GitHub Actions issuer https://token.actions.githubusercontent.com."
  }

  assert {
    condition     = tolist(aws_iam_openid_connect_provider.github.client_id_list) == tolist(["sts.amazonaws.com"])
    error_message = "The OIDC provider must accept exactly one audience, sts.amazonaws.com, the default of aws-actions/configure-aws-credentials."
  }

  assert {
    condition     = output.github_oidc_provider_arn == aws_iam_openid_connect_provider.github.arn
    error_message = "The github_oidc_provider_arn output must be the ARN of the OIDC provider."
  }
}

run "plan_role_trusts_only_two_exact_subjects" {
  command = apply

  assert {
    condition     = aws_iam_role.ci_plan.name == "devop2-ci-plan"
    error_message = "The plan role must be named devop2-ci-plan."
  }

  assert {
    condition     = aws_iam_role.ci_plan.max_session_duration == 3600
    error_message = "The plan role must limit a session to 3600 seconds."
  }

  assert {
    condition     = length(jsondecode(aws_iam_role.ci_plan.assume_role_policy).Statement) == 1
    error_message = "The trust policy must have exactly one statement."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role.ci_plan.assume_role_policy).Statement :
      s.Effect == "Allow" &&
      s.Action == "sts:AssumeRoleWithWebIdentity" &&
      s.Principal == { Federated = aws_iam_openid_connect_provider.github.arn }
    ])
    error_message = "The trust statement must allow sts:AssumeRoleWithWebIdentity to the GitHub OIDC provider only."
  }

  # StringEquals is the only operator: no StringLike, no ForAnyValue, so no
  # pattern can widen the match.
  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role.ci_plan.assume_role_policy).Statement :
      keys(s.Condition) == ["StringEquals"]
    ])
    error_message = "The trust policy must use StringEquals only, never StringLike."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role.ci_plan.assume_role_policy).Statement :
      toset(keys(s.Condition.StringEquals)) == toset([
        "token.actions.githubusercontent.com:aud",
        "token.actions.githubusercontent.com:sub",
      ])
    ])
    error_message = "The trust policy must check exactly the aud and sub claims of the GitHub token."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role.ci_plan.assume_role_policy).Statement :
      s.Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
    ])
    error_message = "The trust policy must require the audience sts.amazonaws.com."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role.ci_plan.assume_role_policy).Statement :
      length(s.Condition.StringEquals["token.actions.githubusercontent.com:sub"]) == 2 &&
      toset(s.Condition.StringEquals["token.actions.githubusercontent.com:sub"]) == toset([
        "repo:example-owner@1000/example-repo@2000:pull_request",
        "repo:example-owner@1000/example-repo@2000:ref:refs/heads/main",
      ])
    ])
    error_message = "The trust policy must list exactly two subjects: <prefix>:pull_request and <prefix>:ref:refs/heads/main."
  }

  # * and ? are the wildcards of IAM string patterns.
  assert {
    condition = alltrue(flatten([
      for s in jsondecode(aws_iam_role.ci_plan.assume_role_policy).Statement : [
        for v in s.Condition.StringEquals["token.actions.githubusercontent.com:sub"] :
        !strcontains(v, "*") && !strcontains(v, "?")
      ]
    ]))
    error_message = "No subject in the trust policy may contain a wildcard."
  }

  assert {
    condition     = output.ci_plan_role_arn == aws_iam_role.ci_plan.arn
    error_message = "The ci_plan_role_arn output must be the ARN of the plan role."
  }
}

run "plan_role_reads_everything_and_writes_only_lock_objects" {
  command = apply

  assert {
    condition     = aws_iam_role_policy_attachment.ci_plan_read_only.role == "devop2-ci-plan" && aws_iam_role_policy_attachment.ci_plan_read_only.policy_arn == "arn:aws:iam::aws:policy/ReadOnlyAccess"
    error_message = "The plan role must have the AWS managed policy ReadOnlyAccess."
  }

  # The exclusive resources keep the role at exactly these policies.
  assert {
    condition     = aws_iam_role_policy_attachments_exclusive.ci_plan.role_name == "devop2-ci-plan" && toset(aws_iam_role_policy_attachments_exclusive.ci_plan.policy_arns) == toset(["arn:aws:iam::aws:policy/ReadOnlyAccess"])
    error_message = "ReadOnlyAccess must be the only managed policy of the plan role."
  }

  assert {
    condition = aws_iam_role_policies_exclusive.ci_plan.role_name == "devop2-ci-plan" && toset(aws_iam_role_policies_exclusive.ci_plan.policy_names) == toset([
      aws_iam_role_policy.ci_plan_state.name,
      aws_iam_role_policy.ci_plan_deny_bootstrap_state.name,
    ])
    error_message = "The state policy and the bootstrap state Deny must be the only inline policies of the plan role."
  }

  assert {
    condition     = aws_iam_role_policy.ci_plan_state.role == "devop2-ci-plan"
    error_message = "The state policy must belong to the plan role."
  }

  # Only these four S3 actions, never an action pattern such as s3:*.
  assert {
    condition = alltrue(flatten([
      for s in jsondecode(aws_iam_role_policy.ci_plan_state.policy).Statement : [
        for a in flatten([s.Action]) :
        s.Effect == "Allow" && contains(["s3:ListBucket", "s3:GetObject", "s3:PutObject", "s3:DeleteObject"], a)
      ]
    ]))
    error_message = "The state policy may allow only s3:ListBucket, s3:GetObject, s3:PutObject and s3:DeleteObject."
  }

  # A plan writes and deletes the lock object only; it never writes the
  # state itself.
  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role_policy.ci_plan_state.policy).Statement :
      length(setintersection(toset(flatten([s.Action])), toset(["s3:PutObject", "s3:DeleteObject"]))) == 0 ||
      alltrue([for r in flatten([s.Resource]) : endswith(r, ".tflock")])
    ])
    error_message = "s3:PutObject and s3:DeleteObject may apply to .tflock objects only, never to a state object."
  }

  assert {
    condition = toset(flatten([
      for s in jsondecode(aws_iam_role_policy.ci_plan_state.policy).Statement :
      flatten([s.Resource]) if contains(flatten([s.Action]), "s3:PutObject")
      ])) == toset([
      "arn:aws:s3:::${output.state_bucket_name}/dev/terraform.tfstate.tflock",
      "arn:aws:s3:::${output.state_bucket_name}/prod/terraform.tfstate.tflock",
    ])
    error_message = "s3:PutObject must cover exactly the lock objects of dev and prod."
  }

  assert {
    condition = toset(flatten([
      for s in jsondecode(aws_iam_role_policy.ci_plan_state.policy).Statement :
      flatten([s.Resource]) if contains(flatten([s.Action]), "s3:DeleteObject")
      ])) == toset([
      "arn:aws:s3:::${output.state_bucket_name}/dev/terraform.tfstate.tflock",
      "arn:aws:s3:::${output.state_bucket_name}/prod/terraform.tfstate.tflock",
    ])
    error_message = "s3:DeleteObject must cover exactly the lock objects of dev and prod."
  }

  assert {
    condition = toset(flatten([
      for s in jsondecode(aws_iam_role_policy.ci_plan_state.policy).Statement :
      flatten([s.Resource]) if contains(flatten([s.Action]), "s3:GetObject")
      ])) == toset([
      "arn:aws:s3:::${output.state_bucket_name}/dev/terraform.tfstate",
      "arn:aws:s3:::${output.state_bucket_name}/prod/terraform.tfstate",
      "arn:aws:s3:::${output.state_bucket_name}/dev/terraform.tfstate.tflock",
      "arn:aws:s3:::${output.state_bucket_name}/prod/terraform.tfstate.tflock",
    ])
    error_message = "s3:GetObject must cover exactly the state and lock objects of dev and prod."
  }

  assert {
    condition = toset(flatten([
      for s in jsondecode(aws_iam_role_policy.ci_plan_state.policy).Statement :
      flatten([s.Resource]) if contains(flatten([s.Action]), "s3:ListBucket")
    ])) == toset(["arn:aws:s3:::${output.state_bucket_name}"])
    error_message = "s3:ListBucket must cover the state bucket only."
  }
}

# ReadOnlyAccess allows s3:Get* on every object, and the bootstrap state holds
# the alert and budget email addresses in plain text. An explicit Deny wins
# over every Allow, so the plan role can read neither the current object nor
# an older version of it (s3:GetObjectVersion).
run "plan_role_cannot_read_the_bootstrap_state" {
  command = apply

  assert {
    condition     = aws_iam_role_policy.ci_plan_deny_bootstrap_state.role == "devop2-ci-plan" && aws_iam_role_policy.ci_plan_deny_bootstrap_state.name == "deny-bootstrap-state"
    error_message = "The plan role must have the inline policy deny-bootstrap-state."
  }

  assert {
    condition     = length(jsondecode(aws_iam_role_policy.ci_plan_deny_bootstrap_state.policy).Statement) == 1
    error_message = "deny-bootstrap-state must have exactly one statement."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role_policy.ci_plan_deny_bootstrap_state.policy).Statement :
      s.Effect == "Deny" &&
      toset(flatten([s.Resource])) == toset(["arn:aws:s3:::${output.state_bucket_name}/bootstrap/*"]) &&
      contains(flatten([s.Action]), "s3:GetObject") &&
      contains(flatten([s.Action]), "s3:GetObjectVersion")
    ])
    error_message = "deny-bootstrap-state must deny s3:GetObject and s3:GetObjectVersion on <state bucket>/bootstrap/*."
  }

  # The Deny names the bootstrap folder only; dev/ and prod/ stay readable.
  assert {
    condition = alltrue(flatten([
      for s in jsondecode(aws_iam_role_policy.ci_plan_deny_bootstrap_state.policy).Statement : [
        for r in flatten([s.Resource]) : !strcontains(r, "/dev/") && !strcontains(r, "/prod/")
      ]
    ]))
    error_message = "deny-bootstrap-state must not cover the dev or prod state."
  }
}

# The prefix of this repository, as in terraform.tfvars, passes validation.
run "accepts_the_prefix_of_this_repository" {
  command = plan

  variables {
    github_oidc_subject_prefix = "repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476"
  }

  assert {
    condition     = var.github_oidc_subject_prefix == "repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476"
    error_message = "The subject prefix of this repository must pass validation."
  }
}

# Repository names may hold dots and underscores.
run "accepts_repository_name_with_dot_and_underscore" {
  command = plan

  variables {
    github_oidc_subject_prefix = "repo:octo-org@123456/octo.repo_2@456789"
  }

  assert {
    condition     = var.github_oidc_subject_prefix == "repo:octo-org@123456/octo.repo_2@456789"
    error_message = "A repository name with a dot and an underscore must pass validation."
  }
}

run "rejects_subject_prefix_with_wildcard" {
  command = plan

  variables {
    github_oidc_subject_prefix = "repo:example-owner@1000/*"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}

run "rejects_subject_prefix_with_wildcard_id" {
  command = plan

  variables {
    github_oidc_subject_prefix = "repo:example-owner@1000/example-repo@*"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}

run "rejects_subject_prefix_without_repo_scheme" {
  command = plan

  variables {
    github_oidc_subject_prefix = "example-owner@1000/example-repo@2000"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}

# The previous format, without IDs, does not match the tokens of a
# repository created after 2026-07-15.
run "rejects_subject_prefix_in_the_previous_format" {
  command = plan

  variables {
    github_oidc_subject_prefix = "repo:example-owner/example-repo"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}

# The prefix stops at the repository; the role adds the event or the branch.
run "rejects_subject_prefix_with_an_event" {
  command = plan

  variables {
    github_oidc_subject_prefix = "repo:example-owner@1000/example-repo@2000:pull_request"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}

run "rejects_subject_prefix_with_a_name_as_id" {
  command = plan

  variables {
    github_oidc_subject_prefix = "repo:example-owner@owner/example-repo@2000"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}

run "rejects_empty_subject_prefix" {
  command = plan

  variables {
    github_oidc_subject_prefix = ""
  }

  expect_failures = [var.github_oidc_subject_prefix]
}
