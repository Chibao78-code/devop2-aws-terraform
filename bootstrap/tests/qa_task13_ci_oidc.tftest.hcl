# QA checks for the Task 13 review: the GitHub Actions OIDC provider and the
# plan role, beyond tests/ci_oidc.tftest.hcl. The AWS provider is mocked, so
# no credentials are needed. The random provider runs for real.
#
# Unlike tests/ci_oidc.tftest.hcl, this file does not set
# github_oidc_subject_prefix in its variables block, so the runs below use
# the value of bootstrap/terraform.tfvars. That proves the committed prefix,
# not only an example.
#
# 123456789012 and 111122223333 are the example account IDs of the AWS
# documentation, not real accounts. The owner ID 193848033 and the repository
# ID 1500449476 are public: owner.id and id in
# https://api.github.com/repos/Chibao78-code/devop2-aws-terraform (read
# 2026-12-22).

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

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::123456789012:role/devop2-ci-plan"
    }
  }
}

variables {
  budget_email = "budget@example.com"
  alert_email  = "alerts@example.com"
}

# The committed prefix holds the owner ID and the repository ID of this
# repository in the immutable format, and the trust policy lists exactly the
# two subjects built from it.
run "qa_committed_prefix_gives_the_two_subjects_of_this_repository" {
  command = apply

  assert {
    condition     = var.github_oidc_subject_prefix == "repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476"
    error_message = "bootstrap/terraform.tfvars must set the immutable prefix with owner ID 193848033 and repository ID 1500449476."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role.ci_plan.assume_role_policy).Statement :
      toset(s.Condition.StringEquals["token.actions.githubusercontent.com:sub"]) == toset([
        "repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:pull_request",
        "repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:ref:refs/heads/main",
      ])
    ])
    error_message = "With the committed prefix, the trust policy must list exactly the pull_request subject and the main branch subject of this repository."
  }

  # No subject of a GitHub environment, a tag or another branch.
  assert {
    condition = alltrue(flatten([
      for s in jsondecode(aws_iam_role.ci_plan.assume_role_policy).Statement : [
        for v in s.Condition.StringEquals["token.actions.githubusercontent.com:sub"] :
        !strcontains(v, ":environment:") && !strcontains(v, ":ref:refs/tags/") && (endswith(v, ":pull_request") || endswith(v, ":ref:refs/heads/main"))
      ]
    ]))
    error_message = "The plan role must not trust an environment, a tag or any branch other than main."
  }
}

# The federated principal is the ARN of the provider resource, not a string
# written into main.tf: with another account in the ARN, the principal
# follows.
run "qa_trust_principal_follows_the_provider_arn" {
  command = apply

  # A state of its own: in the shared state the provider already exists from
  # the first run, and an override applies only when a resource is created.
  state_key = "qa_override_provider_arn"

  override_resource {
    target = aws_iam_openid_connect_provider.github
    values = {
      arn = "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com"
    }
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role.ci_plan.assume_role_policy).Statement :
      s.Principal == { Federated = "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com" }
    ])
    error_message = "The trust policy must name the ARN of aws_iam_openid_connect_provider.github as its only principal."
  }
}

# The trust statement has only the expected elements: no NotPrincipal,
# NotAction or a second condition operator that could widen it.
run "qa_trust_statement_has_no_extra_elements" {
  command = apply

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role.ci_plan.assume_role_policy).Statement :
      length(setsubtract(toset(keys(s)), toset(["Sid", "Effect", "Principal", "Action", "Condition"]))) == 0
    ])
    error_message = "The trust statement may hold only Sid, Effect, Principal, Action and Condition."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role.ci_plan.assume_role_policy).Statement :
      keys(s.Principal) == ["Federated"]
    ])
    error_message = "The trust statement must have a Federated principal only, never AWS or Service."
  }
}

# The lock objects in the role policy are the lock objects of the real
# backend keys of envs/dev and envs/prod, and both roots use the S3 lock
# file. If a backend key changes, the role must change with it, or CI plans
# fail to take the lock.
run "qa_lock_arns_match_the_backend_keys_of_the_roots" {
  command = apply

  # Terraform requires each condition to refer to the configuration, so the
  # file check is tied to the policy that depends on it.
  assert {
    condition = aws_iam_role_policy.ci_plan_state.role == "devop2-ci-plan" && alltrue([
      for root in ["dev", "prod"] :
      can(regex("use_lockfile\\s*=\\s*true", file(format("../envs/%s/terraform.tf", root))))
    ])
    error_message = "envs/dev and envs/prod must lock the state with use_lockfile = true, which the plan role allows."
  }

  # format() and \x22 (the double quote) keep nested quotes out of the
  # strings, which the HCL parser of Checkov cannot read.
  assert {
    condition = toset(flatten([
      for s in jsondecode(aws_iam_role_policy.ci_plan_state.policy).Statement :
      flatten([s.Resource]) if contains(flatten([s.Action]), "s3:DeleteObject")
      ])) == toset([
      for root in ["dev", "prod"] :
      format("arn:aws:s3:::%s/%s.tflock", output.state_bucket_name, regex("key\\s*=\\s*\\x22([^\\x22]+)\\x22", file(format("../envs/%s/terraform.tf", root)))[0])
    ])
    error_message = "The lock objects in the plan role policy must be <backend key>.tflock of envs/dev and envs/prod."
  }

  assert {
    condition = toset(flatten([
      for s in jsondecode(aws_iam_role_policy.ci_plan_state.policy).Statement :
      flatten([s.Resource]) if contains(flatten([s.Action]), "s3:GetObject") && !contains(flatten([s.Action]), "s3:PutObject")
      ])) == toset([
      for root in ["dev", "prod"] :
      format("arn:aws:s3:::%s/%s", output.state_bucket_name, regex("key\\s*=\\s*\\x22([^\\x22]+)\\x22", file(format("../envs/%s/terraform.tf", root)))[0])
    ])
    error_message = "The read-only state statement must name the backend keys of envs/dev and envs/prod."
  }
}

# The state policy grants no wildcard resource, no condition, no Deny and no
# Not* element, and never covers the bootstrap state.
run "qa_state_policy_is_exact" {
  command = apply

  assert {
    condition = alltrue(flatten([
      for s in jsondecode(aws_iam_role_policy.ci_plan_state.policy).Statement : [
        for r in flatten([s.Resource]) : !strcontains(r, "*") && !strcontains(r, "?")
      ]
    ]))
    error_message = "No resource of the state policy may contain a wildcard."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role_policy.ci_plan_state.policy).Statement :
      length(setsubtract(toset(keys(s)), toset(["Sid", "Effect", "Action", "Resource"]))) == 0 && s.Effect == "Allow"
    ])
    error_message = "Every statement of the state policy must be a plain Allow with Sid, Effect, Action and Resource only."
  }

  assert {
    condition = alltrue(flatten([
      for s in jsondecode(aws_iam_role_policy.ci_plan_state.policy).Statement : [
        for r in flatten([s.Resource]) : !strcontains(r, "/bootstrap/")
      ]
    ]))
    error_message = "The state policy must not name the bootstrap state."
  }
}

# Both ARN outputs hold the account ID and must stay sensitive.
run "qa_arn_outputs_are_sensitive" {
  command = apply

  assert {
    condition     = issensitive(output.ci_plan_role_arn) && issensitive(output.github_oidc_provider_arn)
    error_message = "ci_plan_role_arn and github_oidc_provider_arn must be sensitive outputs."
  }

  assert {
    condition     = !issensitive(output.state_bucket_name)
    error_message = "state_bucket_name holds no account ID and stays readable for the repository variable."
  }
}

# Validation edge cases that tests/ci_oidc.tftest.hcl does not cover.

# ? is the other wildcard of IAM string patterns.
run "qa_rejects_prefix_with_question_mark" {
  command = plan

  variables {
    github_oidc_subject_prefix = "repo:example-owner@1000/example-rep?@2000"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}

run "qa_rejects_prefix_with_wildcard_owner" {
  command = plan

  variables {
    github_oidc_subject_prefix = "repo:*@1000/example-repo@2000"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}

# RE2 $ matches only at the end of the text, so a trailing newline fails.
run "qa_rejects_prefix_with_trailing_newline" {
  command = plan

  variables {
    github_oidc_subject_prefix = "repo:example-owner@1000/example-repo@2000\n"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}

run "qa_rejects_prefix_with_leading_space" {
  command = plan

  variables {
    github_oidc_subject_prefix = " repo:example-owner@1000/example-repo@2000"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}

# IAM compares StringEquals values case-sensitively, and GitHub writes repo:
# in lower case.
run "qa_rejects_prefix_with_upper_case_scheme" {
  command = plan

  variables {
    github_oidc_subject_prefix = "REPO:example-owner@1000/example-repo@2000"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}

run "qa_rejects_prefix_with_trailing_colon" {
  command = plan

  variables {
    github_oidc_subject_prefix = "repo:example-owner@1000/example-repo@2000:"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}

run "qa_rejects_prefix_with_trailing_slash" {
  command = plan

  variables {
    github_oidc_subject_prefix = "repo:example-owner@1000/example-repo@2000/"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}

# The owner has an ID, the repository does not: half of the immutable format.
run "qa_rejects_prefix_without_repository_id" {
  command = plan

  variables {
    github_oidc_subject_prefix = "repo:example-owner@1000/example-repo"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}

run "qa_rejects_prefix_without_owner_id" {
  command = plan

  variables {
    github_oidc_subject_prefix = "repo:example-owner/example-repo@2000"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}

# GitHub user and organization names hold letters, digits and hyphens only.
run "qa_rejects_prefix_with_underscore_in_owner" {
  command = plan

  variables {
    github_oidc_subject_prefix = "repo:example_owner@1000/example-repo@2000"
  }

  expect_failures = [var.github_oidc_subject_prefix]
}
