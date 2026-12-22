# Task 07: Node.js app and versioned release artifact

Milestone: M3 Application tier

## User story

As a DevOps engineer, I want a small, tested Node.js app that is packaged as a zip named after a hash of its content and stored in a private S3 bucket, so that every instance runs a known release and every code change produces a new release that can be traced back to Git.

## Business problem

This task solves no README problem on its own. It builds what Tasks 09 and 10 need:

- Problem 1: one server or one AZ failure takes the site down. `/health` is what the load balancer checks, and `/` reports the instance and the AZ that answered, so Task 09 can show that both AZs serve traffic.
- Problem 3: deployments cause downtime. The app finishes its requests and exits cleanly on SIGTERM, and it keeps idle connections open longer than the load balancer does, so a deploy in Task 10 can reach 0% failed requests. A code change gives a new artifact key, which Task 10 turns into an instance refresh.

## Scope

- App in `app/`:
  - Node.js 24 with no dependencies: only built-in modules such as `node:http`. Entry point `app/server.js`. Use only APIs that Node.js 24 has: CI and the instances run Node.js 24, while the development machine runs a newer version.
  - `app/package.json`: `"private": true`, no dependencies, and the script `"test": "node --test"`. `scripts/check.ps1` runs `node --test` in `app/` as soon as this file exists.
  - JSON responses with `Content-Type: application/json`:
    - `GET /health`: 200 with `{"status":"ok"}`.
    - `GET /`: 200 with the fields `instanceId`, `availabilityZone` and `version`. Assumption: these field names. The evidence of Tasks 09 and 10 reads `availabilityZone`.
    - Any other path: 404 with `{"error":"not found"}`.
  - Settings from environment variables: `PORT` (default 3000), `APP_VERSION` (default `unknown`) and `IMDS_ENDPOINT` (default `http://169.254.169.254`, the IPv4 address of the instance metadata service). Tests point `IMDS_ENDPOINT` at a fake server.
  - Instance metadata, read once at startup through IMDSv2 ([AWS docs](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/instance-metadata-v2-how-it-works.html)):
    1. `PUT /latest/api/token` with the header `X-aws-ec2-metadata-token-ttl-seconds`. Assumption: a TTL of 60 seconds, because the token is used only at startup.
    2. `GET /latest/meta-data/instance-id` and `GET /latest/meta-data/placement/availability-zone`, each with the header `X-aws-ec2-metadata-token` ([metadata categories](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-instance-metadata.html)).
    3. Every request has a timeout. Assumption: if the metadata cannot be read in time, the app still starts and reports `"unknown"` for both fields, so `/health` never depends on the metadata service.
  - Keep-alive: `keepAliveTimeout` of 65 seconds, longer than the 60-second idle timeout of the load balancer (Task 06). How `headersTimeout` must relate to it: to verify in the Node.js 24 `http` documentation.
  - Shutdown on SIGTERM: call `server.close()`, which stops accepting new connections and, since Node.js 19, also closes idle connections ([Node.js 24 docs](https://nodejs.org/docs/latest-v24.x/api/http.html), `server.close()`); let the requests in progress finish; exit with code 0 when the server has closed. After a deadline (assumption: 10 seconds), call `server.closeAllConnections()` and exit.
  - Code layout for tests: `server.js` exports a function that creates the server from options (port, metadata endpoint, version, timeouts) and returns it together with its shutdown function. The file listens on the port and registers the SIGTERM handler only when it runs as the main program. Tests run in the same process and start no child process or other program (`docs/team.md`, section 5.2).
  - The app writes one log line at startup (port, version, instance ID, AZ) and one at shutdown to standard output. On the instances, systemd sends these lines to the journal (Task 09).
- Tests in `app/test/*.test.js` with `node:test` and `node:assert`, written first. A fake metadata server listens on `127.0.0.1` on a random port. It returns a token only to `PUT /latest/api/token` with the TTL header, and answers 401 to metadata requests without that token, as IMDSv2 does when tokens are required.
- Module `modules/release`:
  - Provider `hashicorp/archive`: `>= 2.0, < 3.0` in `modules/release/versions.tf`, and `~> 2.0` in `envs/dev/terraform.tf`. The exact version in the lock file comes from `terraform init` (to verify on the Terraform Registry). `envs/dev/.terraform.lock.hcl` gets its hashes for `windows_amd64` and `linux_amd64`.
  - Inputs: `environment` (`dev` or `prod`, validated), `bucket_name`, `source_dir` (the `app/` folder) and `output_dir` (where the zip is written; the root passes its own `build/` folder, which `.gitignore` ignores).
  - Version: the first 12 characters of a SHA-256 over the sorted list of file paths under `source_dir` and their `filesha256()`, taken from `fileset()`, without the files in `test/`. The hash uses neither timestamps nor file modes, and `.gitattributes` gives every text file LF line endings, so Windows and Linux compute the same version.
  - `data "archive_file" "app"`: `type = "zip"`, `source_dir`, `excludes` for the `test` folder, `output_file_mode = "0644"`, and `output_path = "<output_dir>/app-<version>.zip"`. `excludes` accepts glob patterns in the current archive provider documentation ([archive_file](https://registry.terraform.io/providers/hashicorp/archive/latest/docs/data-sources/file)); check this against the locked version.
  - `aws_s3_object.app`: `bucket = var.bucket_name`, `key = "app/<environment>/app-<version>.zip"` and `source` set to the zip. No `etag` and no `source_hash`: `etag` does not work with SSE-KMS (provider documentation of `aws_s3_object`, v6.75.0), and the key already changes whenever the content changes.
  - Outputs: `version` and `artifact_key`.
  - Module README: purpose, inputs, outputs, example, and why the version is not the hash of the zip file.
- `bootstrap/`:
  - `module "artifacts_bucket"` from `modules/secure-bucket`, named `devop2-artifacts-<hex>` with the same `random_id.suffix` as the state bucket.
  - `aws_ssm_parameter.artifacts_bucket_name`: name `/devop2/artifacts-bucket-name`, type `String`, value the bucket name. Environments find the bucket through this parameter, so neither a bucket name nor an account ID goes into `terraform.tfvars`.
  - Output `artifacts_bucket_name`.
- Root `envs/dev`:
  - `data "aws_ssm_parameter" "artifacts_bucket"` for `/devop2/artifacts-bucket-name`. Pass on its `insecure_value`: the bucket name is not a secret, and `value` is always marked sensitive (provider documentation of the `aws_ssm_parameter` data source, v6.75.0), which would hide the name in every plan.
  - `module "release"` with `environment`, the bucket name, `source_dir` set to the `app/` folder and `output_dir` set to `envs/dev/build`.
  - Outputs `app_version` and `artifact_key`.
  - Tests replace the parameter with `override_data`, so they need no AWS access. They may use the real `archive` provider, which only writes the zip into `build/`, or mock it; the module README says which.
- ADR 0004, packaging and deployment:
  - Decision: a zip in the artifacts bucket. Instances download it at boot through the S3 gateway endpoint (Task 04) with their role (Task 08). A new version means a new key, new user data (Task 09), a new launch template version and an instance refresh (Task 10).
  - The AMI: the latest Amazon Linux 2023 image from the public SSM parameter, read in the root (Task 09). A newer AMI appears in the plan as a change of `image_id` and rolls out through the same instance refresh. The ADR records this from the start, because an accepted ADR is not rewritten later (ADR 0001).
  - Alternatives considered: an AMI baked with Packer; AWS CodeDeploy; containers on Amazon ECS.
- Checkov: the new bucket uses the module that already passes. If a check reports the `String` parameter (for example `CKV2_AWS_34`, to verify), note that the value is a bucket name and not a secret; a skip needs the reviewer's approval and a row in ADR 0007.
- Learning note: content-hash versions; why `etag` is not used; IMDSv2 tokens; keep-alive and the 502 race with the load balancer; graceful shutdown.

## Out of scope

- Instances that download and run the app (Task 09), and the role that lets them read the artifact (Task 08).
- Instance refresh on a new version (Task 10).
- A retention policy for old artifacts beyond what Terraform and the lifecycle rule of `modules/secure-bucket` already do.
- HTTPS inside the app. TLS ends at the load balancer (Task 17).
- Shipping app logs to CloudWatch.

## Acceptance criteria

- [ ] `node --test` in `app/`: `GET /health` returns 200 with `{"status":"ok"}`.
- [ ] `node --test` in `app/`: `GET /` returns 200 with the instance ID and the AZ from the fake metadata server, and the version from `APP_VERSION`.
- [ ] `node --test` in `app/`: an unknown path returns 404.
- [ ] `node --test` in `app/`: the app gets a token with `PUT /latest/api/token` and sends it with every metadata request. The fake server answers 401 without the token, so a client that skips IMDSv2 fails the test.
- [ ] `node --test` in `app/`: when the metadata service does not answer, the app starts within the timeout and `GET /` reports `"unknown"`.
- [ ] `node --test` in `app/`: during shutdown, a request in progress completes with 200, new connections are refused, idle keep-alive connections are closed, and the server closes before the deadline.
- [ ] `node --test` in `app/`: `keepAliveTimeout` is 65000 milliseconds.
- [ ] By reading `app/server.js`: the SIGTERM handler calls the same shutdown function that the tests call. Task 09 checks it on an instance with `systemctl restart app`.
- [ ] `terraform test` in `modules/release`: with `environment = "dev"`, `artifact_key` matches `^app/dev/app-[0-9a-f]{12}\.zip$`, and the S3 object uses that key and the `bucket_name` input.
- [ ] `terraform test` in `modules/release`: two source folders that differ only in `test/` give the same version, and a change of one byte in another file gives a different version.
- [ ] `terraform test` in `modules/release`: the S3 object sets neither `etag` nor `source_hash`.
- [ ] `terraform test` in `envs/dev`: with the bucket name from `override_data`, the `artifact_key` output starts with `app/dev/app-`.
- [ ] `envs/dev/.terraform.lock.hcl` has hashes of `hashicorp/archive` for `windows_amd64` and `linux_amd64`.
- [ ] `terraform test` in `bootstrap/`: the artifacts bucket name starts with `devop2-artifacts-` and ends with the same suffix as the state bucket.
- [ ] `terraform test` in `bootstrap/`: the parameter `/devop2/artifacts-bucket-name` has type `String` and holds the artifacts bucket name.
- [ ] The engineer applies `bootstrap/`. The artifacts bucket has the same settings as the state bucket (versioning, SSE-KMS, all public access blocked), and Parameter Store shows the parameter.
- [ ] The engineer applies `envs/dev`. The artifacts bucket contains `app/dev/app-<version>.zip`, equal to the `artifact_key` output, and a second `terraform plan` reports no changes.
- [ ] The zip contains no entry under `test/`.
- [ ] ADR 0004 is in `docs/adr/` and records the packaging, the deployment, the AMI choice and the alternatives.
- [ ] Checkov reports no failed check.

## Definition of Done

- [ ] Tests were written first, and they pass.
- [ ] `scripts/check.ps1` passes.
- [ ] CI is green on the pull request.
- [ ] The learning note `docs/learning/task-NN.md` is written.
- [ ] Evidence is saved in `docs/evidence/task-NN.md`.
- [ ] An ADR is added in `docs/adr/` when a design decision was made.
- [ ] The pull request is reviewed and merged.
- [ ] Billable resources are destroyed at the end of the session.

## Dependencies

- Task 02: `bootstrap/` and `modules/secure-bucket`. The bootstrap state is already in the state bucket.
- Task 04: the S3 gateway endpoint, which the instances of Task 09 use to download the artifact.
- Task 06 is done. Tasks run in order, so `envs/dev` already contains the NAT gateway and the load balancer.
- The provider `hashicorp/archive ~> 2.0` is approved for this task.
- The engineer's steps come after the code of all tasks, in task order, on the branch of this task: first `bootstrap/` (with `TF_VAR_budget_email` set), then `envs/dev`. The dev plan reads the parameter, so it fails until bootstrap has created it.
- The AWS CLI is signed in, and `AWS_PROFILE` is set in the terminal.

## Estimate

3-4 hours

## Cost

- The artifact is a zip of a few KB. S3 Standard storage costs 0.025 USD per GB-month (`docs/cost-estimate.md`, section 1, checked 2026-12-17), so storage costs a fraction of a cent per month. S3 request prices are not in `docs/cost-estimate.md` yet (to verify on https://aws.amazon.com/s3/pricing/).
- A standard SSM parameter: price to verify on https://aws.amazon.com/systems-manager/pricing/.
- The objects are encrypted with the AWS managed key `aws/s3`. KMS includes 20,000 free requests per month (https://aws.amazon.com/kms/pricing/, checked 2026-12-21), and the S3 Bucket Key reduces the number of requests.
- `bootstrap/` stays deployed between sessions.
- Applying `envs/dev` also creates the NAT gateway and the load balancer: 0.0992 USD per hour (see Task 06). Destroy `envs/dev` at the end of the session.
