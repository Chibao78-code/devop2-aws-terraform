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
  # backend "s3" {
  #   key          = "bootstrap/terraform.tfstate"
  #   region       = "ap-southeast-1"
  #   use_lockfile = true
  #   encrypt      = true
  # }
}
