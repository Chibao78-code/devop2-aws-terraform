terraform {
  required_version = "~> 1.17"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  backend "s3" {
    # The state bucket is created by bootstrap/. Replace the placeholder with:
    #   terraform -chdir=../../bootstrap output -raw state_bucket_name
    bucket       = "REPLACE-WITH-STATE-BUCKET-NAME"
    key          = "dev/terraform.tfstate"
    region       = "ap-southeast-1"
    use_lockfile = true
    encrypt      = true
  }
}
