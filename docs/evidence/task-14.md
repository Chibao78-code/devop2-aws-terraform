# Evidence: Task 14 - CD with production approval

Mask the 12-digit account ID (for example `1234********`) before committing this file. The ARNs of the apply roles, the boundary policy and the OIDC provider contain it. Never paste the value of `PLAN_ENCRYPTION_KEY`, a token, or the content of a decrypted plan.

## Local checks

Paste the Summary section of the last full run on this branch (no `-Skip*` switches). Run it again before you open the pull request.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
(paste the Summary section)
```

- [ ] The Summary has PASS lines for `terraform test (bootstrap)`, `terraform test (modules/app-iam)`, `terraform test (envs/dev)`, `terraform test (envs/prod)` and `checkov`

## Bootstrap plan and apply

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
> $env:TF_VAR_budget_email = "<your email>"
> $env:TF_VAR_alert_email = "<your email>"
> terraform init -backend-config=backend.hcl
(paste the "Terraform has been successfully initialized!" line)

> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected numbers: see docs/learning/task-14.md)

> terraform apply tfplan
(paste the "Apply complete!" line)
```

## IAM checks (console screenshots or CLI output)

- [ ] `devop2-workload-boundary` exists as a customer managed policy
- [ ] `devop2-ci-apply-dev`, **Trust relationships**: one subject, `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:environment:dev`, with `StringEquals`
- [ ] `devop2-ci-apply-prod`, **Trust relationships**: one subject, `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:environment:prod`, with `StringEquals`
- [ ] Each apply role has `PowerUserAccess` and the inline IAM policy, nothing else

```text
> aws iam get-role --role-name devop2-ci-apply-dev --query "Role.AssumeRolePolicyDocument.Statement[].Condition" --output json
> aws iam get-role --role-name devop2-ci-apply-prod --query "Role.AssumeRolePolicyDocument.Statement[].Condition" --output json
(paste both outputs)
```

## GitHub settings

- [ ] **Settings**, **Environments**, `dev`: exists, no required reviewer, deployment branches limited to `main`
- [ ] **Settings**, **Environments**, `prod`: Required reviewers with the owner, "Prevent self-review" off, deployment branches limited to `main`
- [ ] **Secrets and variables**, **Actions**, **Variables**: `TF_STATE_BUCKET`, `AWS_PLAN_ROLE_ARN`, `AWS_APPLY_DEV_ROLE_ARN`, `AWS_APPLY_PROD_ROLE_ARN`, `DEV_AUTO_APPLY` (screenshot with the ARN values cut out)
- [ ] **Secrets**: `PLAN_ENCRYPTION_KEY` exists (GitHub never shows the value)

## Merge to main with DEV_AUTO_APPLY = true

Set `DEV_AUTO_APPLY` to `true`, then merge the pull request with "Create a merge commit". prod has not been built yet, so its state is empty.

URL of the `cd.yml` run:

- [ ] `apply-dev` ran in the `dev` environment (the run page shows the deployment)
- [ ] The log of `apply-dev` ends with an "Apply complete!" line: ___
- [ ] The log and the job summary contain no unmasked account ID
- [ ] The job summary of `plan-prod` says "skipped: prod state is empty", the job is green and uploaded no artifact
- [ ] `apply-prod` is skipped, and the run asks for no review

## First prod deployment (manual run)

**Actions**, `cd.yml`, **Run workflow**, branch `main`, check `create_prod`, **Run workflow**.

URL of the manual run:

- [ ] `plan-prod` ran with the plan role and wrote the prod plan to the job summary, a full create of prod. "Plan:" line: ___
- [ ] The job summary contains no unmasked account ID

## Encrypted prod plan

Download the artifact of `plan-prod` from the page of the manual run. GitHub delivers it as a zip; expand it and look at the file inside. The workflow encrypts with `openssl enc -aes-256-cbc -pbkdf2 -salt`, which starts the file with the 8 bytes `Salted__`.

```text
> Expand-Archive -Path <downloaded zip> -DestinationPath .\plan-artifact
> Get-ChildItem .\plan-artifact | Select-Object Name, Length
(paste the output)
> [System.Text.Encoding]::ASCII.GetString((Get-Content -Path <encrypted file> -Encoding Byte -TotalCount 8))
(paste the output; expected: Salted__)
```

- [ ] The file starts with `Salted__` and is not a readable archive or plan
- [ ] Delete the `plan-artifact` folder and the downloaded zip after the check
- [ ] The artifact shows a retention of 1 day on the run page

## Approval of apply-prod

- [ ] Screenshot: `apply-prod` shows "Waiting for review" before the approval
- [ ] After **Review deployments**, **Approve and deploy**, the job log shows the download, the decryption and `terraform apply` of the saved `tfplan`, with no `terraform plan` step in this job
- [ ] The "Apply complete!" numbers equal the "Plan:" line of `plan-prod`: ___

## Merge with DEV_AUTO_APPLY = false

Leave prod running from the manual run. Set `DEV_AUTO_APPLY` to `false` (or delete it), then merge a small documentation change that does not touch prod.

- [ ] `apply-dev` is skipped
- [ ] `plan-prod` reports no changes, and `apply-prod` is skipped without asking for a review

## Teardown at the end of the session

Tear prod down with `docs/runbook.md`, "Tear down prod (Task 11)", then dev with the "End-of-session checklist".

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\prod"
> terraform destroy -var="alb_deletion_protection=false"
(paste the "Destroy complete!" line)

> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform destroy
(paste the "Destroy complete!" line)
```

- [ ] EC2 console: no load balancer and no running instance with the tag `Project = devop2`
- [ ] VPC console: no NAT gateway in the Available state
- [ ] `DEV_AUTO_APPLY` is `false`

## Cost note

Source: `docs/cost-estimate.md`, section 1 (`ap-southeast-1`, on-demand, USD). Date checked: 2026-12-17.

| Item | Price (USD) |
|---|---|
| dev while it runs, per hour (Task 9) | about 0.128 |
| prod while it runs, per hour (Task 11) | about 0.218 |

IAM, STS and GitHub environments: no charge expected (to verify). Session start: ___ End of teardown: ___ Check the real cost in Cost Explorer the next day.

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] Both `plan` jobs are green
- [ ] The description contains `Closes #<issue>`
