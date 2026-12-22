# Environment root: it only calls modules. Every difference between
# environments lives in terraform.tfvars, so prod can reuse these files as is.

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
