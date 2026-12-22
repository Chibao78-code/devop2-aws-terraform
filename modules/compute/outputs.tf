output "asg_name" {
  description = "Name of the Auto Scaling Group, <name_prefix>-app. The scaling policy and the alarms (Task 12) use it."
  value       = aws_autoscaling_group.this.name
}

output "launch_template_id" {
  description = "ID of the launch template."
  value       = aws_launch_template.this.id
}

output "launch_template_latest_version" {
  description = "Latest version number of the launch template, the version that the group uses."
  value       = aws_launch_template.this.latest_version
}

output "instance_type" {
  description = "Instance type, read from the launch template."
  value       = aws_launch_template.this.instance_type
}

output "min_size" {
  description = "Smallest number of instances, read from the group."
  value       = aws_autoscaling_group.this.min_size
}

output "max_size" {
  description = "Largest number of instances, read from the group."
  value       = aws_autoscaling_group.this.max_size
}

output "requests_per_target" {
  description = "Target of the scaling policy in requests per instance per minute, read from the policy."
  value       = aws_autoscaling_policy.this.target_tracking_configuration[0].target_value
}

output "scaling_resource_label" {
  description = "Resource label of the scaling metric, <alb_arn_suffix>/<target_group_arn_suffix>, read from the policy. Root module tests check that it names the load balancer and target group of the environment."
  value       = aws_autoscaling_policy.this.target_tracking_configuration[0].predefined_metric_specification[0].resource_label
}

output "scaling_policy_name" {
  description = "Name of the target tracking policy, <name_prefix>-app-requests-per-target."
  value       = aws_autoscaling_policy.this.name
}

# The outputs below are read from the resources, not from the inputs, so a
# root module test can check what the group and the template really get.
# Tests cannot read resources inside a child module, only its outputs.

output "subnet_ids" {
  description = "Set of subnet IDs of the group, read from the group."
  value       = aws_autoscaling_group.this.vpc_zone_identifier
}

output "target_group_arns" {
  description = "Set of target group ARNs of the group, read from the group. The ARNs contain the account ID; do not paste them unmasked."
  value       = aws_autoscaling_group.this.target_group_arns
}

output "security_group_ids" {
  description = "Set of security group IDs of the instances, read from the network interface of the launch template."
  value       = aws_launch_template.this.network_interfaces[0].security_groups
}

output "instance_profile_name" {
  description = "Instance profile of the instances, read from the launch template."
  value       = aws_launch_template.this.iam_instance_profile[0].name
}

output "image_id" {
  description = "AMI of the instances, read from the launch template."
  value       = aws_launch_template.this.image_id
}

output "instance_tags" {
  description = "Tags that the launch template gives to new instances, read from its instance tag specification."
  value       = one([for t in aws_launch_template.this.tag_specifications : t.tags if t.resource_type == "instance"])
}

output "user_data_script" {
  description = "The boot script, decoded from the user data of the launch template. It holds no secret: the bucket name, the key, the version and the port."
  value       = base64decode(aws_launch_template.this.user_data)
}
