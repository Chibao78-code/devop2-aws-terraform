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

On the final code of `main`, the first deployment of `bootstrap/` (step 4 of the owner's checklist in `docs/evidence/task-16.md`) creates the roles and the boundary of this task, together with every other bootstrap resource. That first run uses local state and moves it to S3 afterwards (`docs/runbook.md`, "Bootstrap and state migration (Task 2)"); paste its lines here. The commands below are those of a later run, after the state move.

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
> $env:TF_VAR_budget_email = "<your email>"
> $env:TF_VAR_alert_email = "<your email>"
> terraform init -backend-config=backend.hcl
(paste the "Terraform has been successfully initialized!" line)

> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected on the final code of main: "Plan: 43 to add, 0 to change, 0 to destroy." for the first deployment, the mock count in docs/evidence/task-16.md, "Resource counts"; "No changes." for a later run. docs/learning/task-14.md gives the numbers of the Task 14 branch.)

> terraform apply tfplan
(paste the "Apply complete!" line)
```

## IAM checks (console screenshots or CLI output)

- [ ] `devop2-workload-boundary` exists as a customer managed policy
- [ ] `devop2-ci-apply-dev`, **Trust relationships**: one subject, `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:environment:dev`, with `StringEquals`
- [ ] `devop2-ci-apply-prod`, **Trust relationships**: one subject, `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:environment:prod`, with `StringEquals`
- [ ] Each apply role has `PowerUserAccess` as its only managed policy, and exactly the three inline policies that `bootstrap/` defines: `manage-workload-roles`, `terraform-state` and `protect-bootstrap`

```text
> aws iam get-role --role-name devop2-ci-apply-dev --query "Role.AssumeRolePolicyDocument.Statement[].Condition" --output json
> aws iam get-role --role-name devop2-ci-apply-prod --query "Role.AssumeRolePolicyDocument.Statement[].Condition" --output json
(paste both outputs)
```

## Deployment roles and bootstrap resources (policy simulation)

The deployment roles must not change the bootstrap resources (bucket settings of the state and artifacts buckets, the alerts KMS key and topic `devop2-alerts`, the SSM parameter, the budget, the OIDC provider and the roles `devop2-ci-*`), but must still write releases under `app/<env>/*`. The policy simulator shows both without changing anything.

All commands below are read-only. `$roleArn` holds the account ID, so do not paste the variable or the full command line unmasked. The `--query` selects only the resource ARNs, which contain the bucket names but no account ID, and the decisions. Run them in `bootstrap/` after the apply above, because `terraform output` reads the bootstrap state.

```text
> $roleArn = aws iam get-role --role-name devop2-ci-apply-prod --query "Role.Arn" --output text
> $stateBucket = terraform output -raw state_bucket_name
> $artifactsBucket = aws ssm get-parameter --region ap-southeast-1 --name /devop2/artifacts-bucket-name --query "Parameter.Value" --output text

> aws iam simulate-principal-policy --policy-source-arn $roleArn --action-names s3:PutBucketPolicy --resource-arns "arn:aws:s3:::$stateBucket" "arn:aws:s3:::$artifactsBucket" --query "EvaluationResults[].ResourceSpecificResults[].[EvalResourceName,EvalResourceDecision]" --output table
(paste the table)

> aws iam simulate-principal-policy --policy-source-arn $roleArn --action-names s3:PutObject --resource-arns "arn:aws:s3:::$artifactsBucket/app/prod/app-test.zip" --query "EvaluationResults[].ResourceSpecificResults[].[EvalResourceName,EvalResourceDecision]" --output table
(paste the table)
```

- [ ] `s3:PutBucketPolicy` on the state bucket: `explicitDeny`
- [ ] `s3:PutBucketPolicy` on the artifacts bucket: `explicitDeny`
- [ ] `s3:PutObject` under `app/prod/` of the artifacts bucket: `allowed`
- [ ] The pasted output contains no unmasked account ID

The simulator evaluates the identity policies of the role only; the object does not need to exist ([AWS CLI reference](https://docs.aws.amazon.com/cli/latest/reference/iam/simulate-principal-policy.html)).

## GitHub settings

`docs/runbook.md`, "CD deployments (Task 14)", "One-time setup". The role ARNs hold the account ID, so they are repository secrets: the runner prints the inputs of every step at the top of its public log and masks a secret there, not a variable. The variable `TF_STATE_BUCKET` switches the jobs on, because a job condition cannot read secrets; the secrets must exist before it.

- [ ] **Settings**, **Environments**, `dev`: exists, no required reviewer, deployment branches limited to `main`
- [ ] **Settings**, **Environments**, `prod`: Required reviewers with the owner, "Prevent self-review" off, deployment branches limited to `main`
- [ ] **Secrets and variables**, **Actions**, tab **Variables**: only `TF_STATE_BUCKET` and `DEV_AUTO_APPLY`, and no `AWS_*_ROLE_ARN` variable (screenshot)
- [ ] Tab **Secrets**: `AWS_PLAN_ROLE_ARN`, `AWS_APPLY_DEV_ROLE_ARN`, `AWS_APPLY_PROD_ROLE_ARN` and `PLAN_ENCRYPTION_KEY` (screenshot; GitHub shows the names only and never a value)

## Merge to main with DEV_AUTO_APPLY = true

Set `DEV_AUTO_APPLY` to `true`, then merge the pull request with "Create a merge commit". prod has not been built yet, so its state is empty.

URL of the `cd.yml` run:

- [ ] `deploy-dev` ran in the `dev` environment (the run page shows the deployment)
- [ ] The inputs at the top of each **Configure AWS credentials** step, in `deploy-dev` and in `plan-prod`, show `role-to-assume: ***`, not the ARN
- [ ] The log of `deploy-dev` ends with an "Apply complete!" line: ___
- [ ] The log and the job summary contain no unmasked account ID
- [ ] The job summary of `plan-prod` says "skipped: prod state is empty", the job is green and uploaded no artifact
- [ ] `deploy-prod` is skipped, and the run asks for no review

## First prod deployment (manual run)

Two manual runs on `main` show that the result of `deploy-dev` decides whether prod is planned, and that a skipped `deploy-dev` no longer skips the prod jobs (QA finding R14-01 in `docs/qa/review-task-14.md`). In `.github/workflows/cd.yml`, the `if` of `plan-prod` starts with `!cancelled()` and needs a `deploy-dev` result of `success` or `skipped`, so a failed `deploy-dev` stops it. The `if` of `deploy-prod` starts with `!cancelled()` and checks only its direct need: `plan-prod` succeeded and its output `has_changes` is `true`.

To start a run: **Actions**, **CD**, **Run workflow**, branch `main`, **Run workflow**. The workflow has no input: a manual run plans prod even when the prod state is empty. The same steps rebuild prod after a teardown.

**Run 1: deploy-dev fails.** `DEV_AUTO_APPLY` is still `true` from the previous section. In **Settings**, **Secrets and variables**, **Actions**, tab **Secrets**, edit the secret `AWS_APPLY_DEV_ROLE_ARN`. GitHub never shows the old value, so type the new value in full: paste the whole output of `terraform output -raw ci_apply_dev_role_arn` (in `bootstrap/`), then add `-missing` at its end, so it names a role that does not exist, and save. Do not paste the ARN here or into a file. Start a manual run. `deploy-dev` is expected to fail at "Configure AWS credentials", before `terraform init`, so nothing changes in AWS. Prod is still empty, so a `plan-prod` that ran by mistake would plan a full create; if `deploy-prod` then asks for a review, reject it.

URL of run 1:

- [ ] `deploy-dev` failed, and `plan-prod` did not run (skipped, no prod plan, no artifact); `deploy-prod` is skipped and the run asks for no review
- [ ] The secret `AWS_APPLY_DEV_ROLE_ARN` is back to its real value: the plain output of `terraform output -raw ci_apply_dev_role_arn` was pasted again and saved over the `-missing` value. GitHub cannot show it; the next `deploy-dev` that passes **Configure AWS credentials** proves it

**Run 2: DEV_AUTO_APPLY off, first prod deployment.** Set `DEV_AUTO_APPLY` to `false`, or delete it, then start a manual run. This run builds prod; the next two sections use it.

URL of run 2:

- [ ] `DEV_AUTO_APPLY` was `false` or not set when the run started
- [ ] `deploy-dev` is skipped
- [ ] `plan-prod` still ran with the plan role and wrote the prod plan to the job summary, a full create of prod. "Plan:" line: ___
- [ ] `deploy-prod` shows "Waiting for review". If it shows "Skipped" instead, stop and report: R14-01 is not fixed
- [ ] The job summary contains no unmasked account ID

## Encrypted prod plan

Download the artifact of `plan-prod` from the page of run 2. GitHub delivers it as a zip; expand it and look at the file inside. The workflow encrypts with `openssl enc -aes-256-cbc -pbkdf2 -salt`, which starts the file with the 8 bytes `Salted__`.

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

## Approval of deploy-prod

- [ ] Screenshot: `deploy-prod` shows "Waiting for review" before the approval
- [ ] After **Review deployments**, **Approve and deploy**, the job log shows the download, the decryption and `terraform apply` of the saved `tfplan`, with no `terraform plan` step in this job
- [ ] The inputs at the top of the **Configure AWS credentials** step of `deploy-prod` show `role-to-assume: ***`
- [ ] The "Apply complete!" numbers equal the "Plan:" line of `plan-prod`: ___
- [ ] Nobody cancelled the run while `deploy-dev` or `deploy-prod` was running, and neither job reached its `timeout-minutes` of 60 (`docs/runbook.md`, "A deployment job was cancelled or timed out (Task 16)"). If one was cancelled or timed out, follow that section before anything else runs Terraform in that environment, and record it here

## Merge with DEV_AUTO_APPLY = false

Leave prod running from run 2. Keep `DEV_AUTO_APPLY` at `false` (or not set), then merge a small documentation change that does not touch prod.

- [ ] `deploy-dev` is skipped
- [ ] `plan-prod` reports no changes, and `deploy-prod` is skipped without asking for a review

## Teardown at the end of the session

Order: stop dev deployments, tear down prod, then dev (`docs/runbook.md`, "Turn dev deployments on and off", "Tear down prod (Task 11)" and "End-of-session checklist").

**1. Stop dev deployments.** GitHub, **Settings**, **Secrets and variables**, **Actions**, tab **Variables**: set `DEV_AUTO_APPLY` to `false` before the teardown of dev. With `true`, the next merge rebuilds dev.

**2. Tear down prod.** Follow `docs/runbook.md`, "Tear down prod (Task 11)", steps 1-5. prod keeps deletion protection on for `devop2-prod-alb`, so a plain terraform destroy deletes part of prod and then fails on the load balancer, which still bills. The block below repeats the commands of steps 1-4 of the runbook: sign in and initialize (1), turn the protection off through a saved plan (2), check that it is off (3), then tear down with the same override (4).

```text
> $env:AWS_PROFILE = "devop2"
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\prod"
> terraform init -backend-config=backend.hcl

> terraform plan -var="alb_deletion_protection=false" -out=tfplan
(paste the "Plan:" line; expected: Plan: 0 to add, 1 to change, 0 to destroy. Stop if anything else changes)
> terraform apply tfplan
(paste the "Apply complete!" line)

> $lb = aws elbv2 describe-load-balancers --names devop2-prod-alb --query "LoadBalancers[0].LoadBalancerArn" --output text --region ap-southeast-1
> aws elbv2 describe-load-balancer-attributes --load-balancer-arn $lb --query "Attributes[?Key=='deletion_protection.enabled'].Value" --output text --region ap-southeast-1
(paste the output; expected: false. $lb holds the account ID: do not paste it)

> terraform destroy -var="alb_deletion_protection=false"
(paste the "Destroy complete!" line; expected: Resources: 45 destroyed.)
```

Step 5 of the runbook: run its read-only checks that nothing of prod is left. Each prints nothing, except the load balancer command, which fails with `LoadBalancerNotFound`.

**3. Tear down dev.**

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform init -backend-config=backend.hcl
> terraform destroy
(paste the "Destroy complete!" line; compare the count with docs/evidence/task-16.md, "Resource counts")
```

- [ ] `DEV_AUTO_APPLY` was `false` before the teardown of dev
- [ ] The deletion protection of `devop2-prod-alb` read `false` before the teardown of prod
- [ ] The checks of step 5 of the runbook found nothing of prod
- [ ] EC2 console: no load balancer and no running instance with the tag `Project = devop2`
- [ ] VPC console: no NAT gateway in the Available state

## Cost note

Source: `docs/cost-estimate.md`, sections 1 and 2 (`ap-southeast-1`, on-demand, USD). Date checked: 2026-12-17.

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
