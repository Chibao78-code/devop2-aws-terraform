# QA tests for the deployment roles of Task 14 (tester). They add checks that
# the tests of the dev do not make: the committed subject prefix gives the
# two environment subjects of this repository; no Allow statement of the
# deployment roles grants an action that creates users, groups, access keys
# or policies, and none uses a wildcard action; every CI role denies the
# bootstrap state, object versions included; the Deny on the other
# environment covers older versions too; no Deny has a condition; and no
# Deny blocks the reads that the roots make through data sources.
#
# The AWS provider is mocked. 123456789012 is the example account ID of the
# AWS documentation. github_oidc_subject_prefix is not set here, so every run
# uses the committed value of terraform.tfvars.
#
# Templates with quotes inside ${ } are written with format() instead, because
# the HCL parser of Checkov cannot read nested quotes.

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
  budget_email = "budget@example.com"
  alert_email  = "alerts@example.com"
}

# The tests of the dev set an example prefix, so a typo in the committed
# prefix would pass them. Owner ID 193848033 and repository ID 1500449476
# come from the public GitHub API (docs/qa/review-task-13.md, 2.2).
run "qa_committed_prefix_gives_the_environment_subjects_of_this_repository" {
  command = apply

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role.ci_apply[env].assume_role_policy).Statement :
        tolist(flatten([s.Condition.StringEquals["token.actions.githubusercontent.com:sub"]])) == tolist([
          format("repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:environment:%s", env),
        ])
      ]
    ]))
    error_message = "With the committed prefix, each deployment role must trust exactly repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:environment:<env>."
  }

  # The plan role keeps its two subjects; neither deployment subject reaches it.
  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role.ci_plan.assume_role_policy).Statement :
      length([
        for v in flatten([s.Condition.StringEquals["token.actions.githubusercontent.com:sub"]]) : v
        if strcontains(v, ":environment:")
      ]) == 0
    ])
    error_message = "The plan role must not trust an environment subject."
  }
}

# PowerUserAccess leaves out iam:*, so only the inline policies can give IAM
# actions. None of their Allow statements may create a user, a group, an
# access key, a login profile or a policy, attach a policy to a user or a
# group, or change the OIDC provider. Every action is written out in full: a
# wildcard such as iam:Put* would match actions that nobody reviewed.
run "qa_allow_statements_grant_no_identity_or_policy_creation" {
  command = apply

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in flatten([
          jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement,
          jsondecode(aws_iam_role_policy.ci_apply_state[env].policy).Statement,
          ]) : [
          for a in flatten([s.Action]) : !strcontains(a, "*") && !strcontains(a, "?")
        ]
        if s.Effect == "Allow"
      ]
    ]))
    error_message = "Every Allow action of the deployment roles must be written out in full, without * or ?."
  }

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in flatten([
          jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement,
          jsondecode(aws_iam_role_policy.ci_apply_state[env].policy).Statement,
        ]) :
        length(setsubtract(toset(keys(s)), toset(["Sid", "Effect", "Action", "Resource", "Condition"]))) == 0
      ]
    ]))
    error_message = "No statement of the deployment roles may use NotAction, NotResource or Principal."
  }

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in flatten([
          jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement,
          jsondecode(aws_iam_role_policy.ci_apply_state[env].policy).Statement,
        ]) :
        length(setintersection(toset(flatten([s.Action])), toset([
          "iam:CreateUser",
          "iam:CreateAccessKey",
          "iam:CreateLoginProfile",
          "iam:UpdateLoginProfile",
          "iam:CreateGroup",
          "iam:AddUserToGroup",
          "iam:AttachUserPolicy",
          "iam:PutUserPolicy",
          "iam:AttachGroupPolicy",
          "iam:PutGroupPolicy",
          "iam:CreatePolicy",
          "iam:CreatePolicyVersion",
          "iam:SetDefaultPolicyVersion",
          "iam:DeleteRolePermissionsBoundary",
          "iam:CreateOpenIDConnectProvider",
          "iam:UpdateOpenIDConnectProvider",
          "iam:CreateSAMLProvider",
          "iam:CreateServiceSpecificCredential",
          "iam:UploadSSHPublicKey",
        ]))) == 0
        if s.Effect == "Allow"
      ]
    ]))
    error_message = "No Allow statement of the deployment roles may create or change users, groups, access keys, login profiles, policies or identity providers."
  }

  # iam:PassRole appears in exactly one Allow statement, the one limited to
  # EC2, so no other statement can pass a role to another service.
  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in flatten([
          jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement,
          jsondecode(aws_iam_role_policy.ci_apply_state[env].policy).Statement,
        ]) : s
        if s.Effect == "Allow" && contains(flatten([s.Action]), "iam:PassRole") && try(s.Condition.StringEquals["iam:PassedToService"], "") != "ec2.amazonaws.com"
      ]) == 0
    ])
    error_message = "Every Allow of iam:PassRole must be limited to ec2.amazonaws.com."
  }
}

# The bootstrap state holds the alert and budget email addresses in plain
# text. All three CI roles deny every read and write of it, older versions
# included, without a condition that could let a request through.
run "qa_every_ci_role_denies_the_bootstrap_state" {
  command = apply

  assert {
    condition = alltrue([
      for policy in [
        aws_iam_role_policy.ci_plan_deny_bootstrap_state.policy,
        aws_iam_role_policy.ci_apply_state["dev"].policy,
        aws_iam_role_policy.ci_apply_state["prod"].policy,
      ] :
      length([
        for s in jsondecode(policy).Statement : s
        if s.Effect == "Deny" &&
        toset(flatten([s.Resource])) == toset(["arn:aws:s3:::${output.state_bucket_name}/bootstrap/*"]) &&
        toset(flatten([s.Action])) == toset([
          "s3:GetObject",
          "s3:GetObjectVersion",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:DeleteObjectVersion",
        ]) &&
        toset(keys(s)) == toset(["Sid", "Effect", "Action", "Resource"])
      ]) == 1
    ])
    error_message = "The plan role and both deployment roles must deny s3:GetObject, s3:GetObjectVersion, s3:PutObject, s3:DeleteObject and s3:DeleteObjectVersion on <state bucket>/bootstrap/*, without a condition."
  }

  # The Allow statements never name the bootstrap state.
  assert {
    condition = alltrue(flatten([
      for policy in [
        aws_iam_role_policy.ci_plan_state.policy,
        aws_iam_role_policy.ci_apply_state["dev"].policy,
        aws_iam_role_policy.ci_apply_state["prod"].policy,
        ] : [
        for s in jsondecode(policy).Statement : [
          for r in flatten([s.Resource]) : !strcontains(r, "/bootstrap/")
        ]
        if s.Effect == "Allow"
      ]
    ]))
    error_message = "No Allow statement of a CI role may name the bootstrap state."
  }
}

# The Deny on the other environment also covers older versions of the state
# and the releases, because versioning keeps them (modules/secure-bucket).
run "qa_other_environment_deny_covers_object_versions" {
  command = apply

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_state[env].policy).Statement : s
        if s.Effect == "Deny" &&
        toset(flatten([s.Resource])) == toset([
          format("arn:aws:s3:::%s/%s/*", output.state_bucket_name, { dev = "prod", prod = "dev" }[env]),
          format("arn:aws:s3:::%s/app/%s/*", output.artifacts_bucket_name, { dev = "prod", prod = "dev" }[env]),
        ]) &&
        toset(flatten([s.Action])) == toset([
          "s3:GetObject",
          "s3:GetObjectVersion",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:DeleteObjectVersion",
        ]) &&
        toset(keys(s)) == toset(["Sid", "Effect", "Action", "Resource"])
      ]) == 1
    ])
    error_message = "Each deployment role must deny reads and writes of the other environment's state and releases, older versions included, without a condition."
  }
}

# A Deny with a condition, NotAction or NotResource could let a request
# through or turn the Deny around. This holds for every Deny of the three
# CI roles, not only for protect-bootstrap.
run "qa_no_deny_statement_has_a_condition" {
  command = apply

  assert {
    condition = alltrue(flatten([
      for policy in [
        aws_iam_role_policy.ci_plan_deny_bootstrap_state.policy,
        aws_iam_role_policy.ci_apply_iam["dev"].policy,
        aws_iam_role_policy.ci_apply_iam["prod"].policy,
        aws_iam_role_policy.ci_apply_state["dev"].policy,
        aws_iam_role_policy.ci_apply_state["prod"].policy,
        aws_iam_role_policy.ci_apply_protect_bootstrap["dev"].policy,
        aws_iam_role_policy.ci_apply_protect_bootstrap["prod"].policy,
        ] : [
        for s in jsondecode(policy).Statement :
        toset(keys(s)) == toset(["Sid", "Effect", "Action", "Resource"])
        if s.Effect == "Deny"
      ]
    ]))
    error_message = "Every Deny statement of the CI roles must have only Sid, Effect, Action and Resource."
  }
}

# The roots read the artifacts parameter, the alert topic and the boundary
# through data sources, and Terraform lists the state bucket. No Deny of a
# CI role may match one of these read actions, or every plan and deployment
# would fail. IAM matches * in an action against any characters.
run "qa_no_deny_blocks_the_reads_of_the_roots" {
  command = apply

  # Positive control of the matcher: with the same expression, a Deny of
  # protect-bootstrap does match a bucket-level write, so a wildcard Deny on
  # a read action would be caught too.
  assert {
    condition = anytrue(flatten([
      for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap["dev"].policy).Statement : [
        for a in flatten([s.Action]) : can(regex(format("^%s$", replace(a, "*", ".*")), "s3:PutBucketPolicy"))
      ]
      if s.Effect == "Deny"
    ]))
    error_message = "The wildcard matcher of this run must find the Deny of s3:PutBucketPolicy."
  }

  assert {
    condition = alltrue(flatten([
      for policy in [
        aws_iam_role_policy.ci_plan_deny_bootstrap_state.policy,
        aws_iam_role_policy.ci_apply_iam["dev"].policy,
        aws_iam_role_policy.ci_apply_state["dev"].policy,
        aws_iam_role_policy.ci_apply_protect_bootstrap["dev"].policy,
        ] : [
        for s in jsondecode(policy).Statement : [
          for a in flatten([s.Action]) : [
            for read in [
              "ssm:GetParameter",
              "ssm:GetParameters",
              "ssm:DescribeParameters",
              "ssm:ListTagsForResource",
              "sns:GetTopicAttributes",
              "sns:ListTopics",
              "sns:ListTagsForResource",
              "iam:GetPolicy",
              "iam:GetPolicyVersion",
              "iam:ListPolicies",
              "iam:ListPolicyTags",
              "s3:ListBucket",
              "kms:DescribeKey",
            ] :
            !can(regex(format("^%s$", replace(a, "*", ".*")), read))
          ]
        ]
        if s.Effect == "Deny"
      ]
    ]))
    error_message = "No Deny of a CI role may match a read action that the roots need: ssm:GetParameter, sns:GetTopicAttributes, iam:GetPolicy, iam:ListPolicies, s3:ListBucket and the like."
  }
}
