# Task 02: Secure state bucket, bootstrap layer and budget

Milestone: M1 Foundation

## User story

As a DevOps engineer, I want Terraform state in a protected S3 bucket with locking and an email alert on monthly spend, so that two people cannot overwrite each other's changes and cost surprises are caught early.

## Business problem

- Problem 7: state on a laptop; two people apply at the same time. The state moves to an S3 bucket with versioning, encryption and native locking (`use_lockfile`).
- Problem 10: the bill grows without explanation. An AWS Budgets alert emails the team at 80% of actual cost and at 100% of forecast cost. Credits are excluded, so the alert still works while credits pay the bill.
- This task also starts on Problem 8: changes are not reviewed. From now on, every change reaches `main` through a pull request that must pass the `checks` CI job. Tasks 13 and 14 finish this problem.

## Scope

- Module `modules/secure-bucket`:
  - Inputs: `name` (string, validated against the S3 bucket naming rules) and `noncurrent_version_expiration_days` (number, default 90).
  - `aws_s3_bucket.this` with `lifecycle { prevent_destroy = true }`.
  - Versioning enabled.
  - Default encryption with `sse_algorithm = "aws:kms"` and `bucket_key_enabled = true`. No `kms_master_key_id` is set, so S3 uses the AWS managed key `aws/s3`.
  - Public access block with all four settings set to true.
  - Object ownership set to `BucketOwnerEnforced`.
  - A bucket policy, written with `jsonencode()`, that denies all `s3:*` actions when `aws:SecureTransport` is `false`.
  - Lifecycle rules: expire noncurrent versions after `noncurrent_version_expiration_days`, and abort incomplete multipart uploads after 7 days.
  - Outputs: `id` and `arn`.
  - Inline Checkov skips with reasons for access logging, cross-region replication and event notifications.
  - Module README: purpose, inputs, outputs, example.
- Root `bootstrap/`:
  - `terraform.tf` with the `aws` and `random` providers. There is no backend block for the first apply.
  - `providers.tf` with the region and `default_tags`, where `Environment = "bootstrap"`.
  - `random_id.suffix` with `byte_length = 3`, used as the bucket name suffix.
  - `module "state_bucket"`, named `devop2-tfstate-<hex>`.
  - `aws_budgets_budget.monthly`: budget type COST, time unit MONTHLY, limit `var.monthly_budget_usd` (default "20").
  - Two budget notifications, sent to `var.budget_email`: ACTUAL at 80% and FORECASTED at 100%.
  - `cost_types { include_credit = false }`, so credits do not hide the real cost. Check the attribute name in the documentation of the pinned provider version before writing it.
  - The budget email comes from the `TF_VAR_budget_email` environment variable and is never committed.
  - `terraform.tfvars` holds `owner` and `repository_url` only.
  - Output: `state_bucket_name`.
  - Lock file with hashes for `windows_amd64` and `linux_amd64` (`terraform providers lock`).
- State migration:
  - After the first apply with local state, uncomment `backend "s3"` (`key = "bootstrap/terraform.tfstate"`, the region, `use_lockfile = true` and `encrypt = true`). The bucket name is not written in the code: it goes into a local `backend.hcl` file (ignored by Git) and is passed with `-backend-config=backend.hcl`.
  - The engineer runs `terraform init -migrate-state -backend-config=backend.hcl` and answers yes.
  - After checking that the remote state works, the engineer deletes the local `terraform.tfstate*` files.
- `docs/runbook.md`: how to apply bootstrap and migrate its state, and the credential fallback for Terraform (`aws configure export-credentials --profile devop2 --format powershell | Invoke-Expression`).
- ADR 0002: S3 backend with `use_lockfile`. It records the rejected alternatives: DynamoDB locking, which is deprecated, and HCP Terraform.
- ADR 0007: the list of Checkov exceptions, starting with the three `secure-bucket` skips. Update the comments in `.checkov.yaml` to match. Later tasks add rows to this ADR.
- CI workflow `.github/workflows/ci.yml`:
  - Runs on `pull_request` to `main`, with `permissions: contents: read`.
  - Has one job, `checks`, which needs no AWS credentials.
  - Steps: checkout; set up Terraform 1.17.3; set up TFLint; set up Python and run `pip install checkov==<pinned version>`; set up Node 24; run `pwsh scripts/check.ps1`.
  - `GITHUB_TOKEN` is set for `tflint --init`.
  - Every Action is pinned to a full commit SHA with a version comment.
- Work management:
  - `.github/pull_request_template.md` with these parts: what changed, why, how it was tested, plan result, risks, how to roll back, and `Closes #N`.
  - One GitHub issue per task, for Tasks 02 to 17, created from the files in `docs/backlog/`.
  - A ruleset for `main`: a pull request is required, the `checks` status check is required, and force pushes and branch deletion are blocked.
- Risk to check first: `prevent_destroy` may make the cleanup step of `terraform test` fail. If it does, switch the affected tests to `command = plan` with `override_during = plan`.

## Out of scope

- The artifacts bucket (Task 07).
- The SNS alert topic and alarm emails (Task 12).
- The GitHub OIDC provider and the CI roles (Tasks 13 and 14).
- The `plan` CI job, which needs AWS access (Task 13).
- Bucket access logging, cross-region replication and event notifications. They are recorded as exceptions in ADR 0007.
- A customer managed KMS key. The buckets use the AWS managed key `aws/s3`.

## Acceptance criteria

- [ ] `terraform test` in `modules/secure-bucket` (mock provider): the bucket name equals the `name` input.
- [ ] `terraform test` in `modules/secure-bucket`: the versioning status is `Enabled`.
- [ ] `terraform test` in `modules/secure-bucket`: all four public access block settings are true.
- [ ] `terraform test` in `modules/secure-bucket`: `sse_algorithm` is `aws:kms`.
- [ ] `terraform test` in `modules/secure-bucket`: the bucket policy has a Deny statement with the condition `aws:SecureTransport = "false"`.
- [ ] `terraform test` in `modules/secure-bucket`: an invalid bucket name fails validation (`expect_failures`).
- [ ] `terraform test` in `bootstrap/` (mock `aws` provider, real `random` provider): the state bucket name starts with `devop2-tfstate-`.
- [ ] `terraform test` in `bootstrap/`: the budget has `limit_amount` 20, `time_unit` MONTHLY, exactly 2 notifications and `include_credit` false.
- [ ] `terraform test` in `bootstrap/` sets a placeholder value for `budget_email`. No real address is committed.
- [ ] `bootstrap/.terraform.lock.hcl` has hashes for `windows_amd64` and `linux_amd64`.
- [ ] The engineer runs `terraform apply` in `bootstrap/`. The S3 console shows the state bucket with versioning, default encryption and all public access blocked.
- [ ] After `terraform init -migrate-state`, `terraform state list` works, and the state object is at `bootstrap/terraform.tfstate` in the bucket.
- [ ] Lock demo: terminal 1 runs `terraform apply` and waits at the confirmation prompt. Terminal 2 runs `terraform plan` and gets "Error acquiring the state lock".
- [ ] During the lock demo, the bucket contains `bootstrap/terraform.tfstate.tflock`. Terminal 1 then answers "no".
- [ ] The budget appears on the Budgets page of the AWS Billing console.
- [ ] ADR 0002 and ADR 0007 are in `docs/adr/`. ADR 0007 lists the same skips as the inline `# checkov:skip` comments.
- [ ] The Task 02 pull request runs the `checks` job, the job is green, and the description contains `Closes #<issue number>`.
- [ ] GitHub has one issue for each of Tasks 02 to 17.
- [ ] The `main` ruleset is active: it requires a pull request and a passing `checks` job, and it blocks force pushes and branch deletion.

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

- Task 01 is finished: the account is hardened, the tools are installed and `scripts/check.ps1` runs.
- The repository is public on GitHub, with secret scanning and push protection turned on.
- The AWS CLI is signed in (`aws login --profile devop2`), and `AWS_PROFILE` is set in the terminal.
- `TF_VAR_budget_email` is set in the terminal before `terraform plan` or `terraform apply` runs in `bootstrap/`.

## Estimate

4-6 hours

## Cost

- Nothing in this task is billed per hour.
- The state bucket costs a few cents per month for storage and requests.
- Bootstrap stays deployed between sessions. It is not destroyed at the end of the session.
- See `docs/cost-estimate.md` for prices.
