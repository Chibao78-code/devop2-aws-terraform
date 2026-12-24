# Unit tests for the secure-bucket module. The AWS provider is mocked, so the
# tests need no credentials and create nothing in AWS.

mock_provider "aws" {}

variables {
  name = "devop2-test-a1b2c3"
}

run "secure_defaults" {
  command = apply

  assert {
    condition     = aws_s3_bucket.this.bucket == var.name
    error_message = "The bucket name must come from var.name."
  }

  assert {
    condition     = output.id == var.name
    error_message = "Output id must be the bucket name."
  }

  assert {
    condition     = one(aws_s3_bucket_versioning.this.versioning_configuration).status == "Enabled"
    error_message = "Versioning must be enabled."
  }

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.this.block_public_acls,
      aws_s3_bucket_public_access_block.this.block_public_policy,
      aws_s3_bucket_public_access_block.this.ignore_public_acls,
      aws_s3_bucket_public_access_block.this.restrict_public_buckets,
    ])
    error_message = "All four public access block settings must be true."
  }

  assert {
    condition     = one(one(aws_s3_bucket_server_side_encryption_configuration.this.rule).apply_server_side_encryption_by_default).sse_algorithm == "aws:kms"
    error_message = "Default encryption must be SSE-KMS."
  }

  assert {
    condition     = one(aws_s3_bucket_server_side_encryption_configuration.this.rule).bucket_key_enabled == true
    error_message = "S3 Bucket Keys must be enabled to reduce KMS requests."
  }

  assert {
    condition     = one(aws_s3_bucket_ownership_controls.this.rule).object_ownership == "BucketOwnerEnforced"
    error_message = "ACLs must be disabled with BucketOwnerEnforced."
  }

  assert {
    condition = anytrue([
      for statement in jsondecode(aws_s3_bucket_policy.this.policy).Statement :
      statement.Effect == "Deny" &&
      statement.Principal == "*" &&
      statement.Action == "s3:*" &&
      try(statement.Condition.Bool["aws:SecureTransport"], "") == "false" &&
      toset(statement.Resource) == toset([aws_s3_bucket.this.arn, "${aws_s3_bucket.this.arn}/*"])
    ])
    error_message = "The bucket policy must deny every request to the bucket and its objects that does not use HTTPS."
  }

  # Access points are a second path to the bucket, with their own ARNs and
  # policies. Nothing in this project uses one, so the bucket policy denies
  # every request that comes through an access point: s3:DataAccessPointArn
  # is present (Null = false) only for such a request.
  assert {
    condition = anytrue([
      for statement in jsondecode(aws_s3_bucket_policy.this.policy).Statement :
      statement.Effect == "Deny" &&
      statement.Principal == "*" &&
      statement.Action == "s3:*" &&
      keys(try(statement.Condition, {})) == ["Null"] &&
      try(statement.Condition.Null, {}) == { "s3:DataAccessPointArn" = "false" } &&
      toset(statement.Resource) == toset([aws_s3_bucket.this.arn, "${aws_s3_bucket.this.arn}/*"])
    ])
    error_message = "The bucket policy must deny every request to the bucket and its objects that comes through an access point (Null s3:DataAccessPointArn = false)."
  }

  # Only Deny statements: the policy restricts and never grants, so
  # block_public_policy accepts it and IAM decides who may use the bucket.
  assert {
    condition = (
      length(jsondecode(aws_s3_bucket_policy.this.policy).Statement) == 2 &&
      alltrue([for statement in jsondecode(aws_s3_bucket_policy.this.policy).Statement : statement.Effect == "Deny"])
    )
    error_message = "The bucket policy must have exactly two statements, both Deny: plain HTTP and access points."
  }

  assert {
    condition     = one(aws_s3_bucket_lifecycle_configuration.this.rule).status == "Enabled"
    error_message = "The lifecycle rule must be enabled."
  }

  assert {
    condition     = one(one(aws_s3_bucket_lifecycle_configuration.this.rule).noncurrent_version_expiration).noncurrent_days == 90
    error_message = "Noncurrent versions must expire after 90 days by default."
  }

  assert {
    condition     = one(one(aws_s3_bucket_lifecycle_configuration.this.rule).abort_incomplete_multipart_upload).days_after_initiation == 7
    error_message = "Incomplete multipart uploads must be aborted after 7 days."
  }
}

run "custom_noncurrent_version_expiration" {
  command = plan

  variables {
    noncurrent_version_expiration_days = 30
  }

  assert {
    condition     = one(one(aws_s3_bucket_lifecycle_configuration.this.rule).noncurrent_version_expiration).noncurrent_days == 30
    error_message = "noncurrent_version_expiration_days must set the noncurrent version expiration."
  }
}

run "accepts_name_with_3_characters" {
  command = plan

  variables {
    name = "abc"
  }

  assert {
    condition     = length(var.name) == 3
    error_message = "The test name must be exactly 3 characters, the shortest name S3 allows."
  }

  assert {
    condition     = aws_s3_bucket.this.bucket == var.name
    error_message = "A valid 3-character name must be accepted as the bucket name."
  }
}

run "accepts_name_with_63_characters" {
  command = plan

  variables {
    name = "devop2-test-01234567890123456789012345678901234567890123456789a"
  }

  assert {
    condition     = length(var.name) == 63
    error_message = "The test name must be exactly 63 characters, the longest name S3 allows."
  }

  assert {
    condition     = aws_s3_bucket.this.bucket == var.name
    error_message = "A valid 63-character name must be accepted as the bucket name."
  }
}

run "rejects_name_that_is_too_short" {
  command = plan

  variables {
    name = "ab"
  }

  expect_failures = [var.name]
}

run "rejects_name_that_is_too_long" {
  command = plan

  variables {
    # 64 characters: the name from accepts_name_with_63_characters plus "b".
    name = "devop2-test-01234567890123456789012345678901234567890123456789ab"
  }

  expect_failures = [var.name]
}

run "rejects_uppercase_letters" {
  command = plan

  variables {
    name = "Devop2-Test-Bucket"
  }

  expect_failures = [var.name]
}

run "rejects_name_that_starts_with_a_hyphen" {
  command = plan

  variables {
    name = "-devop2-test"
  }

  expect_failures = [var.name]
}

run "rejects_name_that_ends_with_a_hyphen" {
  command = plan

  variables {
    name = "devop2-test-"
  }

  expect_failures = [var.name]
}

run "rejects_periods" {
  command = plan

  variables {
    name = "devop2.test.bucket"
  }

  expect_failures = [var.name]
}

run "rejects_reserved_prefix" {
  command = plan

  variables {
    name = "xn--devop2-test"
  }

  expect_failures = [var.name]
}

run "rejects_reserved_prefix_sthree" {
  command = plan

  variables {
    name = "sthree-devop2-test"
  }

  expect_failures = [var.name]
}

run "rejects_reserved_prefix_amzn_s3_demo" {
  command = plan

  variables {
    name = "amzn-s3-demo-devop2-test"
  }

  expect_failures = [var.name]
}

run "rejects_reserved_suffix" {
  command = plan

  variables {
    name = "devop2-test-s3alias"
  }

  expect_failures = [var.name]
}

run "rejects_reserved_suffix_ol_s3" {
  command = plan

  variables {
    name = "devop2-test--ol-s3"
  }

  expect_failures = [var.name]
}

run "rejects_reserved_suffix_x_s3" {
  command = plan

  variables {
    name = "devop2-test--x-s3"
  }

  expect_failures = [var.name]
}

run "rejects_reserved_suffix_table_s3" {
  command = plan

  variables {
    name = "devop2-test--table-s3"
  }

  expect_failures = [var.name]
}

run "rejects_reserved_suffix_an" {
  command = plan

  variables {
    name = "devop2-test-an"
  }

  expect_failures = [var.name]
}

run "rejects_zero_day_expiration" {
  command = plan

  variables {
    noncurrent_version_expiration_days = 0
  }

  expect_failures = [var.noncurrent_version_expiration_days]
}
