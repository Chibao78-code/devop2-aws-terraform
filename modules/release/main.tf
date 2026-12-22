# A versioned release of the app: a zip of the app files, uploaded to the
# artifacts bucket under a key that contains a hash of their content.
#
# The version is computed from the files, not from the zip, so it is the same
# on every machine and never depends on how the zip is built. .gitattributes
# checks every text file out with LF line endings, so Windows and Linux read
# the same bytes.

locals {
  # Every file under source_dir except the test/ folder, as paths relative to
  # source_dir with forward slashes, sorted.
  files = sort([for f in fileset(var.source_dir, "**") : f if !startswith(f, "test/")])

  # One "<path>:<sha256 of the content>" line per file. The path is part of
  # the hash, so renaming or moving a file also gives a new version.
  version = substr(sha256(join("\n", [for f in local.files : "${f}:${filesha256("${var.source_dir}/${f}")}"])), 0, 12)

  artifact_key = "app/${var.environment}/app-${local.version}.zip"
}

# The data source writes the zip during the plan. The archive provider sets
# every modification time in the zip to zero, and output_file_mode sets every
# file mode, so the same files give the same zip byte for byte
# (terraform-provider-archive v2.8.1, internal/provider/zip_archiver.go).
data "archive_file" "app" {
  type             = "zip"
  source_dir       = var.source_dir
  excludes         = ["test/**"]
  output_file_mode = "0644"
  output_path      = "${var.output_dir}/app-${local.version}.zip"
}

resource "aws_s3_object" "app" {
  # The bucket encrypts every object with SSE-KMS and the AWS managed key
  # aws/s3 (modules/secure-bucket). Checkov 3.4.15 reports no check on this
  # resource, so no skip is needed (CKV_AWS_186 was expected, but does not
  # fire on aws_s3_object; checked 2026-12-22 by removing the skip).
  bucket       = var.bucket_name
  key          = local.artifact_key
  source       = data.archive_file.app.output_path
  content_type = "application/zip"

  # No etag and no source_hash. etag does not work with SSE-KMS (provider
  # documentation of aws_s3_object, v6.75.0), and the key already changes
  # whenever the content changes, so a new release is always a new object.

  lifecycle {
    # A new key replaces the object. The new object is uploaded before the old
    # one is removed, so the key that running instances use stays readable
    # until the new launch template version takes over (decision D-15).
    create_before_destroy = true
  }
}
