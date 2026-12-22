output "role_name" {
  description = "Name of the IAM role of the app instances, <name_prefix>-app."
  value       = aws_iam_role.this.name
}

output "role_arn" {
  description = "ARN of the IAM role of the app instances. It contains the account ID, so do not commit or print it unmasked."
  value       = aws_iam_role.this.arn
}

# The instance profile can exist before the role has its policies. An
# instance that boots with it then has no right to download its release or to
# register with Systems Manager, and its boot script fails. depends_on makes
# every user of this output wait for the policies.
output "instance_profile_name" {
  description = "Name of the instance profile that holds the role, <name_prefix>-app. The launch template refers to it (Task 9). Available only after the role has its managed and inline policies."
  value       = aws_iam_instance_profile.this.name

  depends_on = [
    aws_iam_role_policy_attachment.ssm,
    aws_iam_role_policy.artifacts,
    aws_iam_role_policy_attachments_exclusive.this,
    aws_iam_role_policies_exclusive.this,
  ]
}

output "instance_profile_arn" {
  description = "ARN of the instance profile. It contains the account ID, so do not commit or print it unmasked."
  value       = aws_iam_instance_profile.this.arn
}

output "artifacts_read_arn" {
  description = "Resource of the only statement of the inline policy: arn:<partition>:s3:::<bucket>/app/<environment>/*. Root module tests read it to check which bucket and prefix reach the module."
  value       = local.artifacts_read_arn
}

# Read from the role, not from the input, so a root test sees the boundary
# that the role really gets. A root test can read only module outputs.
output "permissions_boundary_arn" {
  description = "ARN of the permissions boundary of the role, or null when it has none. It contains the account ID, so do not commit or print it unmasked."
  value       = aws_iam_role.this.permissions_boundary
}
