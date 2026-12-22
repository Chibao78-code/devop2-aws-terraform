output "alb_sg_id" {
  description = "ID of the load balancer security group. The load balancer uses it (Task 6)."
  value       = aws_security_group.alb.id
}

# The group ID is known as soon as the group exists, before its rules. A new
# group without rules allows no traffic in or out (Terraform removes the
# default egress rule), so an instance that boots in it before the rules
# exist cannot download its release, and the load balancer cannot reach it.
# depends_on makes every user of this output wait for the rules.
output "app_sg_id" {
  description = "ID of the app security group. The launch template uses it (Task 9). Available only after the ingress rule from the load balancer and the HTTPS egress rule exist."
  value       = aws_security_group.app.id

  depends_on = [
    aws_vpc_security_group_ingress_rule.app_from_alb,
    aws_vpc_security_group_egress_rule.app_https,
  ]
}

output "app_port" {
  description = "TCP port that the app security group accepts from the load balancer, read from the rule. Root module tests read this output to check which port reaches the module."
  value       = aws_vpc_security_group_ingress_rule.app_from_alb.from_port
}

output "vpc_id" {
  description = "ID of the VPC that holds the security groups, read from the load balancer group. Root module tests read this output to check that the groups land in the VPC of the environment."
  value       = aws_security_group.alb.vpc_id
}
