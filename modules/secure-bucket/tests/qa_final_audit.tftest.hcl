# QA tests for the access point statement of the bucket policy (tester,
# docs/qa/review-final-audit.md). The AWS provider is mocked, so the tests
# need no credentials and create nothing in AWS.

mock_provider "aws" {}

variables {
  name = "devop2-test-a1b2c3"
}

# Every statement is a Deny with a condition, so no statement denies a normal
# request: aws:SecureTransport is true for HTTPS, and s3:DataAccessPointArn is
# absent unless the request comes through an access point (Service
# Authorization Reference for Amazon S3, condition keys, read 2026-12-24).
# A Deny without a condition, or a Null condition of "true", would deny every
# request to the bucket, also the ones of Terraform and of the instances.
run "qa_bucket_policy_denies_only_conditioned_requests" {
  command = apply

  assert {
    condition = alltrue([
      for s in jsondecode(aws_s3_bucket_policy.this.policy).Statement :
      s.Effect == "Deny" && length(keys(try(s.Condition, {}))) > 0
    ])
    error_message = "Every statement of the bucket policy must be a Deny with a condition."
  }

  assert {
    condition = toset(flatten([
      for s in jsondecode(aws_s3_bucket_policy.this.policy).Statement : [
        for operator, keys_and_values in s.Condition : [
          for key, value in keys_and_values : format("%s %s %s", operator, key, value)
        ]
      ]
    ])) == toset(["Bool aws:SecureTransport false", "Null s3:DataAccessPointArn false"])
    error_message = "The bucket policy conditions must be exactly Bool aws:SecureTransport = false and Null s3:DataAccessPointArn = false."
  }

  assert {
    condition     = length([for s in jsondecode(aws_s3_bucket_policy.this.policy).Statement : s.Sid if s.Sid == "DenyAccessPoints"]) == 1
    error_message = "The bucket policy must have one statement DenyAccessPoints."
  }
}
