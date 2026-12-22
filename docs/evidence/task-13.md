# Evidence: Task 13 - CI for pull requests with OIDC

Mask the 12-digit account ID (for example `1234********`) before committing this file. The ARNs of the OIDC provider and the plan role contain it, and so does the `Account` field of `aws sts get-caller-identity`. The subject prefix `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476` holds the GitHub owner and repository IDs, which are public, and no account ID. Never paste a token or the content of the AWS credentials.

## Local checks

Paste the Summary section of the last full run on this branch (no `-Skip*` switches). Run it again before you open the pull request.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
(paste the Summary section)
```

- [ ] The Summary has PASS lines for `terraform test (bootstrap)` and `checkov`

## Bootstrap plan and apply

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
> $env:TF_VAR_budget_email = "<your email>"
> $env:TF_VAR_alert_email = "<your email>"
> terraform init -backend-config=backend.hcl
(paste the "Terraform has been successfully initialized!" line)

> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected numbers: see docs/learning/task-13.md)

> terraform apply tfplan
(paste the "Apply complete!" line)
```

## IAM checks (console screenshots or CLI output)

- [ ] IAM, **Identity providers**: `token.actions.githubusercontent.com`, audience `sts.amazonaws.com`
- [ ] IAM, **Roles**, `devop2-ci-plan`, **Permissions**: `ReadOnlyAccess` and the inline lock policy, nothing else
- [ ] **Trust relationships**: one statement with `StringEquals`, the audience `sts.amazonaws.com` and exactly these two subjects:
  - `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:pull_request`
  - `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:ref:refs/heads/main`
- [ ] No `StringLike` and no `*` in the trust policy

CLI alternative. The query prints the conditions only, without the provider ARN:

```text
> aws iam get-role --role-name devop2-ci-plan --query "Role.AssumeRolePolicyDocument.Statement[].Condition" --output json
(paste the output)
```

## Repository variables

In GitHub: **Settings**, **Secrets and variables**, **Actions**, **Variables**.

| Variable | Value |
|---|---|
| `TF_STATE_BUCKET` | the state bucket name (no account ID) |
| `AWS_PLAN_ROLE_ARN` | from `terraform output -raw ci_plan_role_arn` (do not paste it here) |

- [ ] Screenshot of the variables page with the value of `AWS_PLAN_ROLE_ARN` hidden or cut out

## Pull request before the variables

If the pull request was opened before the variables existed:

- [ ] `checks` is green and `plan` is skipped

## Pull request plans

After the variables are set, run the workflow again (push a commit or re-run the jobs).

- [ ] Two `plan` runs: `dev` and `prod`, both green
- [ ] Each job summary shows the plan in a collapsible block, ending with a "Plan:" line or "No changes."
- [ ] A search of each job summary and log for the 12-digit account ID finds nothing (write here only "not found")
- [ ] The log of the credentials step shows the role session, with the account ID masked

```text
(paste the "Plan:" line of each summary)
dev:
prod:
```

## A pull request with a terraform fmt error cannot be merged

Open a second pull request that changes the indentation of one line in a `.tf` file. Close it without merging after the screenshot.

- [ ] `checks` fails at `terraform fmt -check -recursive`
- [ ] The ruleset of `main` lists `checks` as the only required check; `plan` is not required
- [ ] Screenshot of the merge box: merging is blocked because the required check `checks` failed
- [ ] The pull request is closed without merging

URL of the demo pull request:

## ADR

- [ ] `docs/adr/0005-*.md` exists, with Status Accepted, the two subjects and the alternatives

## Cost note

IAM roles, the OIDC provider and AWS STS calls: no charge expected (to verify in the IAM documentation). GitHub-hosted standard runners for public repositories: free (to verify on the GitHub Actions billing page). The plan role cannot create resources, so a pull request adds no hourly AWS cost.

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] Both `plan` jobs are green
- [ ] The description contains `Closes #<issue>`
