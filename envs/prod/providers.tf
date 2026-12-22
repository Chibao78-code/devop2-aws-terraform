provider "aws" {
  region = var.region

  # local.tags is defined in main.tf. The compute module gets the same map
  # for the instances and volumes of the Auto Scaling Group.
  default_tags {
    tags = local.tags
  }
}
