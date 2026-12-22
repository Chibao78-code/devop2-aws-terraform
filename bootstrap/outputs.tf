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
