# IAM role for the app instances, used through an instance profile. The
# instances get temporary credentials for this role from the instance
# metadata service, so no access key is stored on them.
#
# The role may do two things only: register with Systems Manager, so that
# engineers use Session Manager instead of SSH, and download the releases of
# its own environment from the artifacts bucket.

# The partition is "aws" in commercial Regions, "aws-cn" in China and
# "aws-us-gov" in GovCloud. Reading it keeps the ARNs right in every one.
data "aws_partition" "current" {}

locals {
  name      = "${var.name_prefix}-app"
  partition = data.aws_partition.current.partition

  # The release keys are app/<environment>/app-<version>.zip (modules/release).
  artifacts_read_arn = "arn:${local.partition}:s3:::${var.artifacts_bucket_name}/app/${var.environment}/*"
}

resource "aws_iam_role" "this" {
  name        = local.name
  description = "App instances of ${var.environment}: Session Manager and read access to app/${var.environment}/ in the artifacts bucket."

  # Only the EC2 service may assume the role, on behalf of an instance that
  # has the instance profile below.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowEc2ToAssumeRole"
        Effect    = "Allow"
        Principal = { Service = "ec2.amazonaws.com" }
        Action    = "sts:AssumeRole"
      },
    ]
  })

  # null means no boundary. A CI role that may create roles can require one,
  # so that a role it creates can never have more rights than the boundary.
  permissions_boundary = var.permissions_boundary_arn

  tags = {
    Name = local.name
  }
}

# Lets the SSM Agent on the instance register with Systems Manager and open
# Session Manager sessions (AWS managed policy reference,
# AmazonSSMManagedInstanceCore).
resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Read access to the releases of this environment only, so a dev instance
# cannot read prod releases.
#
# No s3:ListBucket: the instance knows the exact key from its user data.
# Without it, S3 answers a request for a missing key with 403 Access Denied
# instead of 404 Not Found (Amazon S3 API reference, GetObject, "Permissions").
#
# No kms:Decrypt: the bucket encrypts with the AWS managed key aws/s3. The key
# policy of every AWS managed key allows all principals in the account to use
# the key through the service that created it (kms:CallerAccount and
# kms:ViaService; AWS KMS Developer Guide, "AWS KMS condition keys"). The
# permissions boundary of the role (devop2-workload-boundary in bootstrap/)
# allows kms:Decrypt through S3, so it does not cap that grant. The S3
# GetObject reference also mentions kms:Decrypt in identity-based policies,
# so the first real download confirms this; README.md says what to change if
# it fails.
resource "aws_iam_role_policy" "artifacts" {
  name = "read-app-releases"
  role = aws_iam_role.this.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadAppReleasesOfThisEnvironment"
        Effect   = "Allow"
        Action   = "s3:GetObject"
        Resource = local.artifacts_read_arn
      },
    ]
  })
}

resource "aws_iam_instance_profile" "this" {
  name = local.name
  role = aws_iam_role.this.name

  tags = {
    Name = local.name
  }
}

# The two resources below make the lists above exclusive: the role keeps only
# the managed policies and inline policies named here. A policy that someone
# attaches by hand in the console shows up in the next plan as a change of
# these resources, and the next deployment removes it again. Removing these
# resources from the code stops that control but detaches nothing (provider
# documentation, aws_iam_role_policy_attachments_exclusive and
# aws_iam_role_policies_exclusive, v6.75.0).
resource "aws_iam_role_policy_attachments_exclusive" "this" {
  role_name   = aws_iam_role.this.name
  policy_arns = [aws_iam_role_policy_attachment.ssm.policy_arn]
}

resource "aws_iam_role_policies_exclusive" "this" {
  role_name    = aws_iam_role.this.name
  policy_names = [aws_iam_role_policy.artifacts.name]
}
