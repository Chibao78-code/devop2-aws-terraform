output "state_bucket_name" {
  description = "Name of the S3 bucket that stores Terraform state. Write it into backend.hcl in bootstrap/, envs/dev and envs/prod, and into the GitHub repository variable TF_STATE_BUCKET."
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
  description = "ARN of the role devop2-ci-plan. Contains the account ID. Store it only in the GitHub repository secret AWS_PLAN_ROLE_ARN; never paste it unmasked into a file, the evidence or a chat."
  value       = aws_iam_role.ci_plan.arn
  sensitive   = true
}

output "ci_apply_dev_role_arn" {
  description = "ARN of the role devop2-ci-apply-dev. Contains the account ID. Store it only in the GitHub repository secret AWS_APPLY_DEV_ROLE_ARN."
  value       = aws_iam_role.ci_apply["dev"].arn
  sensitive   = true
}

output "ci_apply_prod_role_arn" {
  description = "ARN of the role devop2-ci-apply-prod. Contains the account ID. Store it only in the GitHub repository secret AWS_APPLY_PROD_ROLE_ARN."
  value       = aws_iam_role.ci_apply["prod"].arn
  sensitive   = true
}

output "workload_boundary_policy_name" {
  description = "Name of the permissions boundary for the roles that CI deployments create. envs/dev and envs/prod find the policy by this name."
  value       = aws_iam_policy.workload_boundary.name
}

output "workload_boundary_policy_arn" {
  description = "ARN of the permissions boundary devop2-workload-boundary. Contains the account ID: mask it before you paste it anywhere."
  value       = aws_iam_policy.workload_boundary.arn
  sensitive   = true
}
