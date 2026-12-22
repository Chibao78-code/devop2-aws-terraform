output "artifact_version" {
  description = "Release version: the first 12 characters of a SHA-256 over the content of the released app files (those that match none of var.excludes). The same files give the same version on every machine."
  value       = local.version
}

output "artifact_key" {
  description = "S3 key of the release zip, app/<environment>/app-<version>.zip. The instances download this key at boot (Task 9); a new key means a new release (Task 10)."
  value       = aws_s3_object.app.key
}

output "artifact_bucket" {
  description = "Bucket of the release zip, read from the S3 object."
  value       = aws_s3_object.app.bucket
}

output "artifact_files" {
  description = "Paths of the files in the release, relative to source_dir and sorted. The same list is hashed into the version and packed into the zip."
  value       = local.files
}

output "artifact_sha256" {
  description = "SHA-256 of the zip file, in hex. Used by the tests to show that the zip is the same across plans; the version does not depend on it."
  value       = data.archive_file.app.output_sha256
}
