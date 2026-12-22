# The AWS provider is mocked, so no credentials are needed. The mock returns
# the partition "aws", as in every commercial Region.

mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }
}

variables {
  name_prefix           = "devop2-dev"
  environment           = "dev"
  artifacts_bucket_name = "devop2-artifacts-abc123"
}

run "role_name_and_trust_policy" {
  command = plan

  assert {
    condition     = aws_iam_role.this.name == "devop2-dev-app"
    error_message = "The role must be named <name_prefix>-app."
  }

  assert {
    condition     = length(jsondecode(aws_iam_role.this.assume_role_policy).Statement) == 1
    error_message = "The trust policy must have exactly one statement."
  }

  assert {
    condition     = jsondecode(aws_iam_role.this.assume_role_policy).Statement[0].Effect == "Allow"
    error_message = "The trust statement must allow."
  }

  assert {
    condition     = jsondecode(aws_iam_role.this.assume_role_policy).Statement[0].Action == "sts:AssumeRole"
    error_message = "The trust statement must allow only sts:AssumeRole."
  }

  assert {
    condition     = jsondecode(aws_iam_role.this.assume_role_policy).Statement[0].Principal == { Service = "ec2.amazonaws.com" }
    error_message = "The only principal must be the service ec2.amazonaws.com."
  }

  # No Condition, NotPrincipal or NotAction can widen or change the statement.
  assert {
    condition     = keys(jsondecode(aws_iam_role.this.assume_role_policy).Statement[0]) == ["Action", "Effect", "Principal", "Sid"]
    error_message = "The trust statement must have only Sid, Effect, Principal and Action."
  }
}

run "ssm_managed_policy" {
  command = plan

  assert {
    condition     = aws_iam_role_policy_attachment.ssm.policy_arn == "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
    error_message = "The role must have the AWS managed policy AmazonSSMManagedInstanceCore."
  }

  assert {
    condition     = aws_iam_role_policy_attachment.ssm.role == aws_iam_role.this.name
    error_message = "The managed policy must be attached to the app role."
  }
}

# The role keeps only the managed policies listed in the module. A policy
# attached by hand is removed at the next deployment, and the plan shows it.
run "exclusive_managed_policies" {
  command = plan

  assert {
    condition     = aws_iam_role_policy_attachments_exclusive.this.role_name == aws_iam_role.this.name
    error_message = "The exclusive list of managed policies must belong to the app role."
  }

  assert {
    condition = (
      length(aws_iam_role_policy_attachments_exclusive.this.policy_arns) == 1 &&
      contains(aws_iam_role_policy_attachments_exclusive.this.policy_arns, "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore")
    )
    error_message = "The exclusive list of managed policies must hold AmazonSSMManagedInstanceCore and nothing else."
  }
}

# Same for inline policies: only read-app-releases stays on the role.
run "exclusive_inline_policies" {
  command = plan

  assert {
    condition     = aws_iam_role_policies_exclusive.this.role_name == aws_iam_role.this.name
    error_message = "The exclusive list of inline policies must belong to the app role."
  }

  assert {
    condition = (
      length(aws_iam_role_policies_exclusive.this.policy_names) == 1 &&
      contains(aws_iam_role_policies_exclusive.this.policy_names, "read-app-releases")
    )
    error_message = "The exclusive list of inline policies must hold read-app-releases and nothing else."
  }
}

run "artifacts_inline_policy_dev" {
  command = plan

  assert {
    condition     = aws_iam_role_policy.artifacts.role == aws_iam_role.this.name
    error_message = "The inline policy must belong to the app role."
  }

  assert {
    condition     = length(jsondecode(aws_iam_role_policy.artifacts.policy).Statement) == 1
    error_message = "The inline policy must have exactly one statement."
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.artifacts.policy).Statement[0].Effect == "Allow"
    error_message = "The inline statement must allow."
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.artifacts.policy).Statement[0].Action == "s3:GetObject"
    error_message = "The inline statement must allow only s3:GetObject."
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.artifacts.policy).Statement[0].Resource == "arn:aws:s3:::devop2-artifacts-abc123/app/dev/*"
    error_message = "The inline statement must cover only the objects under app/dev/ in the artifacts bucket."
  }

  assert {
    condition     = keys(jsondecode(aws_iam_role_policy.artifacts.policy).Statement[0]) == ["Action", "Effect", "Resource", "Sid"]
    error_message = "The inline statement must have only Sid, Effect, Action and Resource."
  }

  assert {
    condition     = output.artifacts_read_arn == "arn:aws:s3:::devop2-artifacts-abc123/app/dev/*"
    error_message = "The artifacts_read_arn output must be the resource of the inline statement."
  }
}

# The only wildcard allowed is the trailing one after app/<env>/, which
# stands for the release keys app/<env>/app-<version>.zip.
run "no_wildcards" {
  command = plan

  assert {
    condition     = !strcontains(jsondecode(aws_iam_role.this.assume_role_policy).Statement[0].Action, "*")
    error_message = "The trust policy action must not contain a wildcard."
  }

  assert {
    condition     = !strcontains(jsondecode(aws_iam_role.this.assume_role_policy).Statement[0].Principal.Service, "*")
    error_message = "The trust policy principal must not contain a wildcard."
  }

  assert {
    condition     = !strcontains(jsondecode(aws_iam_role_policy.artifacts.policy).Statement[0].Action, "*")
    error_message = "The inline policy action must not contain a wildcard."
  }

  assert {
    condition = (
      length(regexall("\\*", jsondecode(aws_iam_role_policy.artifacts.policy).Statement[0].Resource)) == 1 &&
      endswith(jsondecode(aws_iam_role_policy.artifacts.policy).Statement[0].Resource, "/app/dev/*")
    )
    error_message = "The inline policy resource must have one wildcard only, at the end after /app/dev/."
  }
}

run "prod_prefix" {
  command = plan

  variables {
    name_prefix = "devop2-prod"
    environment = "prod"
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.artifacts.policy).Statement[0].Resource == "arn:aws:s3:::devop2-artifacts-abc123/app/prod/*"
    error_message = "With environment = prod the role must read only app/prod/*."
  }

  assert {
    condition     = aws_iam_role.this.name == "devop2-prod-app" && aws_iam_instance_profile.this.name == "devop2-prod-app"
    error_message = "With name_prefix = devop2-prod the role and the instance profile must be devop2-prod-app."
  }
}

run "no_permissions_boundary_by_default" {
  command = plan

  assert {
    condition     = aws_iam_role.this.permissions_boundary == null
    error_message = "Without permissions_boundary_arn the role must have no permissions boundary."
  }

  assert {
    condition     = output.permissions_boundary_arn == null
    error_message = "Without permissions_boundary_arn the permissions_boundary_arn output must be null."
  }
}

run "permissions_boundary_when_set" {
  command = plan

  variables {
    # 111122223333 is the example account ID of the AWS documentation.
    permissions_boundary_arn = "arn:aws:iam::111122223333:policy/devop2-workload-boundary"
  }

  assert {
    condition     = aws_iam_role.this.permissions_boundary == "arn:aws:iam::111122223333:policy/devop2-workload-boundary"
    error_message = "The role must use the permissions_boundary_arn input as its boundary."
  }

  # Read from the role, so a root test sees the boundary that the role
  # really gets, not only the input.
  assert {
    condition     = output.permissions_boundary_arn == aws_iam_role.this.permissions_boundary
    error_message = "The permissions_boundary_arn output must be the boundary of the role."
  }
}

run "instance_profile" {
  command = plan

  assert {
    condition     = aws_iam_instance_profile.this.name == "devop2-dev-app"
    error_message = "The instance profile must be named <name_prefix>-app."
  }

  assert {
    condition     = aws_iam_instance_profile.this.role == aws_iam_role.this.name
    error_message = "The instance profile must hold the app role."
  }
}

# Under apply the mock fills the ARNs, so the outputs can be compared.
run "outputs" {
  command = apply

  assert {
    condition     = output.role_name == "devop2-dev-app" && output.instance_profile_name == "devop2-dev-app"
    error_message = "role_name and instance_profile_name must be devop2-dev-app."
  }

  assert {
    condition     = output.role_arn == aws_iam_role.this.arn && output.instance_profile_arn == aws_iam_instance_profile.this.arn
    error_message = "role_arn and instance_profile_arn must come from the role and the instance profile."
  }
}

# The ARNs follow the partition of the provider, not a hard-coded "aws".
run "arns_follow_the_partition" {
  command = plan

  override_data {
    target = data.aws_partition.current
    values = {
      partition = "aws-cn"
    }
  }

  assert {
    condition     = aws_iam_role_policy_attachment.ssm.policy_arn == "arn:aws-cn:iam::aws:policy/AmazonSSMManagedInstanceCore"
    error_message = "The managed policy ARN must use the partition of the provider."
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.artifacts.policy).Statement[0].Resource == "arn:aws-cn:s3:::devop2-artifacts-abc123/app/dev/*"
    error_message = "The bucket ARN must use the partition of the provider."
  }
}

run "rejects_unknown_environment" {
  command = plan

  variables {
    environment = "staging"
  }

  expect_failures = [var.environment]
}

run "rejects_invalid_bucket_name" {
  command = plan

  variables {
    artifacts_bucket_name = "devop2-artifacts-*"
  }

  expect_failures = [var.artifacts_bucket_name]
}

run "rejects_bucket_name_with_a_path" {
  command = plan

  variables {
    artifacts_bucket_name = "devop2-artifacts-abc123/app"
  }

  expect_failures = [var.artifacts_bucket_name]
}

# IAM role names have at most 64 characters; "-app" adds 4.
run "accepts_name_prefix_of_60_characters" {
  command = plan

  variables {
    name_prefix = "a23456789012345678901234567890123456789012345678901234567890"
  }

  assert {
    condition     = length(aws_iam_role.this.name) == 64
    error_message = "A 60-character prefix must give a 64-character role name."
  }
}

run "rejects_name_prefix_of_61_characters" {
  command = plan

  variables {
    name_prefix = "a234567890123456789012345678901234567890123456789012345678901"
  }

  expect_failures = [var.name_prefix]
}

run "rejects_name_prefix_with_invalid_characters" {
  command = plan

  variables {
    name_prefix = "devop2 dev"
  }

  expect_failures = [var.name_prefix]
}

run "rejects_empty_name_prefix" {
  command = plan

  variables {
    name_prefix = ""
  }

  expect_failures = [var.name_prefix]
}

run "rejects_boundary_that_is_not_a_policy_arn" {
  command = plan

  variables {
    permissions_boundary_arn = "devop2-workload-boundary"
  }

  expect_failures = [var.permissions_boundary_arn]
}

run "rejects_boundary_that_is_a_role_arn" {
  command = plan

  variables {
    permissions_boundary_arn = "arn:aws:iam::111122223333:role/devop2-dev-app"
  }

  expect_failures = [var.permissions_boundary_arn]
}

# A boundary is one managed policy, so a wildcard in its name is a mistake
# (docs/qa/review-task-08.md, R8-06).
run "rejects_boundary_with_a_wildcard" {
  command = plan

  variables {
    permissions_boundary_arn = "arn:aws:iam::111122223333:policy/*"
  }

  expect_failures = [var.permissions_boundary_arn]
}

run "rejects_boundary_with_a_wildcard_inside_the_name" {
  command = plan

  variables {
    permissions_boundary_arn = "arn:aws:iam::111122223333:policy/devop2-*-boundary"
  }

  expect_failures = [var.permissions_boundary_arn]
}

# Managed policies may live under a path, for example /devop2/.
run "accepts_boundary_with_a_path" {
  command = plan

  variables {
    permissions_boundary_arn = "arn:aws:iam::111122223333:policy/devop2/devop2-workload-boundary"
  }

  assert {
    condition     = aws_iam_role.this.permissions_boundary == "arn:aws:iam::111122223333:policy/devop2/devop2-workload-boundary"
    error_message = "A boundary ARN with a policy path must be accepted."
  }
}
