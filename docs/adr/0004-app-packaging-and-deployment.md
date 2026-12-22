# 4. App packaging and deployment: a content-versioned zip on S3, downloaded at boot

- Date: 2026-12-22
- Status: Accepted

## Context

The web tier runs a small Node.js app (`app/`, Task 7) on EC2 instances in an Auto Scaling Group in private subnets (Task 9). Every instance must run a known release, a code change must roll out without downtime (problem 3 in `README.md`, Task 10), and every running release must be traceable to the code in Git.

Constraints:

- The instances have no public IP addresses. They reach S3 through the S3 gateway endpoint of Task 4, which has no charge, and the internet through the NAT gateway.
- The budget is 20 USD per month, and dev is torn down at the end of every session (`docs/runbook.md`). The deployment path must not add an always-on service.
- The app has no dependencies, so the release is the app source itself; there is no build step.
- Terraform runs on Windows (the engineer's machine) and on Linux (CI, Tasks 13 and 14). The same code must give the same release on both.
- The ARN of anything in the account contains the account ID, which must not be committed (`docs/conventions.md`).

## Decision

**Packaging.** `modules/release` zips the files under `app/`, during the Terraform plan, with the `archive_file` data source of `hashicorp/archive` (2.8.1 in the lock file of `envs/dev`). One exclude list leaves out the tests (`test/**`), installed dependencies (`node_modules/**`), every file or folder whose name starts with a dot (`.env`, `.git/`) and log files (`*.log`); the module lists the excluded files once with `fileset()`, and the same list filters both the version and the zip. `output_file_mode = "0644"` sets every file mode, and the provider sets every modification time in the zip to zero, so the zip is the same byte for byte across plans and machines (provider source `internal/provider/zip_archiver.go`, v2.8.1; checked by `modules/release/tests/release.tftest.hcl`, run `zip_is_stable_across_plans`).

**Version.** The version is the first 12 characters of a SHA-256 over one `<path>:<filesha256(file)>` line per released file, sorted by path. It depends only on file paths and content, not on the zip format, timestamps or file modes. `.gitattributes` checks every text file out with LF, so Windows and Linux read the same bytes. A change of one byte, a new file or a renamed file gives a new version; a change in an excluded file does not.

The version covers the files that are in `app/` on disk when the plan runs, not the files that Git tracks, because Terraform cannot ask Git. CI plans from a clean checkout. The engineer's machine gives the same version when its `app/` folder is clean too: the exclude list covers the files that usually exist only in a working copy, and `git status app` shows any other untracked file before the plan (`modules/release/README.md`, "Which files are released").

**Storage.** The zip is uploaded as `app/<env>/app-<version>.zip` to the artifacts bucket `devop2-artifacts-<hex>`, which `bootstrap/` creates with `modules/secure-bucket` (versioning, SSE-KMS with `aws/s3`, all public access blocked, HTTPS only). `bootstrap/` writes the bucket name into the SSM parameter `/devop2/artifacts-bucket-name`, and each environment reads it with a data source, so no bucket name and no account ID goes into `terraform.tfvars`. The S3 object has no `etag` and no `source_hash`: `etag` does not work with SSE-KMS, and the key already changes with the content. `create_before_destroy` uploads a new release before the old object is removed.

**Deployment.** The key goes into the user data of the launch template (Task 9). At boot an instance installs Node.js 24 with `dnf`, downloads the key through the S3 gateway endpoint with its instance role (Task 8, read access to `app/<env>/*` only), unpacks it and starts a systemd service that runs as an unprivileged system user. A new version means a new key, new user data, a new launch template version and an instance refresh with a minimum healthy percentage of 100 (Task 10). The app finishes requests in progress on SIGTERM and keeps idle connections open for 65 seconds, longer than the 60-second idle timeout of the load balancer, so the load balancer never reuses a connection that the app has just closed and the refresh can reach 0% failed requests.

**AMI.** The launch template uses the latest Amazon Linux 2023 image, read in the root module from the public SSM parameter that AWS publishes for it (the exact parameter name is checked in Task 9), so every new instance starts from a patched image. A newer AMI appears in the plan as a change of `image_id` and rolls out through the same instance refresh as a new app version. This is recorded now because an accepted ADR is not rewritten later (ADR 0001).

## Consequences

- The plan shows the release: the version and the key are known at plan time, so a reviewer sees whether a change rolls the instances.
- The same commit gives the same key in dev and prod (`app/dev/...` and `app/prod/...` differ only in the prefix), so prod runs exactly what dev ran.
- A plan without code changes reports no change for the release.
- The zip is written into `envs/<env>/build/` during the plan, and the deployment reads it from there. A saved plan must be deployed on the machine that created it, or with the `build/` folder next to it; CI keeps both together (Task 14).
- Instances download the release at every boot, so a new instance needs S3 and the `dnf` repositories to be reachable. A failed download means the instance never passes the health check and the Auto Scaling Group replaces it.
- Old releases are removed by Terraform when the key changes; the bucket keeps their noncurrent versions for 90 days (`modules/secure-bucket`). Rolling back means checking out the earlier commit and deploying it, which gives the earlier key again.
- Boot time includes the package installation and the download, about a minute more than a baked image (to measure in Task 9). The health check grace period of the Auto Scaling Group must cover it.
- The AMI changes when AWS publishes a new image, so a plan can show an `image_id` change without any code change. The environments are short-lived, so this is rare.

## Alternatives considered

- **AMI baked with Packer.** Build an image with Node.js and the app, and change the launch template to the new AMI ID for every release. Faster boot and no download at boot. But every release needs a Packer build with a temporary instance (cost and time), the images and their snapshots must be cleaned up, and the AMI ID contains no link to the code unless tagged. For an app of a few KB this is more machinery than the problem needs.
- **AWS CodeDeploy.** Deploys a revision from S3 to running instances with an agent, with in-place or blue/green deployments. It adds an agent on every instance, an application and a deployment group outside the Terraform plan, and a second deployment path next to the instance refresh. The instance refresh already gives rolling, health-checked replacement with no extra service.
- **Containers on Amazon ECS.** An image in Amazon ECR, a task definition and a service with rolling deployments. This is a common production choice, but it replaces the EC2 and Auto Scaling Group design that the project brief asks for (`README.md`), and adds ECR storage and a container build.
