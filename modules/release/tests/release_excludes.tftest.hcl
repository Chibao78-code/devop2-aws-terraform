# The release leaves out files that exist only in a local working copy, so a
# clean checkout in CI and the engineer's folder give the same version and the
# same zip. The AWS provider is mocked; the archive provider runs for real and
# writes zips into tests/build/ (ignored by Git).
#
#   app_a  package.json, server.js, src/lib.js, test/lib.test.js
#   app_h  the same four files, plus files that the default excludes match:
#          node_modules/left-pad/index.js, .npmrc, .cache/state.json,
#          src/.eslintrc.json, src/.tmp/scratch.js, debug.log, src/logs/app.log
#
# Git cannot hold a .git folder or a .env file in a fixture (Git refuses .git
# path parts, and .gitignore ignores .env), so .npmrc and .cache/ stand for
# them: the same patterns match every name that starts with a dot.

mock_provider "aws" {}

variables {
  environment = "dev"
  bucket_name = "devop2-artifacts-abc123"
  source_dir  = "tests/fixtures/app_a"
  output_dir  = "tests/build"
}

run "baseline_app_a" {
  command = plan

  assert {
    condition = var.excludes == tolist([
      "test/**",
      "node_modules/**",
      "**/.*",
      "**/.*/**",
      "**/*.log",
    ])
    error_message = "The default excludes must be test/**, node_modules/**, **/.*, **/.*/** and **/*.log."
  }
}

run "default_excludes_leave_out_local_files" {
  command = plan

  variables {
    source_dir = "tests/fixtures/app_h"
  }

  assert {
    condition     = output.artifact_files == tolist(["package.json", "server.js", "src/lib.js"])
    error_message = "With the default excludes, app_h must release only package.json, server.js and src/lib.js."
  }

  assert {
    condition     = output.artifact_version == run.baseline_app_a.artifact_version
    error_message = "Excluded files must not change the version: app_h must give the version of app_a."
  }

  assert {
    condition     = output.artifact_sha256 == run.baseline_app_a.artifact_sha256
    error_message = "Excluded files must not reach the zip: app_h must give the zip of app_a byte for byte."
  }
}

# The zip filter is the list of excluded files itself, so the zip and the
# version can never disagree on a file.
run "zip_excludes_are_the_excluded_files" {
  command = plan

  variables {
    source_dir = "tests/fixtures/app_h"
  }

  assert {
    condition = data.archive_file.app.excludes == toset([
      ".cache/state.json",
      ".npmrc",
      "debug.log",
      "node_modules/left-pad/index.js",
      "src/.eslintrc.json",
      "src/.tmp/scratch.js",
      "src/logs/app.log",
      "test/lib.test.js",
    ])
    error_message = "archive_file must exclude exactly the files that match var.excludes."
  }
}

# A custom list replaces the default. With only test/** excluded, every local
# file is released, and both the version and the zip change.
run "custom_excludes_replace_the_default" {
  command = plan

  variables {
    source_dir = "tests/fixtures/app_h"
    excludes   = ["test/**"]
  }

  assert {
    condition = output.artifact_files == tolist([
      ".cache/state.json",
      ".npmrc",
      "debug.log",
      "node_modules/left-pad/index.js",
      "package.json",
      "server.js",
      "src/.eslintrc.json",
      "src/.tmp/scratch.js",
      "src/lib.js",
      "src/logs/app.log",
    ])
    error_message = "With excludes = [\"test/**\"], every file outside test/ must be released."
  }

  assert {
    condition     = output.artifact_version != run.baseline_app_a.artifact_version
    error_message = "Released local files must change the version."
  }

  assert {
    condition     = output.artifact_sha256 != run.baseline_app_a.artifact_sha256
    error_message = "Released local files must reach the zip as well."
  }
}

run "rejects_empty_exclude_pattern" {
  command = plan

  variables {
    excludes = ["test/**", " "]
  }

  expect_failures = [var.excludes]
}

run "rejects_backslash_in_exclude_pattern" {
  command = plan

  variables {
    excludes = ["test\\**"]
  }

  expect_failures = [var.excludes]
}

# Nothing is left to release when the excludes match every file.
run "rejects_source_dir_when_every_file_is_excluded" {
  command = plan

  variables {
    excludes = ["**"]
  }

  expect_failures = [var.source_dir]
}

# app_i: server.js and test/[id].test.js. The excluded file name holds a glob
# character, which the archive provider would read as a pattern.
run "rejects_glob_character_in_an_excluded_path" {
  command = plan

  variables {
    source_dir = "tests/fixtures/app_i"
  }

  expect_failures = [data.archive_file.app]
}
