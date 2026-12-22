# QA edge cases for the Task 7 review (docs/qa/review-task-07.md, section 5).
# The AWS provider is mocked; the archive provider runs for real and writes
# zips into tests/build/ (ignored by Git).
#
# The version (from fileset) and the zip (from archive_file excludes) must
# agree on every file. If they disagreed on a file, a change to that file
# would change the zip but not the version, and therefore not the key: the
# bucket would keep the old object under the same key. These runs check that
# both agree on a dotfile and on a nested test/ folder.
#
# Since the fix of finding R7-02 the default excludes leave out every name
# that starts with a dot, so .hidden is no longer released. A nested test/
# folder is still app code and is released; only the top-level test/ is left
# out.
#
#   app_d  server.js, .hidden, src/test/keep.js, test/a.test.js
#   app_e  app_d without .hidden and without test/
#   app_f  app_d without src/test/keep.js and without test/
#   app_g  only test/only.test.js

mock_provider "aws" {}

variables {
  environment = "dev"
  bucket_name = "devop2-artifacts-abc123"
  source_dir  = "tests/fixtures/app_d"
  output_dir  = "tests/build"
}

run "dotfile_left_out_and_nested_test_folder_released" {
  command = plan

  assert {
    condition     = output.artifact_files == tolist(["server.js", "src/test/keep.js"])
    error_message = "The release must leave out dotfiles and the top-level test/ folder, and keep a nested test/ folder."
  }
}

run "dotfile_changes_neither_version_nor_zip" {
  command = plan

  variables {
    source_dir = "tests/fixtures/app_e"
  }

  assert {
    condition     = output.artifact_version == run.dotfile_left_out_and_nested_test_folder_released.artifact_version
    error_message = "A dotfile must not change the version."
  }

  assert {
    condition     = output.artifact_sha256 == run.dotfile_left_out_and_nested_test_folder_released.artifact_sha256
    error_message = "A dotfile must not reach the zip either, or the version and the zip disagree."
  }
}

run "nested_test_folder_reaches_version_and_zip" {
  command = plan

  variables {
    source_dir = "tests/fixtures/app_f"
  }

  assert {
    condition     = output.artifact_version != run.dotfile_left_out_and_nested_test_folder_released.artifact_version
    error_message = "src/test/ is app code and must change the version."
  }

  assert {
    condition     = output.artifact_sha256 != run.dotfile_left_out_and_nested_test_folder_released.artifact_sha256
    error_message = "src/test/ must reach the zip as well, or the version and the zip disagree."
  }
}

# A folder that holds only test/ has nothing to release.
run "rejects_source_dir_with_only_tests" {
  command = plan

  variables {
    source_dir = "tests/fixtures/app_g"
  }

  expect_failures = [var.source_dir]
}

# Paths are part of the version: the same content under another environment
# keeps the version, and the key differs only in the prefix.
run "prod_and_dev_share_the_version_of_app_d" {
  command = plan

  variables {
    environment = "prod"
  }

  assert {
    condition     = output.artifact_key == "app/prod/app-${run.dotfile_left_out_and_nested_test_folder_released.artifact_version}.zip"
    error_message = "prod must get the same version as dev for the same files."
  }
}
