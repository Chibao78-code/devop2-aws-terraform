# release

Packages the app as a zip and uploads it to the artifacts bucket, under a key that contains a version computed from the content of the app files. Every instance of an environment downloads that key at boot (Task 9). A code change gives a new version, a new key, new user data and an instance refresh (Task 10). The same files always give the same version, so a plan without code changes shows no change.

| Resource | Setting | Why |
|---|---|---|
| `local.files` | Every file under `source_dir` that matches none of `var.excludes`, sorted. `fileset()` lists all files, and `fileset()` with each pattern lists the excluded ones | The tests, installed dependencies, dotfiles and logs stay out of the release |
| `local.version` | First 12 characters of `sha256()` over one `<path>:<filesha256(file)>` line per file | Depends only on file paths and content. Renaming a file also gives a new version |
| `data.archive_file.app` | `type = "zip"`, `source_dir`, `excludes` = the exact paths of the excluded files, `output_file_mode = "0644"`, `output_path = "<output_dir>/app-<version>.zip"`; a precondition rejects an excluded path with a glob character | The zip holds exactly `local.files`. The archive provider sets every modification time in the zip to zero, and `output_file_mode` sets every file mode, so the zip is the same byte for byte across plans and machines |
| `aws_s3_object.app` | `bucket = var.bucket_name`, `key = app/<environment>/app-<version>.zip`, `source` = the zip, `content_type = "application/zip"`, `create_before_destroy` | The key changes with the content. The new object is uploaded before the old one is removed |

## Which files are released

The version and the zip cover the files that are in `source_dir` on disk when the plan runs, not the files that Git tracks. Terraform cannot ask Git, so a file that exists only in one working copy would change the version there and ship to S3. The default `excludes` leave out what usually appears only in a working copy:

| Pattern | Leaves out |
|---|---|
| `test/**` | The app tests |
| `node_modules/**` | Dependencies installed by `npm install` (the app has none) |
| `**/.*` | Every file whose name starts with a dot, at any depth: `.env`, `.npmrc`, editor settings |
| `**/.*/**` | Every file inside a folder whose name starts with a dot: `.git/`, `.cache/` |
| `**/*.log` | Log files |

So CI, which works on a clean checkout, and the engineer's machine give the same version as long as `source_dir` holds no other untracked file. `git status app` before the plan shows whether it does. A file that is not in this list and not in Git (for example a `package-lock.json` written by `npm install`) still counts.

Both the version and the zip use the same filter: the module lists the excluded files once with `fileset()` and passes their exact paths to `archive_file`. The provider matches `excludes` with its own glob library (doublestar v4), Terraform's `fileset()` with another one, so passing the patterns to both could make them disagree on an unusual name. The provider still reads each exact path as a pattern, so a precondition rejects an excluded path that holds `[`, `]`, `{`, `}`, `*`, `?` or a backslash.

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
| `source_dir` | `string` | | App folder. Must contain at least one file that matches none of `excludes` |
| `excludes` | `list(string)` | `["test/**", "node_modules/**", "**/.*", "**/.*/**", "**/*.log"]` | `fileset()` patterns, relative to `source_dir`, left out of the version and the zip. No empty pattern, no backslash. A custom list replaces the default |
| `output_dir` | `string` | | Folder for the zip. Not empty |

## Outputs

| Name | Description |
|---|---|
| `artifact_version` | 12 hex characters computed from the app files. Named `artifact_version` rather than `version`, to sit next to `artifact_key`; the environment roots output it as `app_version` |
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

The tests mock the AWS provider and run the archive provider for real; each run writes a zip into `tests/build/` (ignored by Git). The fixtures are small folders in `tests/fixtures/`. `tests/fixtures/.gitignore` re-includes `node_modules/`, which the repository ignores, so the `app_h` fixture keeps its `node_modules/` folder.

`tests/release.tftest.hcl` uses `app_a`, `app_b` (other files in `test/` only) and `app_c` (one byte changed in `src/lib.js`), and checks:

- that `artifact_key` is `app/dev/app-<12 hex>.zip`, that the S3 object uses that key, the `bucket_name` input, the zip and `application/zip`, and that the zip is written to `<output_dir>/app-<version>.zip` with mode `0644`;
- the version formula, computed again in the test from the fixture files, and the sorted file list without `test/`;
- that a second plan of the same files gives a zip with the same SHA-256;
- that `app_b` gives the same version and the same zip as `app_a`, so files in `test/` reach neither;
- that `app_c` gives another version and another key;
- that `environment = "prod"` gives `app/prod/...` with the same version;
- that the object sets neither `etag` nor `source_hash`;
- that an unknown environment, an invalid bucket name, a folder without files and an empty `output_dir` are rejected.

`tests/release_excludes.tftest.hcl` uses `app_a` and `app_h` (the files of `app_a` plus `node_modules/`, dotfiles, dot folders and `.log` files at the top level and in `src/`), and checks:

- the default value of `excludes`;
- that `app_h` releases the same three files as `app_a`, with the same version and the same zip;
- that `archive_file` gets exactly the excluded file paths;
- that a custom `excludes = ["test/**"]` releases every other file and changes the version and the zip;
- that an empty pattern, a backslash, excludes that match every file, and an excluded path with a glob character (`app_i`) are rejected.

`tests/release_edge_cases.tftest.hcl` was added by QA in the Task 7 review (`docs/qa/review-task-07.md`, section 5.2). With `app_d` to `app_g` it checks that a dotfile reaches neither the version nor the zip, that a nested `src/test/` folder reaches both, that a folder with only `test/` is rejected, and that prod gets the dev version.
