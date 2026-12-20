provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project     = "devop2"
      Environment = var.environment
      Owner       = var.owner
      ManagedBy   = "terraform"
      Repository  = var.repository_url
    }
  }
}
