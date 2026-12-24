# Evidence: Task 2 - secure state bucket, bootstrap layer, budget

Mask the 12-digit account ID (for example `1234********`) before committing this file.

## Local checks

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
(paste the Summary section)
```

## Bootstrap apply

```text
> terraform plan -out=tfplan
(paste the "Plan:" line)

> terraform apply tfplan
(paste the "Apply complete!" line)

> terraform output -raw state_bucket_name
```

## Bucket settings (console screenshots or CLI output)

- [ ] Bucket Versioning: Enabled
- [ ] Default encryption: SSE-KMS, Bucket Key enabled
- [ ] Block all public access: On
- [ ] Object Ownership: Bucket owner enforced
- [ ] Bucket policy contains `DenyInsecureTransport` and `DenyAccessPoints`

## State migration

```text
> terraform init -migrate-state -backend-config=backend.hcl
(paste the output)

> terraform state list
```

## State lock

```text
(terminal 2: paste the "Error acquiring the state lock" message)
```

- [ ] `bootstrap/terraform.tfstate.tflock` visible in the bucket while terminal 1 waits

## Budget

- [ ] `devop2-bootstrap-monthly-budget` visible in Billing and Cost Management, Budgets: 20 USD, three alerts: 80% of actual cost, 100% of actual cost and 100% of forecasted cost

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] The description contains `Closes #<issue>`
