# Task 02: Secure state bucket, bootstrap layer and budget

Milestone: M1 Foundation

## User story

As a DevOps engineer, I want Terraform state in a protected S3 bucket with locking and an email alert on monthly spend, so that two people cannot overwrite each other's changes and cost surprises are caught early.

## Business problem

- Problem 7: state on a laptop; two people apply at the same time. The state moves to an S3 bucket with versioning, encryption and native locking (`use_lockfile`).
- Problem 10: the bill grows without explanation. AWS Budgets alerts email the team at 80% and at 100% of actual cost and at 100% of forecasted cost. AWS needs about 5 weeks of usage data before it sends forecast alerts, so in a new account the actual alerts are the ones that report the cost passing the budget. Credits are excluded, so the alerts still work while credits pay the bill.
- This task also starts on Problem 8: changes are not reviewed. From now on, every change reaches `main` through a pull request that must pass the `checks` CI job. Tasks 13 and 14 finish this problem.

## Scope

- Module `modules/secure-bucket`:
  - Inputs: `name` (string, validated against the S3 bucket naming rules) and `noncurrent_version_expiration_days` (number, default 90).
  - `aws_s3_bucket.this` with `lifecycle { prevent_destroy = true }`.
  - Versioning enabled.
  - Default encryption with `sse_algorithm = "aws:kms"` and `bucket_key_enabled = true`. No `kms_master_key_id` is set, so S3 uses the AWS managed key `aws/s3`.
  - Public access block with all four settings set to true.
  - Object ownership set to `BucketOwnerEnforced`.
  - A bucket policy, written with `jsonencode()`, with exactly two statements, both Deny, on the bucket and its objects (`modules/secure-bucket/main.tf`, `aws_s3_bucket_policy.this`):
    - `DenyInsecureTransport`: denies all `s3:*` actions when `aws:SecureTransport` is `false`.
    - `DenyAccessPoints`: denies all `s3:*` actions for every request that comes through an S3 access point, with the condition `Null` on `s3:DataAccessPointArn` = `false`; that key is present only for a request through an access point. Nothing in this project uses access points, so an access point cannot become a second path around the identity policies that deny part of a bucket, for example the Deny on `bootstrap/*` of the state bucket for the CI roles (Task 13). Sources: Service Authorization Reference for Amazon S3, condition keys, and S3 User Guide, access point policies, read 2026-12-24 (`modules/secure-bucket/README.md`).
    - The policy grants nothing, so the public access block accepts it and IAM decides who may use the bucket.
  - Lifecycle rules: expire noncurrent versions after `noncurrent_version_expiration_days`, and abort incomplete multipart uploads after 7 days.
  - Outputs: `id` and `arn`.
  - Inline Checkov skips with reasons for access logging, cross-region replication and event notifications.
  - Module README: purpose, inputs, outputs, example.
- Root `bootstrap/`:
  - `terraform.tf` with the `aws` and `random` providers. There is no backend block for the first apply.
  - `providers.tf` with the region and `default_tags`, where `Environment = "bootstrap"`.
  - `random_id.suffix` with `byte_length = 3`, used as the bucket name suffix.
  - `module "state_bucket"`, named `devop2-tfstate-<hex>`.
  - `aws_budgets_budget.monthly`, named `devop2-bootstrap-monthly-budget` (`devop2-<env>-<component>` with `bootstrap` as the environment): budget type COST, time unit MONTHLY, limit `var.monthly_budget_usd` (default "20").
  - Three budget notifications, each with `GREATER_THAN`, `PERCENTAGE` and `var.budget_email` as the only subscriber: ACTUAL at 80%, ACTUAL at 100% and FORECASTED at 100%. AWS needs about 5 weeks of usage data before it sends forecast alerts, and it sends an actual alert only once per budget period, so without the ACTUAL alert at 100% a new account would get one email at 80% and none when the actual cost passes the budget (comment on `aws_budgets_budget.monthly` in `bootstrap/main.tf`, from the AWS Billing and Cost Management User Guide, "Best practices for AWS Budgets", "Setting budget alerts", read 2026-12-24).
  - `cost_types { include_credit = false }`, so credits do not hide the real cost. Check the attribute name in the documentation of the pinned provider version before writing it.
  - The budget email comes from the `TF_VAR_budget_email` environment variable and is never committed.
  - `terraform.tfvars` holds `owner` and `repository_url` only.
  - Output: `state_bucket_name`.
  - Lock file with hashes for `windows_amd64` and `linux_amd64` (`terraform providers lock`).
- State migration:
  - After the first apply with local state, uncomment `backend "s3"` (`key = "bootstrap/terraform.tfstate"`, the region and `use_lockfile = true`). The bucket name is not written in the code: it goes into a local `backend.hcl` file (ignored by Git) and is passed with `-backend-config=backend.hcl`.
  - The block sets no `encrypt` and no `kms_key_id`, and neither do the backend blocks of `envs/dev` and `envs/prod`. S3 then encrypts the state and lock objects with the bucket default: SSE-KMS with the AWS managed key `aws/s3` and S3 Bucket Keys. With `encrypt = true` and no `kms_key_id`, the Terraform 1.17 backend sends `x-amz-server-side-encryption: AES256` with every state and lock object, which overrides that default with SSE-S3 (ADR 0002, "Update 2026-12-24"; comment in `bootstrap/terraform.tf`). A `kms_key_id` would put a key ARN, which holds the account ID, into the backend configuration.
  - The engineer runs `terraform init -migrate-state -backend-config=backend.hcl` and answers yes.
  - After checking that the remote state works, the engineer deletes the local `terraform.tfstate*` files.
- `docs/runbook.md`: how to apply bootstrap and migrate its state, and the credential fallback for Terraform (`aws configure export-credentials --profile devop2 --format powershell | Invoke-Expression`).
- ADR 0002: S3 backend with `use_lockfile`. It records the rejected alternatives: DynamoDB locking, which is deprecated, and HCP Terraform. Its "Update 2026-12-24" withdraws the decision to set `encrypt = true` in the backend blocks; the rest of the ADR stands.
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
- [ ] `terraform test` in `modules/secure-bucket`: the bucket policy has a Deny statement of `s3:*` on the bucket and its objects with only the condition `Null` on `s3:DataAccessPointArn` = `"false"`, and the policy has exactly two statements, both Deny (run `secure_defaults` in `modules/secure-bucket/tests/secure_bucket.tftest.hcl`).
- [ ] `terraform test` in `modules/secure-bucket`: an invalid bucket name fails validation (`expect_failures`).
- [ ] `terraform test` in `bootstrap/` (mock `aws` provider, real `random` provider): the state bucket name starts with `devop2-tfstate-`.
- [ ] `terraform test` in `bootstrap/`: the budget is named `devop2-bootstrap-monthly-budget` and has `limit_amount` 20, `time_unit` MONTHLY, exactly 3 notifications (ACTUAL above 80%, ACTUAL above 100% and FORECASTED above 100%, each with `GREATER_THAN`, `PERCENTAGE` and `budget_email` as the only subscriber) and `include_credit` false (run `creates_state_bucket_and_budget` in `bootstrap/tests/bootstrap.tftest.hcl`).
- [ ] `terraform test` in `bootstrap/` sets a placeholder value for `budget_email`. No real address is committed.
- [ ] `node --test` in `app/` (`app/test/backend-config.test.js`): the `backend "s3"` blocks of `bootstrap/terraform.tf` (the commented block), `envs/dev/terraform.tf` and `envs/prod/terraform.tf` set only `key`, `region` and `use_lockfile`, and no `encrypt`, `kms_key_id` or `sse_customer_key`.
- [ ] `bootstrap/.terraform.lock.hcl` has hashes for `windows_amd64` and `linux_amd64`.
- [ ] The engineer runs `terraform apply` in `bootstrap/`. The S3 console shows the state bucket with versioning, default encryption, all public access blocked, and a bucket policy with `DenyInsecureTransport` and `DenyAccessPoints`.
- [ ] After `terraform init -migrate-state`, `terraform state list` works, and the state object is at `bootstrap/terraform.tfstate` in the bucket.
- [ ] After the state move, the read-only `aws s3api head-object` on `bootstrap/terraform.tfstate` shows `ServerSideEncryption` `aws:kms` and `BucketKeyEnabled` `True` (`docs/evidence/task-16.md`, "State encryption check").
- [ ] Lock demo: terminal 1 runs `terraform apply -var="monthly_budget_usd=25"` and waits at the confirmation prompt. The `-var` gives the plan one in-place change; without a change, a deployed bootstrap prints `No changes.` and holds no lock (`docs/runbook.md`, "Verify state locking (Task 2)"). Terminal 2 runs `terraform plan` and gets "Error acquiring the state lock".
- [ ] During the lock demo, the bucket contains `bootstrap/terraform.tfstate.tflock`. Terminal 1 then answers "no".
- [ ] The budget `devop2-bootstrap-monthly-budget` appears on the Budgets page of the AWS Billing console, with the three alerts.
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
