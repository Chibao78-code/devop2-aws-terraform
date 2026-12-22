output "alb_sg_id" {
  description = "ID of the load balancer security group. The load balancer uses it (Task 6)."
  value       = aws_security_group.alb.id
}

output "app_sg_id" {
  description = "ID of the app security group. The launch template uses it (Task 9)."
  value       = aws_security_group.app.id
}

output "app_port" {
  description = "TCP port that the app security group accepts from the load balancer, read from the rule. Root module tests read this output to check which port reaches the module."
  value       = aws_vpc_security_group_ingress_rule.app_from_alb.from_port
}
