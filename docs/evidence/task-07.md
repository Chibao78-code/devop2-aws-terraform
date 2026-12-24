# Evidence: Task 7 - Node.js app and versioned release artifact

Mask the 12-digit account ID (for example `1234********`) before committing this file. Bucket names, object keys and the app version do not contain the account ID. The ARN of the SSM parameter and the `SSEKMSKeyId` of an object do. Never paste the value of `TF_VAR_budget_email` or `TF_VAR_alert_email`.

## Local checks

Paste the Summary section of the last full run on this branch (no `-Skip*` switches). Run it again before you open the pull request.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
(paste the Summary section)
```

- [ ] The Summary has `PASS  node --test (app)` instead of the earlier SKIP line
- [ ] The Summary has PASS lines for `terraform test (bootstrap)`, `terraform test (modules/release)` and `terraform test (envs/dev)`

## App tests

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\app"
> node --test
(paste the last lines: tests, pass, fail)
```

- [ ] `fail 0`

## Bootstrap plan and apply

`bootstrap/backend.hcl` holds the name of the state bucket, like `envs/dev/backend.hcl`. Git ignores both files (`.gitignore`). The email addresses are set for this terminal only and are never written to a file. On the final code, `bootstrap/` also needs `TF_VAR_alert_email`: the variable `alert_email` of Task 12 has no default (`bootstrap/variables.tf:42`).

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
> $env:TF_VAR_budget_email = "<your email>"
> $env:TF_VAR_alert_email = "<your email>"
> terraform init -backend-config=backend.hcl
(paste the "Terraform has been successfully initialized!" line)

> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected numbers: see docs/learning/task-07.md)
(Those numbers are for the Task 7 branch. On the final code of main, bootstrap is already deployed at this point (step 4 of the owner's checklist in docs/evidence/task-16.md), so expect "No changes."; a first plan from an empty state counts 43 (that file, "Resource counts").)

> terraform apply tfplan
(paste the "Apply complete!" line)

> terraform output artifacts_bucket_name
(paste the bucket name)
```

## Artifacts bucket and parameter (console screenshots or CLI output)

- [ ] S3: bucket `devop2-artifacts-<hex>`, with the same `<hex>` as the state bucket
- [ ] Bucket Versioning: Enabled
- [ ] Default encryption: SSE-KMS, Bucket Key enabled
- [ ] Block all public access: On
- [ ] Object Ownership: Bucket owner enforced
- [ ] Bucket policy contains `DenyInsecureTransport` and `DenyAccessPoints`
- [ ] Systems Manager, **Parameter Store**: `/devop2/artifacts-bucket-name`, type String, value equal to the bucket name

CLI alternative for the parameter. The selected fields contain no account ID; without `--query`, the output includes the ARN of the parameter.

```text
> aws ssm get-parameter --region ap-southeast-1 --name /devop2/artifacts-bucket-name --query "Parameter.[Name,Type,Value]" --output table
(paste the output)
```

## dev plan and apply

`envs/dev/backend.hcl` holds the name of the state bucket, as one line: `bucket = "<state bucket name>"`.

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform init -backend-config=backend.hcl
(paste the "Terraform has been successfully initialized!" line)

> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected numbers: see docs/learning/task-07.md)
(Those numbers are for the Task 7 branch. On the final code of main expect "Plan: 43 to add, 0 to change, 0 to destroy." while the dev state is empty (docs/evidence/task-16.md, "Resource counts"), or "No changes." when dev is already deployed.)

> terraform apply tfplan
(paste the "Apply complete!" line)

> terraform output app_version
> terraform output artifact_key
(paste both values)

> terraform plan
(paste the "No changes." line)
```

- [ ] `artifact_key` has the form `app/dev/app-<12 hex characters>.zip`, and the 12 characters equal `app_version`
- [ ] The second plan reports no changes, so the version is stable on this machine

## Artifact checks

```text
> $bucket = aws ssm get-parameter --region ap-southeast-1 --name /devop2/artifacts-bucket-name --query "Parameter.Value" --output text
> $key = terraform output -raw artifact_key
> aws s3api head-object --region ap-southeast-1 --bucket $bucket --key $key --query "[ContentLength,ServerSideEncryption]" --output text
(paste the output: the size in bytes and the encryption)
```

- [ ] The object exists, and its encryption is `aws:kms`
- [ ] The S3 console shows the object under `app/dev/` in the artifacts bucket

List the content of the local zip, which `terraform plan` wrote into `envs/dev/build/`:

```text
> Add-Type -AssemblyName System.IO.Compression.FileSystem
> $version = terraform output -raw app_version
> $zip = [System.IO.Compression.ZipFile]::OpenRead((Resolve-Path ".\build\app-$version.zip").Path)
> $zip.Entries.FullName
> $zip.Dispose()
(paste the list)
```

- [ ] The list contains `server.js` and `package.json`
- [ ] The list has no entry under `test/`

## Destroy at the end of the session

Destroy `envs/dev` only; `bootstrap/` stays. The teardown also deletes the artifact object, because Terraform manages it in `envs/dev`; the next apply uploads it again.

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform destroy
(paste the "Destroy complete!" line; compare the count with docs/evidence/task-16.md, "Resource counts")
```

- [ ] EC2 console, **Load balancers**: `devop2-dev-alb` is gone
- [ ] VPC console, **NAT gateways**: no NAT gateway in the Available state
- [ ] VPC console, **Elastic IPs**: no address with the tag `Project = devop2`
- [ ] On the final code: EC2 console, **Instances**: no instance with the tag `Project = devop2` in the Running state
- [ ] S3 console: the state bucket and the artifacts bucket still exist

## Cost note

Source: `docs/cost-estimate.md`, section 1 (`ap-southeast-1`, on-demand, USD). Date checked: 2026-12-17.

| Item | Price (USD) |
|---|---|
| S3 Standard storage, first 50 TB, per GB-month | 0.025 |
| Application Load Balancer, per hour | 0.0252 |
| Public IPv4 address, in use, per hour | 0.005 |
| NAT gateway, per hour | 0.059 |

The artifact is a few KB, so its storage costs a fraction of a cent per month. S3 request prices and the price of a standard SSM parameter are not in `docs/cost-estimate.md` yet (to verify). `envs/dev` costs 0.0992 USD per hour while it runs (Task 6), plus LCU and NAT data charges. On the final code, with the two t3.micro instances of Task 9, it costs about 0.128 USD per hour (`docs/cost-estimate.md`, section 2).

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] The description contains `Closes #<issue>`
