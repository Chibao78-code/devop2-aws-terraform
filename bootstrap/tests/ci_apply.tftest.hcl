# The permissions boundary for workload roles and the two deployment roles of
# CI, devop2-ci-apply-dev and devop2-ci-apply-prod (Task 14), with their
# inline policies, including protect-bootstrap, which keeps them away from
# the bootstrap resources. The AWS provider is mocked, so no credentials are
# needed. The random provider runs for real.
#
# 123456789012 is the example account ID of the AWS documentation, not a real
# account. The subject prefix is an example in the immutable format
# repo:<owner>@<owner id>/<repo>@<repo id>
# (https://docs.github.com/en/actions/reference/security/oidc).
#
# The actions of AmazonSSMManagedInstanceCore below come from the AWS managed
# policy reference, policy version v2
# (https://docs.aws.amazon.com/aws-managed-policy/latest/reference/AmazonSSMManagedInstanceCore.html,
# read 2026-12-22).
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
  owner                      = "test-owner"
  repository_url             = "https://github.com/example/devop2-aws-terraform"
  budget_email               = "budget@example.com"
  alert_email                = "alerts@example.com"
  github_oidc_subject_prefix = "repo:example-owner@1000/example-repo@2000"
}

# --- Permissions boundary -----------------------------------------------------

run "workload_boundary_allows_only_the_app_role_permissions" {
  command = apply

  assert {
    condition     = aws_iam_policy.workload_boundary.name == "devop2-workload-boundary"
    error_message = "The boundary policy must be named devop2-workload-boundary."
  }

  # No Deny, NotAction or NotResource: a boundary only sets the upper limit,
  # and NotAction would allow everything that is not listed. Only the KMS
  # statement has a Condition, which narrows it.
  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_policy.workload_boundary.policy).Statement :
      s.Effect == "Allow" && length(setsubtract(toset(keys(s)), toset(["Sid", "Effect", "Action", "Resource", "Condition"]))) == 0 &&
      (!can(s.Condition) || tolist(flatten([s.Action])) == tolist(["kms:Decrypt"]))
    ])
    error_message = "Every statement of the boundary must be a plain Allow with Sid, Effect, Action and Resource; only the kms:Decrypt statement may add a Condition."
  }

  assert {
    condition = toset(flatten([
      for s in jsondecode(aws_iam_policy.workload_boundary.policy).Statement : flatten([s.Action])
      ])) == toset([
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
      "ssmmessages:CreateControlChannel",
      "ssmmessages:CreateDataChannel",
      "ssmmessages:OpenControlChannel",
      "ssmmessages:OpenDataChannel",
      "ec2messages:AcknowledgeMessage",
      "ec2messages:DeleteMessage",
      "ec2messages:FailMessage",
      "ec2messages:GetEndpoint",
      "ec2messages:GetMessages",
      "ec2messages:SendReply",
      "s3:GetObject",
      "kms:Decrypt",
    ])
    error_message = "The boundary must allow exactly the actions of AmazonSSMManagedInstanceCore, s3:GetObject and kms:Decrypt."
  }

  # The release zips are encrypted with the AWS managed key aws/s3, whose
  # key policy lets principals of the account decrypt through S3. A boundary
  # without kms:Decrypt would cap that grant for the app role. The statement
  # names keys of this account and Region only, and only for requests that
  # S3 makes on behalf of a caller of this account.
  assert {
    condition = length([
      for s in jsondecode(aws_iam_policy.workload_boundary.policy).Statement : s
      if contains(flatten([s.Action]), "kms:Decrypt") &&
      tolist(flatten([s.Action])) == tolist(["kms:Decrypt"]) &&
      tolist(flatten([s.Resource])) == tolist(["arn:aws:kms:ap-southeast-1:123456789012:key/*"]) &&
      try(s.Condition, null) == {
        StringEquals = {
          "kms:ViaService"    = "s3.ap-southeast-1.amazonaws.com"
          "kms:CallerAccount" = "123456789012"
        }
      }
    ]) == 1
    error_message = "The boundary must allow kms:Decrypt alone, on arn:<partition>:kms:<region>:<account>:key/*, only with kms:ViaService = s3.<region>.amazonaws.com and kms:CallerAccount = <account>."
  }

  # A role under the boundary can never get an IAM permission, whatever
  # policy is attached to it, so it cannot create or change another role.
  assert {
    condition = alltrue([
      for a in flatten([for s in jsondecode(aws_iam_policy.workload_boundary.policy).Statement : flatten([s.Action])]) :
      !startswith(lower(a), "iam:") && !strcontains(a, "*") && !strcontains(a, "?")
    ])
    error_message = "The boundary must not allow any IAM action, and no action may contain a wildcard."
  }

  assert {
    condition = toset(flatten([
      for s in jsondecode(aws_iam_policy.workload_boundary.policy).Statement :
      flatten([s.Resource]) if contains(flatten([s.Action]), "s3:GetObject")
    ])) == toset(["arn:aws:s3:::${output.artifacts_bucket_name}/app/*"])
    error_message = "The boundary must allow s3:GetObject only on <artifacts bucket>/app/*."
  }

  # The S3 statement holds s3:GetObject alone, so no other S3 action reaches
  # the artifacts bucket through the boundary.
  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_policy.workload_boundary.policy).Statement :
      tolist(flatten([s.Action])) == tolist(["s3:GetObject"])
      if anytrue([for a in flatten([s.Action]) : startswith(a, "s3:")])
    ])
    error_message = "The S3 statement of the boundary must allow s3:GetObject and nothing else."
  }

  assert {
    condition     = output.workload_boundary_policy_name == "devop2-workload-boundary" && output.workload_boundary_policy_arn == aws_iam_policy.workload_boundary.arn
    error_message = "The outputs must give the name and the ARN of the boundary policy."
  }
}

# --- Trust policies -----------------------------------------------------------

run "apply_roles_trust_only_their_own_environment" {
  command = apply

  assert {
    condition     = toset(keys(aws_iam_role.ci_apply)) == toset(["dev", "prod"])
    error_message = "There must be one apply role for dev and one for prod."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      aws_iam_role.ci_apply[env].name == "devop2-ci-apply-${env}" && aws_iam_role.ci_apply[env].max_session_duration == 3600
    ])
    error_message = "The apply roles must be named devop2-ci-apply-<env> and limit a session to 3600 seconds."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length(jsondecode(aws_iam_role.ci_apply[env].assume_role_policy).Statement) == 1
    ])
    error_message = "Each trust policy must have exactly one statement."
  }

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role.ci_apply[env].assume_role_policy).Statement :
        s.Effect == "Allow" &&
        s.Action == "sts:AssumeRoleWithWebIdentity" &&
        s.Principal == { Federated = aws_iam_openid_connect_provider.github.arn } &&
        length(setsubtract(toset(keys(s)), toset(["Sid", "Effect", "Principal", "Action", "Condition"]))) == 0
      ]
    ]))
    error_message = "Each trust statement must allow sts:AssumeRoleWithWebIdentity to the GitHub OIDC provider only, without NotPrincipal or NotAction."
  }

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role.ci_apply[env].assume_role_policy).Statement :
        keys(s.Condition) == ["StringEquals"] &&
        toset(keys(s.Condition.StringEquals)) == toset([
          "token.actions.githubusercontent.com:aud",
          "token.actions.githubusercontent.com:sub",
        ]) &&
        s.Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
      ]
    ]))
    error_message = "Each trust policy must use StringEquals only, on aud = sts.amazonaws.com and sub."
  }

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role.ci_apply[env].assume_role_policy).Statement :
        tolist(flatten([s.Condition.StringEquals["token.actions.githubusercontent.com:sub"]])) == tolist([
          "repo:example-owner@1000/example-repo@2000:environment:${env}",
        ])
      ]
    ]))
    error_message = "Each apply role must trust exactly one subject, <prefix>:environment:<env> of its own environment."
  }

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role.ci_apply[env].assume_role_policy).Statement : [
          for v in flatten([s.Condition.StringEquals["token.actions.githubusercontent.com:sub"]]) :
          !strcontains(v, "*") && !strcontains(v, "?")
        ]
      ]
    ]))
    error_message = "No subject of an apply role may contain a wildcard."
  }
}

# A job in the GitHub environment dev gets <prefix>:environment:dev. The prod
# role must refuse it, and neither apply role may accept the subjects of the
# plan role (pull requests and jobs on main without an environment).
run "prod_role_refuses_the_dev_subject" {
  command = apply

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role.ci_apply["prod"].assume_role_policy).Statement :
      !contains(flatten([s.Condition.StringEquals["token.actions.githubusercontent.com:sub"]]), "repo:example-owner@1000/example-repo@2000:environment:dev")
    ])
    error_message = "The prod apply role must not trust the subject of the dev environment."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role.ci_apply["dev"].assume_role_policy).Statement :
      !contains(flatten([s.Condition.StringEquals["token.actions.githubusercontent.com:sub"]]), "repo:example-owner@1000/example-repo@2000:environment:prod")
    ])
    error_message = "The dev apply role must not trust the subject of the prod environment."
  }

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role.ci_apply[env].assume_role_policy).Statement : [
          for v in flatten([s.Condition.StringEquals["token.actions.githubusercontent.com:sub"]]) :
          !endswith(v, ":pull_request") && !strcontains(v, ":ref:")
        ]
      ]
    ]))
    error_message = "An apply role must not trust a pull request or a job without a GitHub environment."
  }
}

# --- Managed and inline policies ----------------------------------------------

run "apply_roles_have_power_user_access_and_exact_policy_lists" {
  command = apply

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      aws_iam_role_policy_attachment.ci_apply_power_user[env].role == "devop2-ci-apply-${env}" &&
      aws_iam_role_policy_attachment.ci_apply_power_user[env].policy_arn == "arn:aws:iam::aws:policy/PowerUserAccess"
    ])
    error_message = "Each apply role must have the AWS managed policy PowerUserAccess."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      aws_iam_role_policy_attachments_exclusive.ci_apply[env].role_name == "devop2-ci-apply-${env}" &&
      toset(aws_iam_role_policy_attachments_exclusive.ci_apply[env].policy_arns) == toset(["arn:aws:iam::aws:policy/PowerUserAccess"])
    ])
    error_message = "PowerUserAccess must be the only managed policy of each apply role."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      aws_iam_role_policies_exclusive.ci_apply[env].role_name == "devop2-ci-apply-${env}" &&
      toset(aws_iam_role_policies_exclusive.ci_apply[env].policy_names) == toset([
        aws_iam_role_policy.ci_apply_iam[env].name,
        aws_iam_role_policy.ci_apply_state[env].name,
        aws_iam_role_policy.ci_apply_protect_bootstrap[env].name,
      ])
    ])
    error_message = "The IAM policy, the state policy and protect-bootstrap must be the only inline policies of each apply role."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      aws_iam_role_policy.ci_apply_iam[env].role == "devop2-ci-apply-${env}" &&
      aws_iam_role_policy.ci_apply_state[env].role == "devop2-ci-apply-${env}" &&
      aws_iam_role_policy.ci_apply_protect_bootstrap[env].role == "devop2-ci-apply-${env}"
    ])
    error_message = "Each inline policy must belong to the apply role of its environment."
  }
}

run "create_role_and_permission_changes_require_the_boundary" {
  command = apply

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement : s
        if s.Effect == "Allow" && contains(flatten([s.Action]), "iam:CreateRole")
      ]) == 1
    ])
    error_message = "Each IAM policy must allow iam:CreateRole in exactly one statement."
  }

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement :
        tolist(flatten([s.Resource])) == tolist(["arn:aws:iam::123456789012:role/devop2-${env}-*"]) &&
        keys(s.Condition) == ["StringEquals"] &&
        s.Condition.StringEquals == { "iam:PermissionsBoundary" = aws_iam_policy.workload_boundary.arn }
        if contains(flatten([s.Action]), "iam:CreateRole")
      ]
    ]))
    error_message = "iam:CreateRole must be allowed only on role/devop2-<env>-* and only with iam:PermissionsBoundary equal to the boundary ARN."
  }

  # Every action that can give a role permissions or change who may assume
  # it is allowed only on a role that has the boundary (for CreateRole and
  # PutRolePermissionsBoundary: only with the boundary in the request).
  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement :
        try(s.Condition.StringEquals["iam:PermissionsBoundary"], "") == aws_iam_policy.workload_boundary.arn
        if s.Effect == "Allow" && length(setintersection(toset(flatten([s.Action])), toset([
          "iam:CreateRole",
          "iam:PutRolePermissionsBoundary",
          "iam:PutRolePolicy",
          "iam:DeleteRolePolicy",
          "iam:AttachRolePolicy",
          "iam:DetachRolePolicy",
          "iam:UpdateAssumeRolePolicy",
        ]))) > 0
      ]
    ]))
    error_message = "Every statement that changes the permissions or the trust of a role must require the boundary."
  }

  # The same seven actions are all allowed somewhere; the module app-iam
  # needs each of them to create, update and remove its role.
  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length(setsubtract(toset([
        "iam:CreateRole",
        "iam:PutRolePermissionsBoundary",
        "iam:PutRolePolicy",
        "iam:DeleteRolePolicy",
        "iam:AttachRolePolicy",
        "iam:DetachRolePolicy",
        "iam:UpdateAssumeRolePolicy",
        ]), toset(flatten([
          for s in jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement : flatten([s.Action]) if s.Effect == "Allow"
      ])))) == 0
    ])
    error_message = "Each IAM policy must allow the seven role permission actions, each under the boundary condition."
  }

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement :
        tolist(flatten([s.Action])) == tolist(["iam:AttachRolePolicy"]) &&
        s.Condition.StringEquals["iam:PolicyARN"] == "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
        if s.Effect == "Allow" && contains(flatten([s.Action]), "iam:AttachRolePolicy")
      ]
    ]))
    error_message = "iam:AttachRolePolicy must be alone in its statement and limited to AmazonSSMManagedInstanceCore with iam:PolicyARN."
  }
}

run "boundary_cannot_be_removed_or_changed" {
  command = apply

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement : s
        if s.Effect == "Deny" && contains(flatten([s.Action]), "iam:DeleteRolePermissionsBoundary") && tolist(flatten([s.Resource])) == tolist(["*"]) && !can(s.Condition)
      ]) == 1
    ])
    error_message = "Each IAM policy must deny iam:DeleteRolePermissionsBoundary on every role, without a condition."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement : s
        if s.Effect == "Deny" &&
        length(setsubtract(toset(["iam:CreatePolicyVersion", "iam:DeletePolicy", "iam:DeletePolicyVersion", "iam:SetDefaultPolicyVersion"]), toset(flatten([s.Action])))) == 0 &&
        contains(flatten([s.Resource]), aws_iam_policy.workload_boundary.arn) &&
        !can(s.Condition)
      ]) == 1
    ])
    error_message = "Each IAM policy must deny iam:CreatePolicyVersion, iam:DeletePolicy, iam:DeletePolicyVersion and iam:SetDefaultPolicyVersion on the boundary policy."
  }

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement :
        length(setintersection(toset(flatten([s.Action])), toset([
          "iam:DeleteRolePermissionsBoundary",
          "iam:CreatePolicyVersion",
          "iam:DeletePolicy",
          "iam:DeletePolicyVersion",
          "iam:SetDefaultPolicyVersion",
        ]))) == 0
        if s.Effect == "Allow"
      ]
    ]))
    error_message = "No Allow statement may contain an action that removes or changes the boundary."
  }
}

run "pass_role_only_to_ec2" {
  command = apply

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement : s
        if s.Effect == "Allow" && contains(flatten([s.Action]), "iam:PassRole")
      ]) == 1
    ])
    error_message = "Each IAM policy must allow iam:PassRole in exactly one statement."
  }

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement :
        tolist(flatten([s.Action])) == tolist(["iam:PassRole"]) &&
        tolist(flatten([s.Resource])) == tolist(["arn:aws:iam::123456789012:role/devop2-${env}-*"]) &&
        s.Condition == { StringEquals = { "iam:PassedToService" = "ec2.amazonaws.com" } }
        if s.Effect == "Allow" && contains(flatten([s.Action]), "iam:PassRole")
      ]
    ]))
    error_message = "iam:PassRole must be alone in its statement, on role/devop2-<env>-* only, and only with iam:PassedToService = ec2.amazonaws.com."
  }
}

# IAM matches * in a resource against any characters. The patterns below
# turn each allowed resource into a regular expression and try it on the
# names that an apply role must never reach.
run "iam_resources_stay_within_the_environment_prefix" {
  command = apply

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement : [
          for r in flatten([s.Resource]) :
          contains([
            "arn:aws:iam::123456789012:role/devop2-${env}-*",
            "arn:aws:iam::123456789012:instance-profile/devop2-${env}-*",
            aws_iam_policy.workload_boundary.arn,
            "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore",
          ], r) || (r == "*" && tolist(flatten([s.Action])) == tolist(["iam:ListPolicies"]))
        ]
        if s.Effect == "Allow"
      ]
    ]))
    error_message = "Allow statements may name only role/devop2-<env>-*, instance-profile/devop2-<env>-*, the boundary, AmazonSSMManagedInstanceCore, and * for iam:ListPolicies, which has no resource type."
  }

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement : [
          for r in flatten([s.Resource]) : [
            for target in [
              "arn:aws:iam::123456789012:role/devop2-ci-plan",
              "arn:aws:iam::123456789012:role/devop2-ci-apply-dev",
              "arn:aws:iam::123456789012:role/devop2-ci-apply-prod",
              format("arn:aws:iam::123456789012:role/devop2-%s-app", { dev = "prod", prod = "dev" }[env]),
              format("arn:aws:iam::123456789012:instance-profile/devop2-%s-app", { dev = "prod", prod = "dev" }[env]),
            ] :
            !can(regex(format("^%s$", replace(r, "*", ".*")), target))
          ]
          if r != "*"
        ]
        if s.Effect == "Allow"
      ]
    ]))
    error_message = "No Allow resource of an apply role may match a CI role or a role or instance profile of the other environment."
  }

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement : [
          for r in flatten([s.Resource]) : !strcontains(r, "devop2-ci-") && !strcontains(r, format("devop2-%s-", { dev = "prod", prod = "dev" }[env]))
        ]
      ]
    ]))
    error_message = "No resource of the IAM policy may name devop2-ci-* or the other environment."
  }

  # The role of the module app-iam, devop2-<env>-app, does match the resource
  # of the CreateRole statement.
  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement :
        can(regex(format("^%s$", replace(one(flatten([s.Resource])), "*", ".*")), format("arn:aws:iam::123456789012:role/devop2-%s-app", env)))
        if s.Effect == "Allow" && contains(flatten([s.Action]), "iam:CreateRole")
      ]
    ]))
    error_message = "The role prefix must match devop2-<env>-app, the role of the module app-iam."
  }
}

# --- State --------------------------------------------------------------------

run "state_access_only_for_the_own_environment" {
  command = apply

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      toset(flatten([
        for s in jsondecode(aws_iam_role_policy.ci_apply_state[env].policy).Statement : flatten([s.Resource]) if s.Effect == "Allow"
        ])) == toset([
        "arn:aws:s3:::${output.state_bucket_name}",
        "arn:aws:s3:::${output.state_bucket_name}/${env}/terraform.tfstate",
        "arn:aws:s3:::${output.state_bucket_name}/${env}/terraform.tfstate.tflock",
      ])
    ])
    error_message = "The state policy may allow only the state bucket and the state and lock objects of its own environment."
  }

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role_policy.ci_apply_state[env].policy).Statement : [
          for a in flatten([s.Action]) : contains(["s3:ListBucket", "s3:GetObject", "s3:PutObject", "s3:DeleteObject"], a)
        ]
        if s.Effect == "Allow"
      ]
    ]))
    error_message = "The state policy may allow only s3:ListBucket, s3:GetObject, s3:PutObject and s3:DeleteObject."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      toset(flatten([
        for s in jsondecode(aws_iam_role_policy.ci_apply_state[env].policy).Statement :
        flatten([s.Resource]) if s.Effect == "Allow" && contains(flatten([s.Action]), "s3:PutObject")
        ])) == toset([
        "arn:aws:s3:::${output.state_bucket_name}/${env}/terraform.tfstate",
        "arn:aws:s3:::${output.state_bucket_name}/${env}/terraform.tfstate.tflock",
      ])
    ])
    error_message = "s3:PutObject must cover exactly the state and the lock object of the own environment."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      toset(flatten([
        for s in jsondecode(aws_iam_role_policy.ci_apply_state[env].policy).Statement :
        flatten([s.Resource]) if s.Effect == "Allow" && contains(flatten([s.Action]), "s3:DeleteObject")
      ])) == toset(["arn:aws:s3:::${output.state_bucket_name}/${env}/terraform.tfstate.tflock"])
    ])
    error_message = "s3:DeleteObject must cover only the lock object of the own environment, never the state."
  }

  # PowerUserAccess allows s3:* on every bucket, so the Allow statements alone
  # do not keep a role away from the other environment. Explicit Deny
  # statements do.
  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_state[env].policy).Statement : s
        if s.Effect == "Deny" &&
        contains(flatten([s.Resource]), "arn:aws:s3:::${output.state_bucket_name}/bootstrap/*") &&
        length(setsubtract(toset(["s3:GetObject", "s3:GetObjectVersion"]), toset(flatten([s.Action])))) == 0
      ]) == 1
    ])
    error_message = "Each state policy must deny s3:GetObject and s3:GetObjectVersion on <state bucket>/bootstrap/*."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_state[env].policy).Statement : s
        if s.Effect == "Deny" &&
        length(setsubtract(toset([
          format("arn:aws:s3:::%s/%s/*", output.state_bucket_name, { dev = "prod", prod = "dev" }[env]),
          format("arn:aws:s3:::%s/app/%s/*", output.artifacts_bucket_name, { dev = "prod", prod = "dev" }[env]),
        ]), toset(flatten([s.Resource])))) == 0 &&
        length(setsubtract(toset(["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:DeleteObjectVersion"]), toset(flatten([s.Action])))) == 0
      ]) == 1
    ])
    error_message = "Each state policy must deny reads, writes and deletes on the state and the releases of the other environment."
  }

  # The Deny statements never cover the own environment.
  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role_policy.ci_apply_state[env].policy).Statement : [
          for r in flatten([s.Resource]) : !strcontains(r, "/${env}/")
        ]
        if s.Effect == "Deny"
      ]
    ]))
    error_message = "No Deny statement of a state policy may cover the own environment."
  }
}

# --- Bootstrap protection -----------------------------------------------------
# PowerUserAccess reaches the settings of every bootstrap resource outside
# IAM. The inline policy protect-bootstrap denies the writes that could
# remove a control: bucket settings, the alert key and topic, the artifacts
# parameter, the budget, the CI roles and the OIDC provider.
#
# IAM matches * in an action or a resource against any characters. The
# expressions below turn a pattern into a regular expression (dots escaped,
# * as .*) and try it on the requests that a deployment makes or must never
# make.

run "protect_bootstrap_holds_only_plain_deny_statements" {
  command = apply

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      aws_iam_role_policy.ci_apply_protect_bootstrap[env].name == "protect-bootstrap"
    ])
    error_message = "Each apply role must have the inline policy protect-bootstrap."
  }

  # No Condition, NotAction or NotResource: a condition could let a request
  # through, and NotAction or NotResource would turn the Deny around.
  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap[env].policy).Statement :
        s.Effect == "Deny" && toset(keys(s)) == toset(["Sid", "Effect", "Action", "Resource"])
      ]
    ]))
    error_message = "Every statement of protect-bootstrap must be a plain Deny with Sid, Effect, Action and Resource only."
  }

  assert {
    condition     = aws_iam_role_policy.ci_apply_protect_bootstrap["dev"].policy == aws_iam_role_policy.ci_apply_protect_bootstrap["prod"].policy
    error_message = "Both apply roles must protect the same bootstrap resources."
  }

  # One statement per group: the buckets, the alert key, the alert topic, the
  # parameter, the budget, the CI roles, the OIDC provider, the account-level
  # S3 Block Public Access and the cost allocation tags. Each one names the
  # actions of one service, except the cost allocation tags: the one API
  # operation UpdateCostAllocationTagsStatus is authorized by two IAM actions,
  # ce:UpdateCostAllocationTagsStatus and the older billing action
  # aws-portal:ModifyBilling, so both stay in one statement.
  assert {
    condition     = length(jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap["dev"].policy).Statement) == 9
    error_message = "protect-bootstrap must have one statement for each of the nine groups of bootstrap resources and account settings."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap["dev"].policy).Statement :
      length(distinct([for a in flatten([s.Action]) : split(":", a)[0]])) == 1 ||
      toset(flatten([s.Action])) == toset(["ce:UpdateCostAllocationTagsStatus", "aws-portal:ModifyBilling"])
    ])
    error_message = "Each statement of protect-bootstrap must name the actions of one service; only the cost allocation tag statement names ce:UpdateCostAllocationTagsStatus together with aws-portal:ModifyBilling."
  }

  # "*" only where the Service Authorization Reference lists no resource
  # type for the action: then "*" is the only resource that matches it. Every
  # other statement names resources of this root.
  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap["dev"].policy).Statement :
      !contains(flatten([s.Resource]), "*") || (
        tolist(flatten([s.Resource])) == tolist(["*"]) &&
        length(setsubtract(toset(flatten([s.Action])), toset([
          "s3:PutAccountPublicAccessBlock",
          "ce:UpdateCostAllocationTagsStatus",
          "aws-portal:ModifyBilling",
        ]))) == 0
      )
    ])
    error_message = "Only the account-level actions s3:PutAccountPublicAccessBlock, ce:UpdateCostAllocationTagsStatus and aws-portal:ModifyBilling may be denied on \"*\", in statements of their own; every other statement names bootstrap resources."
  }
}

run "protect_bootstrap_denies_the_settings_of_both_buckets" {
  command = apply

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap[env].policy).Statement : s
        if toset(flatten([s.Resource])) == toset([
          "arn:aws:s3:::${output.state_bucket_name}",
          "arn:aws:s3:::${output.artifacts_bucket_name}",
        ]) && alltrue([for a in flatten([s.Action]) : startswith(a, "s3:")])
      ]) == 1
    ])
    error_message = "protect-bootstrap must have one S3 statement on exactly the state bucket and the artifacts bucket."
  }

  # A bucket ARN has no slash. Without /* the Deny covers the bucket and its
  # settings, never an object in it.
  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap[env].policy).Statement : [
          for r in flatten([s.Resource]) : !strcontains(r, "/")
        ]
        if anytrue([for a in flatten([s.Action]) : startswith(a, "s3:")])
      ]
    ]))
    error_message = "No S3 resource of protect-bootstrap may contain a slash: the Deny covers buckets, not objects."
  }

  # Every bucket-level write is matched by an action of the S3 statement.
  # Several APIs share one action (Service Authorization Reference for Amazon
  # S3): DeleteBucketLifecycle needs s3:PutLifecycleConfiguration,
  # DeleteBucketEncryption s3:PutEncryptionConfiguration and
  # DeletePublicAccessBlock s3:PutBucketPublicAccessBlock.
  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap[env].policy).Statement : [
          for wanted in [
            "s3:DeleteBucket",
            "s3:DeleteBucketPolicy",
            "s3:PutBucketPolicy",
            "s3:PutBucketVersioning",
            "s3:PutBucketPublicAccessBlock",
            "s3:PutBucketOwnershipControls",
            "s3:PutBucketAcl",
            "s3:PutBucketObjectLockConfiguration",
            "s3:PutBucketTagging",
            "s3:PutBucketLogging",
            "s3:PutBucketNotification",
            "s3:PutLifecycleConfiguration",
            "s3:PutEncryptionConfiguration",
            "s3:PutReplicationConfiguration",
            "s3:PutAccelerateConfiguration",
            "s3:PutIntelligentTieringConfiguration",
            "s3:PutInventoryConfiguration",
            "s3:PutAnalyticsConfiguration",
            "s3:PutMetricsConfiguration",
          ] :
          anytrue([for a in flatten([s.Action]) : can(regex(format("^%s$", replace(a, "*", ".*")), wanted))])
        ]
        if contains(flatten([s.Resource]), "arn:aws:s3:::${output.state_bucket_name}")
      ]
    ]))
    error_message = "The S3 statement must deny every bucket-level write: deletion, policy, versioning, public access block, ownership, ACL, object lock, tags, logging, notifications, lifecycle, encryption, replication and the other bucket configurations."
  }
}

# The release object and the own state stay writable: no Deny of the three
# inline policies of a role matches an object action on app/<env>/* or on
# <env>/terraform.tfstate and its lock.
run "deploy_roles_still_write_their_release_and_state" {
  command = apply

  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in flatten([
          jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap[env].policy).Statement,
          jsondecode(aws_iam_role_policy.ci_apply_state[env].policy).Statement,
          jsondecode(aws_iam_role_policy.ci_apply_iam[env].policy).Statement,
          ]) : [
          for r in flatten([s.Resource]) : [
            for target in [
              format("arn:aws:s3:::%s/app/%s/app-0123456789ab.zip", output.artifacts_bucket_name, env),
              format("arn:aws:s3:::%s/%s/terraform.tfstate", output.state_bucket_name, env),
              format("arn:aws:s3:::%s/%s/terraform.tfstate.tflock", output.state_bucket_name, env),
            ] :
            !can(regex(format("^%s$", replace(replace(r, ".", "\\."), "*", ".*")), target))
          ]
        ]
        if s.Effect == "Deny" && anytrue(flatten([
          for a in flatten([s.Action]) : [
            for needed in ["s3:PutObject", "s3:PutObjectTagging", "s3:GetObject", "s3:DeleteObject"] :
            can(regex(format("^%s$", replace(a, "*", ".*")), needed))
          ]
        ]))
      ]
    ]))
    error_message = "No Deny of an apply role may cover the object actions on its own release (app/<env>/*), its state or its lock."
  }

  # No action pattern of protect-bootstrap matches an object action, so even
  # a resource with /* added later would not block a release.
  assert {
    condition = alltrue(flatten([
      for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap["dev"].policy).Statement : [
        for a in flatten([s.Action]) : [
          for needed in ["s3:PutObject", "s3:PutObjectTagging", "s3:GetObject", "s3:DeleteObject", "s3:ListBucket"] :
          !can(regex(format("^%s$", replace(a, "*", ".*")), needed))
        ]
      ]
    ]))
    error_message = "No action of protect-bootstrap may match s3:PutObject, s3:PutObjectTagging, s3:GetObject, s3:DeleteObject or s3:ListBucket."
  }
}

run "protect_bootstrap_denies_changes_to_the_alerts_the_parameter_and_the_budget" {
  command = apply

  # kms:DeleteAlias and kms:UpdateAlias are checked on the alias and on the
  # key (Service Authorization Reference for AWS KMS). A grant gives another
  # principal use of the key without the key policy, so CreateGrant,
  # RetireGrant and RevokeGrant (resource type key) are denied too.
  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap[env].policy).Statement : s
        if toset(flatten([s.Resource])) == toset([aws_kms_key.alerts.arn, aws_kms_alias.alerts.arn]) &&
        length(setsubtract(toset([
          "kms:ScheduleKeyDeletion",
          "kms:DisableKey",
          "kms:PutKeyPolicy",
          "kms:DeleteAlias",
          "kms:UpdateAlias",
          "kms:DisableKeyRotation",
          "kms:CreateGrant",
          "kms:RetireGrant",
          "kms:RevokeGrant",
        ]), toset(flatten([s.Action])))) == 0
      ]) == 1
    ])
    error_message = "protect-bootstrap must deny kms:ScheduleKeyDeletion, kms:DisableKey, kms:PutKeyPolicy, kms:DeleteAlias, kms:UpdateAlias, kms:DisableKeyRotation, kms:CreateGrant, kms:RetireGrant and kms:RevokeGrant on the alert key and its alias."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap[env].policy).Statement : s
        if tolist(flatten([s.Resource])) == tolist([aws_sns_topic.alerts.arn]) &&
        length(setsubtract(toset([
          "sns:DeleteTopic",
          "sns:SetTopicAttributes",
          "sns:AddPermission",
          "sns:RemovePermission",
          "sns:Subscribe",
          "sns:Unsubscribe",
          "sns:SetSubscriptionAttributes",
        ]), toset(flatten([s.Action])))) == 0
      ]) == 1
    ])
    error_message = "protect-bootstrap must deny deleting the alert topic, changing its attributes, permissions and subscriptions, on the topic devop2-alerts."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap[env].policy).Statement : s
        if tolist(flatten([s.Resource])) == tolist([aws_ssm_parameter.artifacts_bucket_name.arn]) &&
        toset(flatten([s.Action])) == toset(["ssm:PutParameter", "ssm:DeleteParameter", "ssm:DeleteParameters"])
      ]) == 1
    ])
    error_message = "protect-bootstrap must deny ssm:PutParameter, ssm:DeleteParameter and ssm:DeleteParameters on /devop2/artifacts-bucket-name only."
  }

  # Budgets supports resource-level permissions: budget/<name>, and
  # budget/<name>/action/<id> for budget actions (Service Authorization
  # Reference for AWS Budget Service). ModifyBudget covers creating,
  # updating and deleting the budget, its notifications and subscribers.
  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap[env].policy).Statement : s
        if toset(flatten([s.Resource])) == toset([aws_budgets_budget.monthly.arn, "${aws_budgets_budget.monthly.arn}/action/*"]) &&
        length(setsubtract(toset([
          "budgets:ModifyBudget",
          "budgets:TagResource",
          "budgets:UntagResource",
          "budgets:CreateBudgetAction",
          "budgets:UpdateBudgetAction",
          "budgets:DeleteBudgetAction",
          "budgets:ExecuteBudgetAction",
        ]), toset(flatten([s.Action])))) == 0
      ]) == 1
    ])
    error_message = "protect-bootstrap must deny the budget writes, budgets:ModifyBudget first, on the budget and its budget actions."
  }
}

run "protect_bootstrap_denies_changes_to_the_ci_roles_and_the_oidc_provider" {
  command = apply

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap[env].policy).Statement : s
        if tolist(flatten([s.Resource])) == tolist(["arn:aws:iam::123456789012:role/devop2-ci-*"]) &&
        length(setsubtract(toset([
          "iam:CreateRole",
          "iam:DeleteRole",
          "iam:UpdateRole",
          "iam:UpdateRoleDescription",
          "iam:UpdateAssumeRolePolicy",
          "iam:PutRolePolicy",
          "iam:DeleteRolePolicy",
          "iam:AttachRolePolicy",
          "iam:DetachRolePolicy",
          "iam:PutRolePermissionsBoundary",
          "iam:DeleteRolePermissionsBoundary",
          "iam:TagRole",
          "iam:UntagRole",
          "iam:PassRole",
        ]), toset(flatten([s.Action])))) == 0
      ]) == 1
    ])
    error_message = "protect-bootstrap must deny every IAM write on role/devop2-ci-*: create, delete, update, trust, inline and managed policies, boundary, tags and PassRole."
  }

  # Every write action with the resource type oidc-provider in the Service
  # Authorization Reference for IAM, except the create action, which takes
  # no existing provider.
  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap[env].policy).Statement : s
        if tolist(flatten([s.Resource])) == tolist([aws_iam_openid_connect_provider.github.arn]) &&
        length(setsubtract(toset([
          "iam:DeleteOpenIDConnectProvider",
          "iam:UpdateOpenIDConnectProvider",
          "iam:UpdateOpenIDConnectProviderThumbprint",
          "iam:AddClientIDToOpenIDConnectProvider",
          "iam:RemoveClientIDFromOpenIDConnectProvider",
          "iam:TagOpenIDConnectProvider",
          "iam:UntagOpenIDConnectProvider",
        ]), toset(flatten([s.Action])))) == 0
      ]) == 1
    ])
    error_message = "protect-bootstrap must deny deleting and changing the GitHub OIDC provider, iam:UpdateOpenIDConnectProvider included."
  }

  # The role pattern covers the three CI roles, including the role itself.
  assert {
    condition = alltrue([
      for target in [
        "arn:aws:iam::123456789012:role/devop2-ci-plan",
        "arn:aws:iam::123456789012:role/devop2-ci-apply-dev",
        "arn:aws:iam::123456789012:role/devop2-ci-apply-prod",
      ] :
      anytrue(flatten([
        for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap["dev"].policy).Statement : [
          for r in flatten([s.Resource]) : can(regex(format("^%s$", replace(replace(r, ".", "\\."), "*", ".*")), target))
        ]
        if contains(flatten([s.Action]), "iam:PutRolePolicy")
      ]))
    ])
    error_message = "The IAM Deny must cover devop2-ci-plan, devop2-ci-apply-dev and devop2-ci-apply-prod."
  }

  # The app role and its instance profile, which a deployment creates and
  # changes, stay outside every resource of the IAM statements of
  # protect-bootstrap. The account-level statements on "*" name S3, Cost
  # Explorer and billing console actions only, which IAM never evaluates on a
  # role.
  assert {
    condition = alltrue(flatten([
      for env in ["dev", "prod"] : [
        for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap[env].policy).Statement : [
          for r in flatten([s.Resource]) : [
            for target in [
              format("arn:aws:iam::123456789012:role/devop2-%s-app", env),
              format("arn:aws:iam::123456789012:instance-profile/devop2-%s-app", env),
            ] :
            !can(regex(format("^%s$", replace(replace(r, ".", "\\."), "*", ".*")), target))
          ]
        ]
        if anytrue([for a in flatten([s.Action]) : startswith(a, "iam:")])
      ]
    ]))
    error_message = "protect-bootstrap must not cover the app role or the instance profile of an environment."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap["dev"].policy).Statement :
      !contains(flatten([s.Resource]), "*")
      if anytrue([for a in flatten([s.Action]) : startswith(a, "iam:")])
    ])
    error_message = "No IAM statement of protect-bootstrap may use the resource \"*\"."
  }
}

# Account-level settings have no resource type: the account-level S3 Block
# Public Access (S3 User Guide, "Required permissions for Amazon S3 API
# operations", account operations: the Resource must be "*"; the account
# DeletePublicAccessBlock also needs s3:PutAccountPublicAccessBlock, and no
# separate delete action exists) and the activation of cost allocation tags,
# which bootstrap/ manages (Service Authorization Reference for AWS Cost
# Explorer Service: UpdateCostAllocationTagsStatus lists no resource type).
# The table of API operations of that reference lists two IAM actions for
# UpdateCostAllocationTagsStatus: ce:UpdateCostAllocationTagsStatus and
# aws-portal:ModifyBilling. The Billing User Guide says the aws-portal
# actions reached the end of standard support in July 2023 and maps
# aws-portal:ModifyBilling to the newer actions, among them
# ce:UpdateCostAllocationTagsStatus. The Deny names both, so it holds in an
# account that still evaluates the older action. All were read 2026-12-22.
run "protect_bootstrap_denies_the_account_level_settings" {
  command = apply

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap[env].policy).Statement : s
        if tolist(flatten([s.Resource])) == tolist(["*"]) &&
        toset(flatten([s.Action])) == toset(["s3:PutAccountPublicAccessBlock"])
      ]) == 1
    ])
    error_message = "protect-bootstrap must deny s3:PutAccountPublicAccessBlock on \"*\" in a statement of its own."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap[env].policy).Statement : s
        if tolist(flatten([s.Resource])) == tolist(["*"]) &&
        toset(flatten([s.Action])) == toset(["ce:UpdateCostAllocationTagsStatus", "aws-portal:ModifyBilling"])
      ]) == 1
    ])
    error_message = "protect-bootstrap must deny ce:UpdateCostAllocationTagsStatus and aws-portal:ModifyBilling on \"*\" in a statement of their own."
  }

  # The Deny on "*" must not reach the bucket-level public access block of a
  # bucket that an environment might create later, any object action, or a
  # read of Cost Explorer or of the billing console.
  assert {
    condition = alltrue(flatten([
      for s in jsondecode(aws_iam_role_policy.ci_apply_protect_bootstrap["dev"].policy).Statement : [
        for a in flatten([s.Action]) : [
          for needed in ["s3:PutBucketPublicAccessBlock", "s3:PutObject", "s3:GetObject", "s3:ListBucket", "ce:GetCostAndUsage", "aws-portal:ViewBilling"] :
          !can(regex(format("^%s$", replace(a, "*", ".*")), needed))
        ]
      ]
      if contains(flatten([s.Resource]), "*")
    ]))
    error_message = "The account-level Deny statements must not match a bucket-level or object action, a Cost Explorer read or a billing console read."
  }
}

# --- Outputs ------------------------------------------------------------------

run "apply_role_outputs" {
  command = apply

  assert {
    condition     = output.ci_apply_dev_role_arn == aws_iam_role.ci_apply["dev"].arn && output.ci_apply_prod_role_arn == aws_iam_role.ci_apply["prod"].arn
    error_message = "The outputs must give the ARNs of the two apply roles."
  }

  assert {
    condition     = issensitive(output.ci_apply_dev_role_arn) && issensitive(output.ci_apply_prod_role_arn) && issensitive(output.workload_boundary_policy_arn)
    error_message = "The ARN outputs hold the account ID and must be sensitive."
  }

  assert {
    condition     = !issensitive(output.workload_boundary_policy_name)
    error_message = "The boundary name holds no account ID and stays readable."
  }
}
