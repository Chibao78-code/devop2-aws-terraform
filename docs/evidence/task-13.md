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
(Those numbers are for the Task 13 branch. On the final code of main, bootstrap is already deployed at this point (step 4 of the owner's checklist in docs/evidence/task-16.md), so expect "No changes."; a first plan from an empty state counts 43 (that file, "Resource counts").)

> terraform apply tfplan
(paste the "Apply complete!" line)
```

## IAM checks (console screenshots or CLI output)

- [ ] IAM, **Identity providers**: `token.actions.githubusercontent.com`, audience `sts.amazonaws.com`
- [ ] IAM, **Roles**, `devop2-ci-plan`, **Permissions**: the AWS managed policy `ReadOnlyAccess` and two inline policies, `terraform-state-lock` and `deny-bootstrap-state`, nothing else
- [ ] **Trust relationships**: one statement with `StringEquals`, the audience `sts.amazonaws.com` and exactly these two subjects:
  - `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:pull_request`
  - `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:ref:refs/heads/main`
- [ ] No `StringLike` and no `*` in the trust policy

The policies of the role on the final code: `bootstrap/main.tf:281-284` attaches `ReadOnlyAccess`; `:296-297` is the inline policy `terraform-state-lock` (list the state bucket, read the dev and prod state, write and delete their lock objects; `plan-prod` of Task 14 takes the lock of prod with this role, while the plans of pull requests and of the drift check take none); `:326-327` is the inline policy `deny-bootstrap-state` (Deny on the objects under `bootstrap/` of the state bucket, whose state holds the email addresses); `:340-351` keep only these policies on the role (`aws_iam_role_policy_attachments_exclusive.ci_plan` and `aws_iam_role_policies_exclusive.ci_plan`).

CLI alternative. The query prints the conditions only, without the provider ARN:

```text
> aws iam get-role --role-name devop2-ci-plan --query "Role.AssumeRolePolicyDocument.Statement[].Condition" --output json
(paste the output)
```

## Repository secret and variable

In GitHub: **Settings**, **Secrets and variables**, **Actions** (`docs/runbook.md`, "CI plans for pull requests (Task 13)"). Create the secret first, then the variable: the variable `TF_STATE_BUCKET` switches the job `plan` on, and a job that starts while the secret is missing fails at **Configure AWS credentials**. The role ARN holds the account ID, and the runner prints the inputs of every step at the top of its public log, where GitHub masks a secret but prints a variable as it is; so the ARN is a secret. The bucket name holds no account ID, so it stays a variable.

| Order | Tab | Name | Value |
|---|---|---|---|
| 1 | **Secrets**, **New repository secret** | `AWS_PLAN_ROLE_ARN` | `terraform output -raw ci_plan_role_arn` in `bootstrap/`, copied straight from the terminal into the form (do not paste it here or into a file) |
| 2 | **Variables**, **New repository variable** | `TF_STATE_BUCKET` | `terraform output -raw state_bucket_name` in `bootstrap/` (no account ID) |

- [ ] The secret `AWS_PLAN_ROLE_ARN` was created before the variable `TF_STATE_BUCKET`
- [ ] Screenshot of the **Secrets** tab: `AWS_PLAN_ROLE_ARN` is listed (GitHub shows the name only, never the value)
- [ ] Screenshot of the **Variables** tab: `TF_STATE_BUCKET` is listed, and there is no `AWS_*_ROLE_ARN` variable

## Pull request before the variable

If the pull request was opened before the variable `TF_STATE_BUCKET` existed:

- [ ] `checks` is green and `plan` is skipped

## Pull request plans

After the secret and the variable are set, run the workflow again (push a commit or re-run the jobs).

- [ ] Two `plan` runs: `dev` and `prod`, both green
- [ ] Each job summary shows the plan in a collapsible block, ending with a "Plan:" line or "No changes."
- [ ] A search of each job summary and log for the 12-digit account ID finds nothing (write here only "not found")
- [ ] The inputs at the top of the log of the step **Configure AWS credentials** show `role-to-assume: ***`, not the ARN
- [ ] The same log shows the role session, with the account ID masked

```text
(paste the "Plan:" line of each summary)
(On the final code of main, while the states are empty: dev "Plan: 43 to add, 0 to change, 0 to destroy." and prod "Plan: 45 to add, 0 to change, 0 to destroy." (docs/evidence/task-16.md, "Resource counts"); "No changes." for an environment that is deployed.)
dev:
prod:
```

## CloudTrail: the role assumption of a plan run

After the first green `plan` runs, check that AWS STS recorded the OIDC exchange (ADR 0005, "Consequences"). CloudTrail **Event history** shows management events of the last 90 days without a trail, at no charge. Each `plan` job (`dev` and `prod`) calls `AssumeRoleWithWebIdentity` once, so one workflow run gives two events.

CloudTrail console, **Event history**, Region `ap-southeast-1` (the Region of the credentials step; whether the event is listed in that Region: to verify), **Lookup attributes**: **Event name** = `AssumeRoleWithWebIdentity`, time range around the run.

Before you paste anything from the event:

- Mask the 12-digit account ID everywhere. It is in `recipientAccountId`, in `resources`, and in every ARN (role, assumed role, OIDC provider, `principalId`).
- Cut out the whole `credentials` block of `responseElements` (access key ID and session token). The credentials expire after one hour at most; never paste them anyway.

The field names below come from the `AssumeRoleWithWebIdentity` example in the IAM User Guide, "Logging IAM and AWS STS API calls with AWS CloudTrail" (https://docs.aws.amazon.com/IAM/latest/UserGuide/cloudtrail-integration.html, read 2026-12-22). Whether a GitHub event uses the same fields is to verify in the first event; write the field you actually found.

| Item | Field (to verify) | Value |
|---|---|---|
| Event time, with the time zone | `eventTime` | |
| Job that made the call (`plan (dev)` or `plan (prod)`) and its start time | | |
| Role assumed: role name only | `requestParameters.roleArn` | expected `devop2-ci-plan` |
| Role session name | `requestParameters.roleSessionName` | expected `GitHubActions`, the default of the action (to verify) |
| `sub` of the token | `responseElements.subjectFromWebIdentityToken` or `userIdentity.userName` | expected `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:pull_request` |
| Audience of the token | `responseElements.audience` | expected `sts.amazonaws.com` |
| OIDC provider: host only | `userIdentity.identityProvider` or `responseElements.provider` | expected `token.actions.githubusercontent.com` |
| How AWS verified the provider certificate | `additionalEventData.identityProviderConnectionVerificationMethod` | `IAMTrustStore` or `Thumbprint` |

```text
(paste the event JSON, with the account ID masked and the credentials block removed)
```

- [ ] One event per `plan` job, at the time of the job
- [ ] The `sub` field shows exactly `<prefix>:pull_request`: this repository, no other branch, tag or environment
- [ ] The account ID is masked in every field and ARN, and the `credentials` block is removed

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
