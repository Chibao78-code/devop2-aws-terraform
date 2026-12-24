terraform {
  required_version = "~> 1.17"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }

  # Partial backend configuration: the bucket name is not in the code. The
  # state bucket is created by bootstrap/. Put its name in backend.hcl next to
  # this file (backend.hcl is ignored by Git):
  #   bucket = "<state bucket>"
  # and run: terraform init -backend-config=backend.hcl
  # CI passes the bucket with -backend-config="bucket=..." instead.
  # See docs/runbook.md, "Backend configuration file".
  #
  # No encrypt and no kms_key_id: the state bucket encrypts every new object
  # with SSE-KMS, the AWS managed key aws/s3 and S3 Bucket Keys by default
  # (modules/secure-bucket). With encrypt = true and no kms_key_id,
  # Terraform sends x-amz-server-side-encryption: AES256 with the state and
  # lock objects, which overrides that default with SSE-S3 (Terraform 1.17
  # source, internal/backend/remote-state/s3/client.go, put() and
  # lockWithFile()).
  backend "s3" {
    key          = "prod/terraform.tfstate"
    region       = "ap-southeast-1"
    use_lockfile = true
  }
}
