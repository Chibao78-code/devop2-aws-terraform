output "state_bucket_name" {
  description = "Name of the S3 bucket that stores Terraform state. Use it in every backend \"s3\" block."
  value       = module.state_bucket.id
}
