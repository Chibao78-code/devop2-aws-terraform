# QA edge cases for the exclusive policy lists (Task 9 review). The AWS
# provider is mocked, so no credentials are needed.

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

# The exclusive lists name exactly what the attachment and the inline policy
# resources create, so the two never fight over the role (no permanent
# drift).
run "exclusive_lists_match_the_policy_resources" {
  command = plan

  assert {
    condition     = toset(aws_iam_role_policy_attachments_exclusive.this.policy_arns) == toset([aws_iam_role_policy_attachment.ssm.policy_arn])
    error_message = "The exclusive managed policy list must be exactly the ARN of the SSM attachment."
  }

  assert {
    condition     = toset(aws_iam_role_policies_exclusive.this.policy_names) == toset([aws_iam_role_policy.artifacts.name])
    error_message = "The exclusive inline policy list must be exactly the name of the artifacts policy."
  }

  assert {
    condition     = aws_iam_role_policies_exclusive.this.role_name == "devop2-dev-app" && aws_iam_role_policy_attachments_exclusive.this.role_name == "devop2-dev-app"
    error_message = "Both exclusive lists must belong to the role devop2-dev-app."
  }
}

# In another partition the managed policy ARN in the exclusive list follows
# the partition too.
run "exclusive_managed_list_follows_the_partition" {
  command = plan

  override_data {
    target = data.aws_partition.current
    values = {
      partition = "aws-cn"
    }
  }

  assert {
    condition     = toset(aws_iam_role_policy_attachments_exclusive.this.policy_arns) == toset(["arn:aws-cn:iam::aws:policy/AmazonSSMManagedInstanceCore"])
    error_message = "The exclusive managed policy list must use the partition of the provider."
  }
}

# prod gets its own role and the same two lists.
run "exclusive_lists_for_prod" {
  command = plan

  variables {
    name_prefix = "devop2-prod"
    environment = "prod"
  }

  assert {
    condition = (
      aws_iam_role_policies_exclusive.this.role_name == "devop2-prod-app" &&
      toset(aws_iam_role_policies_exclusive.this.policy_names) == toset(["read-app-releases"])
    )
    error_message = "prod must keep only read-app-releases as inline policy on devop2-prod-app."
  }
}
