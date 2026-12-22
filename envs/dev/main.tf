# Environment root: it only calls modules, plus a data source that reads what
# bootstrap/ publishes. Every difference between environments lives in
# terraform.tfvars, so prod can reuse these files as is.

locals {
  # Resource names follow devop2-<env>-<component>, for example devop2-dev-vpc.
  name_prefix = "devop2-${var.environment}"
}

module "network" {
  source = "../../modules/network"

  name_prefix          = local.name_prefix
  vpc_cidr             = var.vpc_cidr
  azs                  = var.azs
  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs
  single_nat_gateway   = var.single_nat_gateway
}

module "security" {
  source = "../../modules/security"

  name_prefix = local.name_prefix
  vpc_id      = module.network.vpc_id
  app_port    = var.app_port
}

module "alb" {
  source = "../../modules/alb"

  name_prefix         = local.name_prefix
  vpc_id              = module.network.vpc_id
  subnet_ids          = module.network.public_subnet_ids
  security_group_id   = module.security.alb_sg_id
  app_port            = var.app_port
  deletion_protection = var.alb_deletion_protection
}

# The artifacts bucket is created by bootstrap/, which writes its name into
# this parameter, so the bucket name never goes into terraform.tfvars.
# insecure_value keeps the name readable in the plan; value is always marked
# sensitive.
data "aws_ssm_parameter" "artifacts_bucket" {
  name = "/devop2/artifacts-bucket-name"
}

module "release" {
  source = "../../modules/release"

  environment = var.environment
  bucket_name = data.aws_ssm_parameter.artifacts_bucket.insecure_value
  source_dir  = "${path.root}/../../app"
  output_dir  = "${path.root}/build"
}

# Instance role of the app: Session Manager and read access to the releases of
# this environment only. The launch template uses the instance profile
# (Task 9).
module "app_iam" {
  source = "../../modules/app-iam"

  name_prefix           = local.name_prefix
  environment           = var.environment
  artifacts_bucket_name = data.aws_ssm_parameter.artifacts_bucket.insecure_value
}
