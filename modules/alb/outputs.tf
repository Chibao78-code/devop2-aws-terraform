output "alb_arn" {
  description = "ARN of the load balancer. It contains the account ID; do not paste it unmasked."
  value       = aws_lb.this.arn
}

output "alb_arn_suffix" {
  description = "ARN suffix of the load balancer (app/<name>/<id>), the LoadBalancer dimension of its CloudWatch metrics. The scaling policy (Task 10) and the alarms (Task 12) use it."
  value       = aws_lb.this.arn_suffix
}

output "alb_dns_name" {
  description = "Public DNS name of the load balancer. Customers reach the site at http://<alb_dns_name>/."
  value       = aws_lb.this.dns_name
}

output "alb_zone_id" {
  description = "Canonical hosted zone ID of the load balancer, for a Route 53 alias record (Task 17)."
  value       = aws_lb.this.zone_id
}

output "target_group_arn" {
  description = "ARN of the app target group. The Auto Scaling Group (Task 9) registers its instances here."
  value       = aws_lb_target_group.app.arn
}

output "target_group_arn_suffix" {
  description = "ARN suffix of the app target group (targetgroup/<name>/<id>), the TargetGroup dimension of its CloudWatch metrics (Tasks 10 and 12)."
  value       = aws_lb_target_group.app.arn_suffix
}

# The outputs below are read from the resources, not from the inputs, so a
# root module test can check what the load balancer really gets. Tests cannot
# read resources inside a child module, only its outputs.

output "deletion_protection" {
  description = "Whether deletion protection is on, read from the load balancer. Root module tests check it for dev (off) and prod (on)."
  value       = aws_lb.this.enable_deletion_protection
}

output "subnet_ids" {
  description = "Set of subnet IDs that the load balancer uses, read from the load balancer."
  value       = aws_lb.this.subnets
}

output "security_group_ids" {
  description = "Set of security group IDs of the load balancer, read from the load balancer."
  value       = aws_lb.this.security_groups
}

output "app_port" {
  description = "Port of the target group, read from the target group. Root module tests check that it matches the port of the security group rules."
  value       = aws_lb_target_group.app.port
}

output "vpc_id" {
  description = "VPC of the target group, read from the target group. Root module tests check that it is the VPC of the environment."
  value       = aws_lb_target_group.app.vpc_id
}
