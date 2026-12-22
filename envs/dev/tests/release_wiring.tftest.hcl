# Checks that the dev root packages the real app/ folder and uploads it to the
# bucket named in the SSM parameter that bootstrap/ creates.
# The AWS provider is mocked and override_data replaces the parameter, so no
# credentials are needed. The archive provider runs for real and writes the
# zip into envs/dev/build/ (ignored by Git).

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-1"
    }
  }

  # The app-iam module builds ARNs from the partition, and the provider
  # rejects a policy ARN with a random partition.
  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }
}

override_data {
  target = data.aws_ssm_parameter.artifacts_bucket
  values = {
    name           = "/devop2/artifacts-bucket-name"
    type           = "String"
    insecure_value = "devop2-artifacts-abc123"
  }
}

run "dev_release" {
  command = plan

  assert {
    condition     = data.aws_ssm_parameter.artifacts_bucket.name == "/devop2/artifacts-bucket-name"
    error_message = "The dev root must read the parameter /devop2/artifacts-bucket-name that bootstrap/ creates."
  }

  assert {
    condition     = module.release.artifact_bucket == "devop2-artifacts-abc123"
    error_message = "The release must go to the bucket named in the SSM parameter."
  }

  assert {
    condition     = startswith(output.artifact_key, "app/dev/app-") && can(regex("^app/dev/app-[0-9a-f]{12}\\.zip$", output.artifact_key))
    error_message = "The artifact_key output must be app/dev/app-<12 hex characters>.zip."
  }

  assert {
    condition     = output.app_version == module.release.artifact_version && output.artifact_key == module.release.artifact_key
    error_message = "The root must output the version and the key of the release module."
  }

  # The root must pass the real app folder: these files exist only there.
  assert {
    condition = alltrue([
      for f in ["package.json", "server.js", "src/server.js", "src/imds.js"] :
      contains(module.release.artifact_files, f)
    ])
    error_message = "The release must package the app/ folder of the repository."
  }

  assert {
    condition     = length([for f in module.release.artifact_files : f if startswith(f, "test/")]) == 0
    error_message = "The release must not contain the app tests."
  }
}

# dev uses environment = "dev", so the run above cannot tell a passed value
# from a hard-coded one.
run "root_passes_environment_to_release_module" {
  command = plan

  variables {
    environment = "prod"
  }

  assert {
    condition     = startswith(output.artifact_key, "app/prod/app-")
    error_message = "The dev root must pass var.environment to the release module."
  }
}
