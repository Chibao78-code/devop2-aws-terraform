# The artifacts bucket and the SSM parameter that tells the environments its
# name (Task 7). The AWS provider is mocked; the random provider runs for
# real.

mock_provider "aws" {
  # Under command = apply the provider checks that the alert subscription
  # (Task 12) gets a topic ARN in the AWS format. 123456789012 is the example
  # account ID of the AWS documentation, not a real account.
  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts"
    }
  }

  # The policy ARN of the CI plan role (Task 13) is built from the partition,
  # and the provider checks that the partition is aws or aws-<name>.
  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }
}

variables {
  owner          = "test-owner"
  repository_url = "https://github.com/example/devop2-aws-terraform"
  budget_email   = "alerts@example.com"
  alert_email    = "alerts@example.com"
}

run "artifacts_bucket_and_parameter" {
  command = apply

  assert {
    condition     = can(regex("^devop2-artifacts-[0-9a-f]{6}$", module.artifacts_bucket.id))
    error_message = "The artifacts bucket name must be devop2-artifacts- followed by 6 hex characters."
  }

  assert {
    condition     = trimprefix(module.artifacts_bucket.id, "devop2-artifacts-") == trimprefix(module.state_bucket.id, "devop2-tfstate-")
    error_message = "The artifacts bucket must end with the same random suffix as the state bucket."
  }

  assert {
    condition     = output.artifacts_bucket_name == module.artifacts_bucket.id
    error_message = "The artifacts_bucket_name output must be the name of the artifacts bucket."
  }

  assert {
    condition     = aws_ssm_parameter.artifacts_bucket_name.name == "/devop2/artifacts-bucket-name"
    error_message = "The parameter must be /devop2/artifacts-bucket-name; envs/* read it by this name."
  }

  assert {
    condition     = aws_ssm_parameter.artifacts_bucket_name.type == "String"
    error_message = "The parameter must have type String: the bucket name is not a secret."
  }

  # insecure_value keeps the name readable in the plan; value would mark it
  # sensitive and hide it (provider documentation of aws_ssm_parameter,
  # v6.75.0). If the code set value instead, the mock would fill
  # insecure_value with a random string and this assert would fail.
  assert {
    condition     = aws_ssm_parameter.artifacts_bucket_name.insecure_value == module.artifacts_bucket.id
    error_message = "The parameter must hold the artifacts bucket name in insecure_value."
  }
}
