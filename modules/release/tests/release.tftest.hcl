# The AWS provider is mocked, so no credentials are needed and nothing is
# uploaded. The archive provider runs for real: every run writes a zip into
# tests/build/ under this module (ignored by Git through build/ in
# .gitignore).
#
# The fixtures in tests/fixtures/ are three small source folders:
#   app_a  server.js, package.json, src/lib.js, test/lib.test.js
#   app_b  the same files as app_a outside test/; other files in test/
#   app_c  app_a with one byte changed in src/lib.js

mock_provider "aws" {
  # etag is optional and computed. The mock sets a fixed value, so a run under
  # command = apply can tell "not configured" (the mock value) from a value
  # that the module would set.
  mock_resource "aws_s3_object" {
    defaults = {
      etag = "mock-etag-not-configured"
    }
  }
}

variables {
  environment = "dev"
  bucket_name = "devop2-artifacts-abc123"
  source_dir  = "tests/fixtures/app_a"
  output_dir  = "tests/build"
}

run "artifact_key_and_object" {
  command = plan

  assert {
    condition     = can(regex("^app/dev/app-[0-9a-f]{12}\\.zip$", output.artifact_key))
    error_message = "artifact_key must be app/dev/app-<12 hex characters>.zip."
  }

  assert {
    condition     = can(regex("^[0-9a-f]{12}$", output.artifact_version))
    error_message = "artifact_version must be 12 lowercase hex characters."
  }

  assert {
    condition     = output.artifact_key == "app/dev/app-${output.artifact_version}.zip"
    error_message = "artifact_key must contain artifact_version."
  }

  assert {
    condition     = aws_s3_object.app.key == output.artifact_key
    error_message = "The S3 object must use artifact_key as its key."
  }

  assert {
    condition     = aws_s3_object.app.bucket == "devop2-artifacts-abc123" && output.artifact_bucket == "devop2-artifacts-abc123"
    error_message = "The S3 object must go to the bucket_name input."
  }

  assert {
    condition     = aws_s3_object.app.source == data.archive_file.app.output_path
    error_message = "The S3 object must upload the zip that archive_file wrote."
  }

  assert {
    condition     = data.archive_file.app.output_path == "tests/build/app-${output.artifact_version}.zip"
    error_message = "The zip must be written to <output_dir>/app-<version>.zip."
  }

  assert {
    condition     = data.archive_file.app.type == "zip" && data.archive_file.app.output_file_mode == "0644"
    error_message = "The archive must be a zip with output_file_mode 0644, so the file modes do not depend on the machine."
  }

  assert {
    condition     = aws_s3_object.app.content_type == "application/zip"
    error_message = "The S3 object must have the content type application/zip."
  }
}

# The version is the first 12 characters of a SHA-256 over the sorted
# "<path>:<filesha256>" lines of the files outside test/. This run computes
# the expected value from the fixture itself, so a change to the formula, the
# file list or the sort order fails here.
run "version_formula" {
  command = plan

  assert {
    condition = output.artifact_version == substr(sha256(join("\n", [
      "package.json:${filesha256("tests/fixtures/app_a/package.json")}",
      "server.js:${filesha256("tests/fixtures/app_a/server.js")}",
      "src/lib.js:${filesha256("tests/fixtures/app_a/src/lib.js")}",
    ])), 0, 12)
    error_message = "artifact_version must be the first 12 characters of the SHA-256 over the sorted <path>:<filesha256> lines of the files outside test/."
  }

  assert {
    condition     = output.artifact_files == tolist(["package.json", "server.js", "src/lib.js"])
    error_message = "The release must contain exactly the files outside test/, sorted by path."
  }
}

# Same files, read again in a second plan: the zip must be byte for byte the
# same. The archive provider sets every modification time to zero and
# output_file_mode sets every mode, so neither the clock nor the checkout
# changes the zip.
run "zip_is_stable_across_plans" {
  command = plan

  assert {
    condition     = output.artifact_sha256 == run.artifact_key_and_object.artifact_sha256
    error_message = "A second plan of the same files must give the same zip (same SHA-256)."
  }
}

# app_b differs from app_a only in test/. Same version, and the same zip, which
# also proves that the zip has no entry under test/.
run "test_folder_changes_nothing" {
  command = plan

  variables {
    source_dir = "tests/fixtures/app_b"
  }

  assert {
    condition     = output.artifact_version == run.artifact_key_and_object.artifact_version
    error_message = "Files under test/ must not change the version."
  }

  assert {
    condition     = output.artifact_sha256 == run.artifact_key_and_object.artifact_sha256
    error_message = "Files under test/ must not reach the zip."
  }
}

run "one_byte_changes_the_version" {
  command = plan

  variables {
    source_dir = "tests/fixtures/app_c"
  }

  assert {
    condition     = output.artifact_version != run.artifact_key_and_object.artifact_version
    error_message = "A change of one byte outside test/ must give a new version."
  }

  assert {
    condition     = output.artifact_key != run.artifact_key_and_object.artifact_key
    error_message = "A new version must give a new artifact key, so Task 10 sees a change."
  }
}

run "prod_key" {
  command = plan

  variables {
    environment = "prod"
  }

  assert {
    condition     = output.artifact_key == "app/prod/app-${run.artifact_key_and_object.artifact_version}.zip"
    error_message = "With environment = prod the key must be app/prod/app-<version>.zip, with the same version."
  }
}

# etag does not work with SSE-KMS, and source_hash is not needed because the
# key changes with the content. Under apply the mock fills computed values,
# so the mock etag shows that the module does not set one.
run "no_etag_and_no_source_hash" {
  command = apply

  assert {
    condition     = aws_s3_object.app.etag == "mock-etag-not-configured"
    error_message = "The S3 object must not set etag (it does not work with SSE-KMS)."
  }

  assert {
    condition     = aws_s3_object.app.source_hash == null
    error_message = "The S3 object must not set source_hash; the key already changes with the content."
  }
}

run "rejects_unknown_environment" {
  command = plan

  variables {
    environment = "staging"
  }

  expect_failures = [var.environment]
}

run "rejects_invalid_bucket_name" {
  command = plan

  variables {
    bucket_name = "Devop2_Artifacts"
  }

  expect_failures = [var.bucket_name]
}

run "rejects_source_dir_without_files" {
  command = plan

  variables {
    source_dir = "tests/fixtures/does_not_exist"
  }

  expect_failures = [var.source_dir]
}

run "rejects_empty_output_dir" {
  command = plan

  variables {
    output_dir = ""
  }

  expect_failures = [var.output_dir]
}
