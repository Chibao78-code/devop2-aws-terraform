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
  # not exist yet. After that apply, uncomment this block, set bucket to the
  # state_bucket_name output, and run: terraform init -migrate-state
  # See docs/runbook.md, "Bootstrap and state migration".
  #
  # backend "s3" {
  #   bucket       = "REPLACE-WITH-STATE-BUCKET-NAME"
  #   key          = "bootstrap/terraform.tfstate"
  #   region       = "ap-southeast-1"
  #   use_lockfile = true
  #   encrypt      = true
  # }
}
