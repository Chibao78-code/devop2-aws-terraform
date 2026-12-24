# Environment root: it only calls modules, plus data sources that read what
# bootstrap/ and AWS publish (SSM parameters, the alert topic and the
# permissions boundary). envs/dev and envs/prod use these same files: every
# difference between the environments lives in terraform.tfvars, plus the
# backend key in terraform.tf. scripts/check.ps1 fails when the top-level .tf
# files of the two folders differ.

locals {
  # Resource names follow devop2-<env>-<component>, for example devop2-dev-vpc
  # in dev and devop2-prod-vpc in prod.
  name_prefix = "devop2-${var.environment}"

  # The project tags (docs/conventions.md, "Tags"). providers.tf uses them as
  # default_tags, and the compute module gets the same map, because
  # default_tags do not reach the instances and volumes that an Auto Scaling
  # Group launches.
  tags = {
    Project     = "devop2"
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "terraform"
    Repository  = var.repository_url
  }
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
# this environment only. The launch template uses the instance profile.
#
# The permissions boundary is created by bootstrap/. The deployment roles of
# CI may create devop2-<env>-* roles only with this boundary, so the role
# must carry it. Its ARN contains the account ID, so it is found by name.
data "aws_iam_policy" "workload_boundary" {
  name = "devop2-workload-boundary"
}

module "app_iam" {
  source = "../../modules/app-iam"

  name_prefix              = local.name_prefix
  environment              = var.environment
  artifacts_bucket_name    = data.aws_ssm_parameter.artifacts_bucket.insecure_value
  permissions_boundary_arn = data.aws_iam_policy.workload_boundary.arn
}

# Latest Amazon Linux 2023 AMI for x86_64 (t3 instances), from the public
# parameter that AWS updates with every release (AL2023 User Guide, "AL2023
# on Amazon EC2"). A newer AMI shows up in the plan as a new image_id and a
# new launch template version (ADR 0004). insecure_value keeps the ID
# readable in the plan; the ID is not a secret.
data "aws_ssm_parameter" "ami" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

module "compute" {
  source = "../../modules/compute"

  name_prefix           = local.name_prefix
  ami_id                = data.aws_ssm_parameter.ami.insecure_value
  instance_type         = var.instance_type
  instance_profile_name = module.app_iam.instance_profile_name
  app_sg_id             = module.security.app_sg_id
  private_subnet_ids    = module.network.private_subnet_ids
  target_group_arn      = module.alb.target_group_arn
  min_size              = var.asg_min_size
  max_size              = var.asg_max_size
  # The scaling metric counts the requests of this load balancer and this
  # target group per instance.
  alb_arn_suffix          = module.alb.alb_arn_suffix
  target_group_arn_suffix = module.alb.target_group_arn_suffix
  requests_per_target     = var.requests_per_target
  artifacts_bucket_name   = module.release.artifact_bucket
  artifact_key            = module.release.artifact_key
  app_version             = module.release.artifact_version
  app_port                = var.app_port
  tags                    = local.tags
}

# The alert topic is created by bootstrap/, with its KMS key and the email
# subscription. Its ARN contains the account ID, so it is found by name and
# never written into terraform.tfvars.
data "aws_sns_topic" "alerts" {
  name = "devop2-alerts"
}

# Four alarms on the load balancer, the target group and the instances. Each
# one emails the team through the topic on ALARM and again on OK. The site
# needs at least asg_min_size healthy targets; fewer starts the
# low-healthy-hosts alarm.
module "monitoring" {
  source = "../../modules/monitoring"

  name_prefix             = local.name_prefix
  alarm_topic_arn         = data.aws_sns_topic.alerts.arn
  alb_arn_suffix          = module.alb.alb_arn_suffix
  target_group_arn_suffix = module.alb.target_group_arn_suffix
  asg_name                = module.compute.asg_name
  min_healthy_hosts       = var.asg_min_size
}
