output "state_bucket_name" {
  description = "Name of the S3 bucket that stores Terraform state. Use it in every backend \"s3\" block."
  value       = module.state_bucket.id
}

output "artifacts_bucket_name" {
  description = "Name of the S3 bucket that stores the app release zips. The environments read it from the SSM parameter /devop2/artifacts-bucket-name."
  value       = module.artifacts_bucket.id
}
