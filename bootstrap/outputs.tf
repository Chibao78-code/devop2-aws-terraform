output "state_bucket_name" {
  description = "Name of the S3 bucket that stores Terraform state. Use it in every backend \"s3\" block."
  value       = module.state_bucket.id
}

output "artifacts_bucket_name" {
  description = "Name of the S3 bucket that stores the app release zips. The environments read it from the SSM parameter /devop2/artifacts-bucket-name."
  value       = module.artifacts_bucket.id
}

output "alerts_topic_name" {
  description = "Name of the SNS topic for CloudWatch alarm notifications. The environments find the topic by this name, because its ARN contains the account ID."
  value       = aws_sns_topic.alerts.name
}

# The two ARNs below contain the 12-digit account ID. They are marked
# sensitive so that they stay out of the plan and the deployment output;
# terraform output -raw <name> still prints them.
output "github_oidc_provider_arn" {
  description = "ARN of the IAM OIDC provider for GitHub Actions. Contains the account ID: mask it before you paste it anywhere."
  value       = aws_iam_openid_connect_provider.github.arn
  sensitive   = true
}

output "ci_plan_role_arn" {
  description = "ARN of the role devop2-ci-plan. Contains the account ID. Store it only in the GitHub repository variable AWS_PLAN_ROLE_ARN; never paste it unmasked into a file, the evidence or a chat."
  value       = aws_iam_role.ci_plan.arn
  sensitive   = true
}
