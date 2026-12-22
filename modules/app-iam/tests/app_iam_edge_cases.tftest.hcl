# QA edge cases for the app instance role (Task 8 review). The AWS provider is
# mocked, so no credentials are needed.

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

# The prefix ends with a slash, so app/dev/* cannot match app/devx/... or
# app/dev-old/..., and it never reaches app/prod/.
run "dev_prefix_ends_with_a_slash" {
  command = plan

  assert {
    condition     = trimsuffix(jsondecode(aws_iam_role_policy.artifacts.policy).Statement[0].Resource, "*") == "arn:aws:s3:::devop2-artifacts-abc123/app/dev/"
    error_message = "The resource without its trailing wildcard must be the folder app/dev/, ending with a slash."
  }

  assert {
    condition     = !strcontains(jsondecode(aws_iam_role_policy.artifacts.policy).Statement[0].Resource, "prod")
    error_message = "The dev resource must not name prod."
  }
}

# The same wildcard rule as run no_wildcards, for prod.
run "prod_resource_has_one_trailing_wildcard" {
  command = plan

  variables {
    name_prefix = "devop2-prod"
    environment = "prod"
  }

  assert {
    condition = (
      length(regexall("\\*", jsondecode(aws_iam_role_policy.artifacts.policy).Statement[0].Resource)) == 1 &&
      trimsuffix(jsondecode(aws_iam_role_policy.artifacts.policy).Statement[0].Resource, "*") == "arn:aws:s3:::devop2-artifacts-abc123/app/prod/"
    )
    error_message = "The prod resource must be app/prod/* with one wildcard only, at the end."
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.artifacts.policy).Statement[0].Action == "s3:GetObject"
    error_message = "prod must allow only s3:GetObject as well."
  }

  assert {
    condition     = jsondecode(aws_iam_role.this.assume_role_policy).Statement[0].Principal == { Service = "ec2.amazonaws.com" }
    error_message = "prod must trust only ec2.amazonaws.com as well."
  }
}

# The instance profile name limit (128) is wider than the role name limit
# (64), so the 64-character role name always fits the instance profile.
run "longest_prefix_fits_the_instance_profile" {
  command = plan

  variables {
    name_prefix = "a23456789012345678901234567890123456789012345678901234567890"
  }

  assert {
    condition     = length(aws_iam_instance_profile.this.name) == 64 && aws_iam_instance_profile.this.name == aws_iam_role.this.name
    error_message = "The instance profile must have the role name, 64 characters for a 60-character prefix."
  }
}

run "rejects_environment_with_capital_letter" {
  command = plan

  variables {
    environment = "Dev"
  }

  expect_failures = [var.environment]
}

run "rejects_empty_environment" {
  command = plan

  variables {
    environment = ""
  }

  expect_failures = [var.environment]
}

run "rejects_bucket_name_with_capital_letters" {
  command = plan

  variables {
    artifacts_bucket_name = "Devop2-Artifacts-abc123"
  }

  expect_failures = [var.artifacts_bucket_name]
}

# A bucket ARN instead of a name would give arn:aws:s3:::arn:aws:s3:::...
run "rejects_bucket_arn_instead_of_name" {
  command = plan

  variables {
    artifacts_bucket_name = "arn:aws:s3:::devop2-artifacts-abc123"
  }

  expect_failures = [var.artifacts_bucket_name]
}

run "rejects_bucket_name_of_two_characters" {
  command = plan

  variables {
    artifacts_bucket_name = "ab"
  }

  expect_failures = [var.artifacts_bucket_name]
}

run "rejects_bucket_name_ending_with_hyphen" {
  command = plan

  variables {
    artifacts_bucket_name = "devop2-artifacts-"
  }

  expect_failures = [var.artifacts_bucket_name]
}

# 111122223333 is the example account ID of the AWS documentation.
run "accepts_boundary_in_another_partition" {
  command = plan

  variables {
    permissions_boundary_arn = "arn:aws-us-gov:iam::111122223333:policy/devop2-workload-boundary"
  }

  assert {
    condition     = aws_iam_role.this.permissions_boundary == "arn:aws-us-gov:iam::111122223333:policy/devop2-workload-boundary"
    error_message = "A policy ARN in another partition must be accepted as the boundary."
  }
}

run "rejects_boundary_with_short_account_id" {
  command = plan

  variables {
    permissions_boundary_arn = "arn:aws:iam::12345:policy/devop2-workload-boundary"
  }

  expect_failures = [var.permissions_boundary_arn]
}
