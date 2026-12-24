resource "aws_s3_bucket" "this" {
  # checkov:skip=CKV_AWS_18: Access logging needs a second log bucket; CloudTrail management events already record who changed the bucket. See ADR 0007.
  # checkov:skip=CKV_AWS_144: Cross-region replication doubles storage cost; versioning covers recovery for this project. See ADR 0007.
  # checkov:skip=CKV2_AWS_62: Nothing consumes object events from state or artifact buckets. See ADR 0007.
  bucket = var.name

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    # No kms_master_key_id: S3 uses the AWS managed key aws/s3, which is free.
    apply_server_side_encryption_by_default {
      sse_algorithm = "aws:kms"
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "this" {
  bucket = aws_s3_bucket.this.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_policy" "this" {
  bucket = aws_s3_bucket.this.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.this.arn,
          "${aws_s3_bucket.this.arn}/*",
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      },
      {
        # An access point is a second way into the bucket, with its own ARN
        # and policy. Identity policies that deny a path such as
        # <bucket>/bootstrap/* name the bucket ARN, so a request sent through
        # an access point might not match them. Nothing in this project uses
        # access points, so every request that comes through one is denied
        # here. s3:DataAccessPointArn, "Filters access by an access point
        # Amazon Resource Name (ARN)", is present only for such a request
        # (Service Authorization Reference, "Actions, resources, and condition
        # keys for Amazon S3", condition keys; S3 User Guide, "Configuring
        # IAM policies for using access points", read 2026-12-24), so Null =
        # false matches it and no other request.
        Sid       = "DenyAccessPoints"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.this.arn,
          "${aws_s3_bucket.this.arn}/*",
        ]
        Condition = {
          Null = {
            "s3:DataAccessPointArn" = "false"
          }
        }
      },
    ]
  })

  # S3 rejects concurrent changes to the same bucket's access settings.
  depends_on = [aws_s3_bucket_public_access_block.this]
}

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    id     = "expire-noncurrent-versions"
    status = "Enabled"

    # An empty filter applies the rule to every object in the bucket.
    filter {}

    noncurrent_version_expiration {
      noncurrent_days = var.noncurrent_version_expiration_days
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  # Noncurrent version rules only make sense once versioning is enabled.
  depends_on = [aws_s3_bucket_versioning.this]
}
