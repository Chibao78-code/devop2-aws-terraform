terraform {
  required_version = "~> 1.17"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }

  # The first apply keeps state on this machine, because the state bucket does
  # not exist yet. After that apply, uncomment this block, write the
  # state_bucket_name output into backend.hcl next to this file (backend.hcl
  # is ignored by Git):
  #   bucket = "<state bucket>"
  # and run: terraform init -migrate-state -backend-config=backend.hcl
  # The bucket name is not in the code (partial backend configuration).
  # See docs/runbook.md, "Bootstrap and state migration".
  #
  # No encrypt and no kms_key_id: the state bucket encrypts every new object
  # with SSE-KMS, the AWS managed key aws/s3 and S3 Bucket Keys by default
  # (modules/secure-bucket). With encrypt = true and no kms_key_id,
  # Terraform sends x-amz-server-side-encryption: AES256 with the state and
  # lock objects, which overrides that default with SSE-S3 (Terraform 1.17
  # source, internal/backend/remote-state/s3/client.go, put() and
  # lockWithFile()).
  #
  # backend "s3" {
  #   key          = "bootstrap/terraform.tfstate"
  #   region       = "ap-southeast-1"
  #   use_lockfile = true
  # }
}
