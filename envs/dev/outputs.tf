output "vpc_id" {
  description = "ID of the VPC."
  value       = module.network.vpc_id
}

output "vpc_cidr" {
  description = "IPv4 CIDR block of the VPC."
  value       = module.network.vpc_cidr
}

output "public_subnet_ids" {
  description = "IDs of the public subnets, in the order of var.azs."
  value       = module.network.public_subnet_ids
}

output "private_subnet_ids" {
  description = "IDs of the private subnets, in the order of var.azs."
  value       = module.network.private_subnet_ids
}

output "private_route_table_ids" {
  description = "IDs of the private route tables, one per Availability Zone, in the order of var.azs."
  value       = module.network.private_route_table_ids
}

output "nat_gateway_ids" {
  description = "IDs of the NAT gateways: one when var.single_nat_gateway is true, otherwise one per Availability Zone."
  value       = module.network.nat_gateway_ids
}

output "s3_endpoint_id" {
  description = "ID of the S3 gateway endpoint attached to the private route tables."
  value       = module.network.s3_endpoint_id
}

output "alb_sg_id" {
  description = "ID of the load balancer security group."
  value       = module.security.alb_sg_id
}

output "app_sg_id" {
  description = "ID of the app security group."
  value       = module.security.app_sg_id
}

output "alb_dns_name" {
  description = "Public DNS name of the load balancer. The site is at http://<alb_dns_name>/."
  value       = module.alb.alb_dns_name
}

output "app_version" {
  description = "Version of the app release: the first 12 characters of a SHA-256 over the released app files (everything in app/ except tests, dependencies, dotfiles and logs)."
  value       = module.release.artifact_version
}

output "artifact_key" {
  description = "S3 key of the app release zip in the artifacts bucket, app/<env>/app-<version>.zip."
  value       = module.release.artifact_key
}

output "app_role_name" {
  description = "Name of the IAM role of the app instances, devop2-<env>-app. The ARN is not an output because it contains the account ID."
  value       = module.app_iam.role_name
}

output "app_instance_profile_name" {
  description = "Name of the instance profile of the app instances, devop2-<env>-app."
  value       = module.app_iam.instance_profile_name
}

output "asg_name" {
  description = "Name of the Auto Scaling Group of the app instances, devop2-<env>-app."
  value       = module.compute.asg_name
}

output "alarm_names" {
  description = "Names of the four CloudWatch alarms, keyed by low_healthy_hosts, target_5xx, elb_5xx and cpu_high. They notify the SNS topic devop2-alerts."
  value       = module.monitoring.alarm_names
}
