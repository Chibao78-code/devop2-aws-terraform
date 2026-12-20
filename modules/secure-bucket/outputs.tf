output "id" {
  description = "Name of the bucket, which is also its ID."
  # The configured name equals the ID that AWS returns, and it stays known in
  # mocked tests, where computed attributes are random strings.
  value = aws_s3_bucket.this.bucket
}

output "arn" {
  description = "ARN of the bucket."
  value       = aws_s3_bucket.this.arn
}
