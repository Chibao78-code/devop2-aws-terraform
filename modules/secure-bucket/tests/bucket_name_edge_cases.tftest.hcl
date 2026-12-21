# Extra edge cases for the bucket name validation, added in round 2 of the
# Task 2 QA review (docs/qa/review-task-02.md, section 9). The AWS provider is
# mocked, so the tests need no credentials and create nothing in AWS.
#
# Every run is a plan against this file's own empty state, so no result
# depends on how the mock provider plans a change to an existing bucket.
# Naming rules: https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html

mock_provider "aws" {}

run "accepts_reserved_prefixes_inside_a_name" {
  command = plan

  variables {
    # xn--, sthree- and amzn-s3-demo- are reserved only at the start of a name.
    name = "devop2-xn--sthree-amzn-s3-demo-test"
  }

  assert {
    condition     = aws_s3_bucket.this.bucket == var.name
    error_message = "A reserved prefix in the middle of a name must be accepted. S3 reserves it only at the start."
  }
}

run "accepts_reserved_suffixes_inside_a_name" {
  command = plan

  variables {
    # -s3alias, --ol-s3, --x-s3, --table-s3 and -an are reserved only at the end of a name.
    name = "devop2-s3alias--ol-s3--x-s3--table-s3-an-test"
  }

  assert {
    condition     = aws_s3_bucket.this.bucket == var.name
    error_message = "A reserved suffix in the middle of a name must be accepted. S3 reserves it only at the end."
  }
}

run "accepts_consecutive_hyphens_inside_a_name" {
  command = plan

  variables {
    # S3 forbids two adjacent periods, not two adjacent hyphens.
    name = "devop2--test"
  }

  assert {
    condition     = aws_s3_bucket.this.bucket == var.name
    error_message = "Two adjacent hyphens inside a name must be accepted. S3 allows them."
  }
}

run "rejects_underscores" {
  command = plan

  variables {
    name = "devop2_test"
  }

  expect_failures = [var.name]
}
