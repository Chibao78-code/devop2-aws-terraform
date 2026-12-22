# release

Packages the app as a zip and uploads it to the artifacts bucket, under a key that contains a version computed from the content of the app files. Every instance of an environment downloads that key at boot (Task 9). A code change gives a new version, a new key, new user data and an instance refresh (Task 10). The same files always give the same version, so a plan without code changes shows no change.

| Resource | Setting | Why |
|---|---|---|
| `local.files` | Every file under `source_dir` except `test/`, sorted, from `fileset()` | The tests stay in the repository and out of the release |
| `local.version` | First 12 characters of `sha256()` over one `<path>:<filesha256(file)>` line per file | Depends only on file paths and content. Renaming a file also gives a new version |
| `data.archive_file.app` | `type = "zip"`, `source_dir`, `excludes = ["test/**"]`, `output_file_mode = "0644"`, `output_path = "<output_dir>/app-<version>.zip"` | The archive provider sets every modification time in the zip to zero, and `output_file_mode` sets every file mode, so the zip is the same byte for byte across plans and machines |
| `aws_s3_object.app` | `bucket = var.bucket_name`, `key = app/<environment>/app-<version>.zip`, `source` = the zip, `content_type = "application/zip"`, `create_before_destroy` | The key changes with the content. The new object is uploaded before the old one is removed |

## Why the version is not the hash of the zip

The zip is a build output: its bytes depend on the archive provider version, the compression and the zip format. A provider upgrade could change them without any code change, which would roll every instance for nothing. The hash of the source files changes only when the code changes. The tests still check that the zip itself is stable (same SHA-256 across plans).

## Why no `etag` and no `source_hash`

- `etag` does not work with SSE-KMS, and the bucket encrypts every object with SSE-KMS (provider documentation of `aws_s3_object`, v6.75.0; `modules/secure-bucket`).
- `source_hash` would only make Terraform upload a changed file under the same key. Here the key itself changes with the content, so a new release is always a new object.

## Usage

```hcl
data "aws_ssm_parameter" "artifacts_bucket" {
  name = "/devop2/artifacts-bucket-name"
}

module "release" {
  source = "../../modules/release"

  environment = "dev"
  bucket_name = data.aws_ssm_parameter.artifacts_bucket.insecure_value
  source_dir  = "${path.root}/../../app"
  output_dir  = "${path.root}/build"
}
```

The zip is written during the plan. `output_dir` must be ignored by Git (`build/` is in `.gitignore`), and the zip must still exist when a saved plan is deployed: run the plan and the deployment on the same machine, or keep `build/` with the plan file (Task 14).

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `environment` | `string` | | `dev` or `prod`. Part of the key |
| `bucket_name` | `string` | | Name of the artifacts bucket (S3 naming rules) |
| `source_dir` | `string` | | App folder. Must contain at least one file outside `test/` |
| `output_dir` | `string` | | Folder for the zip. Not empty |

## Outputs

| Name | Description |
|---|---|
| `artifact_version` | 12 hex characters computed from the app files |
| `artifact_key` | `app/<environment>/app-<version>.zip`, read from the S3 object |
| `artifact_bucket` | Bucket of the object, read from the S3 object |
| `artifact_files` | Sorted list of the files in the release |
| `artifact_sha256` | SHA-256 of the zip file |

## Providers

- `hashicorp/aws` `>= 6.0, < 7.0`
- `hashicorp/archive` `>= 2.0, < 3.0`. The roots pin `~> 2.0`; the lock file of `envs/dev` holds 2.8.1.

## Cost

One object of a few KB per release, in S3 Standard: 0.025 USD per GB-month in `ap-southeast-1` (`docs/cost-estimate.md`, checked 2026-12-17), so a fraction of a cent. Old objects are removed by Terraform when the key changes; the noncurrent versions expire after 90 days (`modules/secure-bucket`).

## Accepted Checkov exceptions

None. Checkov 3.4.15 reports no failed check on `aws_s3_object.app`.

## Tests

```powershell
terraform init -backend=false
terraform test
```

The tests mock the AWS provider and run the archive provider for real; each run writes a zip into `tests/build/` (ignored by Git). The fixtures in `tests/fixtures/` are three small folders: `app_a`, `app_b` (other files in `test/` only) and `app_c` (one byte changed in `src/lib.js`). `tests/release.tftest.hcl` checks:

- that `artifact_key` is `app/dev/app-<12 hex>.zip`, that the S3 object uses that key, the `bucket_name` input, the zip and `application/zip`, and that the zip is written to `<output_dir>/app-<version>.zip` with mode `0644`;
- the version formula, computed again in the test from the fixture files, and the sorted file list without `test/`;
- that a second plan of the same files gives a zip with the same SHA-256;
- that `app_b` gives the same version and the same zip as `app_a`, so files in `test/` reach neither;
- that `app_c` gives another version and another key;
- that `environment = "prod"` gives `app/prod/...` with the same version;
- that the object sets neither `etag` nor `source_hash`;
- that an unknown environment, an invalid bucket name, a folder without files and an empty `output_dir` are rejected.
