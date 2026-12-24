# Evidence: Task 16 - documentation, evidence and cleanup

Mask the 12-digit account ID (for example `1234********`) before committing this file. Resource ARNs, the key ID in the output of `head-object` and the role ARNs contain it; the queries below print names, IDs and tags only. Never paste an email address, a secret or the value of `PLAN_ENCRYPTION_KEY`.

## Local checks

Paste the Summary section of the last full run on this branch (no `-Skip*` switches). Run it again before you open the pull request.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
(paste the Summary section)
```

- [ ] The Summary has the line `PASS  markdown links`
- [ ] The Summary has the line `PASS  compare envs (dev, prod)` (Task 11)

## Links step fails on a broken link

Run by the tech lead during Task 16.

The step is `markdown links` in `scripts/check.ps1`, function `Get-BrokenMarkdownLink`:

- It takes the list of tracked files from `git ls-files` and checks every tracked `.md` file in the repository. A file that Git ignores is not checked. A link to an ignored or untracked file fails, because that file does not exist on GitHub or in CI.
- It skips URLs (any target that starts with a scheme, such as `https:` or `mailto:`), in-page anchors (`#...`), targets that contain `<` (template placeholders such as `<link>`), fenced code blocks and inline code.
- It removes the `#anchor` and `?query` parts and decodes `%XX` escapes before it resolves the path. Anchors are not checked.
- It resolves the path relative to the file; a target that starts with `/` is relative to the repository root. A path that leaves the repository fails. A link to a folder passes when Git tracks at least one file in that folder.
- Each broken link prints as `<file>:<line>: <target>`, and the step ends as FAIL with exit code 1.

| Run | Input | Result |
|---|---|---|
| Tracked file `docs/team.md` with 3 lines added at the end, 2026-12-22 | `[demo missing](missing-file.md)`, `[demo outside](../../outside.md)`, `[demo ignored](../.terraform/tl-57.md)` (a file that exists on disk in a folder that Git ignores) | 3 of 3 reported: `docs/team.md:167: missing-file.md`, `docs/team.md:168: ../../outside.md`, `docs/team.md:169: ../.terraform/tl-57.md`; Summary `FAIL  markdown links`, exit code 1 |
| Real repository | every tracked `.md` file | 0 broken links; step PASS |

- [x] The step failed on each bad link and named the file and the line (tech lead)
- [x] The 3 lines were removed by writing back the original bytes of `docs/team.md`; `git status --short` printed nothing (tech lead)
- [ ] CI: the log of job `checks` on the pull request of this task shows `PASS  markdown links` in the Summary (owner)

## Documentation review

- [ ] README: every row of "Problems this project solves" has at least one link to a file in `docs/evidence/`, as mapped in `docs/backlog/task-16.md`
- [ ] README: the status line, the roadmap and the section "Documentation" match the finished state; Task 17 is shown as optional and not done
- [ ] `docs/architecture.md` exists and covers the components by layer, the six flows, the security layers, the dev and prod differences and the ADR links, in English and ASCII only
- [ ] Every ADR in `docs/adr/` has Date, Status, Context, Decision, Consequences and Alternatives considered (ADR 0001)
- [ ] ADR 0007: every row is still true and its inline skip exists in the code; the rows that say "Remove when: Task 17" remain
- [ ] `docs/runbook.md`: every section marked "(Task NN)" has content; no heading is empty
- [ ] `docs/runbook.md`, "Rollback (Task 16)": the app release, an infrastructure change, a failed instance refresh and the state, each with its risks
- [ ] `docs/runbook.md`, "A deployment job was cancelled or timed out (Task 16)": never cancel a running `deploy-dev` or `deploy-prod`; what a cancel or a timeout leaves behind (the lock object of the environment, and resources that exist in AWS but not in the state); the recovery steps
- [ ] `docs/runbook.md`: the KMS key stays after the cleanup, and the runbook says how to schedule its deletion, how to cancel it and what stops working
- [ ] `docs/cost-estimate.md`: sections 2-7 are filled in; every price has a source and a date, or "to verify"; sections 4 and 7 have the real numbers from Cost Explorer
- [ ] No committed file links to a file that Git ignores (the `markdown links` step checks this)

## Evidence files

Tick each file when the owner has filled it (not only the template).

| Task | File | Filled |
|---|---|---|
| 1 | `docs/evidence/task-01.md` | [ ] |
| 2 | `docs/evidence/task-02.md` | [ ] |
| 3 | `docs/evidence/task-03.md` | [ ] |
| 4 | `docs/evidence/task-04.md` | [ ] |
| 5 | `docs/evidence/task-05.md` | [ ] |
| 6 | `docs/evidence/task-06.md` | [ ] |
| 7 | `docs/evidence/task-07.md` | [ ] |
| 8 | `docs/evidence/task-08.md` | [ ] |
| 9 | `docs/evidence/task-09.md` | [ ] |
| 10 | `docs/evidence/task-10.md` | [ ] |
| 11 | `docs/evidence/task-11.md` | [ ] |
| 12 | `docs/evidence/task-12.md` | [ ] |
| 13 | `docs/evidence/task-13.md` | [ ] |
| 14 | `docs/evidence/task-14.md` | [ ] |
| 15 | `docs/evidence/task-15.md` | [ ] |

## Real cost

Cost Explorer, **Group by** tag `Environment`, monthly, for every month of the project. Cost Explorer shows the cost before credits when the filter excludes credits (setting name to verify in the console).

| Month | bootstrap | dev | prod | No tag | Total (USD) |
|---|---|---|---|---|---|
| | | | | | |

- [ ] Screenshot of the Cost Explorer report
- [ ] The numbers are copied into `docs/cost-estimate.md`, sections 4 and 7

## Owner's checklist: main steps in order

The tech lead keeps the owner's full checklist outside the repository. This table summarises its main steps, in order, so a reader can see how the evidence files were produced. Tick a row when it is done.

All AWS work runs once, at the end of the project, on the final code of `main`. The plans therefore show other resource counts than the learning note of each task, which describes the code of that task. Record the real counts in "Resource counts" below.

| # | Step | Evidence | Done |
|---|---|---|---|
| 1 | Machine setup: update the user `.kiro` path in `.kiro/hooks/guard-config.json` for this machine; create the Kiro permissions file `~/.kiro/settings/permissions.yaml` from `agent-kit/kiro/permissions.yaml`; install the Session Manager plugin and k6; sign in with `aws login --profile devop2` (`aws sts get-caller-identity` shows `user/devop2-admin`) and `gh auth login` | `docs/evidence/task-01.md` (caller identity, masked) | [ ] |
| 2 | GitHub code first: turn on secret scanning and push protection; create the issues with `scripts/create-task-issues.ps1` (first with `-WhatIf`); push `chore/agent-team`, open its pull request and merge it, then each task branch in task order, one pull request each with `Closes #<issue>`, all merged with "Create a merge commit"; then create the ruleset of `main` (pull request required, check `checks` required, no force push, no deletion); create branch `task-16-evidence` from `main`, and fill every evidence file only on that branch | the "Pull request" section of each evidence file | [ ] |
| 3 | Account (on branch `task-16-evidence`): fill the Task 1 evidence; check the vCPU quota `L-1216C47A` (below 32, ask for 32: a prod instance refresh at `max_size` 6 runs up to 12 t3.small instances); check read-only for leftovers from the old machine | `docs/evidence/task-01.md`; this file, "Leftover check" | [ ] |
| 4 | Bootstrap from `main`: set `TF_VAR_budget_email` and `TF_VAR_alert_email`; first terraform apply of `bootstrap/` with local state; write `bootstrap/backend.hcl` and uncomment the `backend "s3"` block (`docs/runbook.md`, "Bootstrap and state migration (Task 2)"); move the state with `terraform init -migrate-state -backend-config=backend.hcl` and delete the local state files; check `ServerSideEncryption` of the state object; confirm the SNS subscription, by the link in the email or, safer, with the AWS CLI and `--authenticate-on-unsubscribe true`, so that unsubscribing needs AWS credentials (`docs/runbook.md`, "Confirm the email subscription"); demo the state lock; write `backend.hcl` in `envs/dev` and `envs/prod` | `docs/evidence/task-02.md`; `docs/evidence/task-12.md` (subscription); this file, "State encryption check" | [ ] |
| 5 | GitHub settings for CI/CD, in this order (`docs/runbook.md`, "CI plans for pull requests (Task 13)" and "CD deployments (Task 14)"): first the repository secrets `AWS_PLAN_ROLE_ARN`, `AWS_APPLY_DEV_ROLE_ARN`, `AWS_APPLY_PROD_ROLE_ARN` (from the outputs of `bootstrap/`; GitHub never shows a secret value again) and `PLAN_ENCRYPTION_KEY`; then the environments `dev` and `prod`, both limited to `main`, `prod` with Required reviewers and "Prevent self-review" off; then the repository variables `DEV_AUTO_APPLY` = `false` and, last, `TF_STATE_BUCKET`, which switches the CI, CD and drift jobs on. A job that starts before its secret exists fails at **Configure AWS credentials**, and a run that references a missing environment creates it without protection rules | `docs/evidence/task-13.md`, `docs/evidence/task-14.md` | [ ] |
| 6 | dev sessions for Tasks 3-10 and 12: deploy dev, run the console checks, the drills (Task 10) and the alarm drill (Task 12), fill the evidence, tear down at the end of each session | `docs/evidence/task-03.md` to `task-10.md`, `task-12.md` | [ ] |
| 7 | CI/CD and prod: plan in a pull request and a pull request with a `terraform fmt` error that cannot merge (Task 13); `DEV_AUTO_APPLY` = `true`, a merge, then a manual CD run with the prod approval (Task 14); prod checks (Task 11); drift demo (Task 15); then `DEV_AUTO_APPLY` = `false` and tear down prod, then dev. Never cancel a running `deploy-dev` or `deploy-prod`; after a cancel or a timeout, follow `docs/runbook.md`, "A deployment job was cancelled or timed out (Task 16)", before anything else runs Terraform in that environment | `docs/evidence/task-11.md`, `task-13.md` to `task-15.md`; this file, "Final cleanup" | [ ] |
| 8 | Cost: activate the cost allocation tags at least 24 hours after the first deployment that uses them (Task 12); the next day, read the real cost in Cost Explorer | `docs/evidence/task-12.md`; this file, "Real cost" | [ ] |
| 9 | Final cleanup checks; the evidence pull request from branch `task-16-evidence`; keep `bootstrap/` and the KMS key | this file, "Final cleanup" and "Pull request" | [ ] |

### Resource counts

Full plans of the final code, counted by the tech lead with the mock provider, and the real `Plan:` lines.

| Root | Mock count | Real "Plan:" line |
|---|---|---|
| `bootstrap/` | 43 | |
| `envs/dev` | 43 | |
| `envs/prod` | 45 | |

Activating the cost allocation tags later adds 2 resources to `bootstrap/` (`docs/runbook.md`, "Activate the cost allocation tags").

### Leftover check

Step 2, before the first deployment. Read-only. Bucket names hold no account ID.

```text
> aws s3api list-buckets --prefix devop2- --query "Buckets[].Name" --output text --region ap-southeast-1
(paste the output; expected: nothing)

> aws resourcegroupstaggingapi get-resources --region ap-southeast-1 --tag-filters Key=Project,Values=devop2 --query "ResourceTagMappingList[].Tags[?Key=='Environment'].Value[]" --output text
(paste the output; expected: nothing)
```

Options: AWS CLI reference of [list-buckets](https://docs.aws.amazon.com/cli/latest/reference/s3api/list-buckets.html) (`--prefix`) and [get-resources](https://docs.aws.amazon.com/cli/latest/reference/resourcegroupstaggingapi/get-resources.html) (`--tag-filters`).

- [ ] No bucket `devop2-tfstate-*` or `devop2-artifacts-*`
- [ ] Billing and Cost Management, **Budgets**: no budget named `devop2-monthly-cost`
- [ ] No resource with the tag `Project = devop2`
- [ ] If anything exists, stop and tell the tech lead before the first deployment of `bootstrap/`

### State encryption check

Step 4, after the state move. Read-only. The query leaves out `SSEKMSKeyId`, which holds the account ID.

```text
> aws s3api head-object --bucket <state bucket name> --key bootstrap/terraform.tfstate --query "[ServerSideEncryption,BucketKeyEnabled]" --output text --region ap-southeast-1
(paste the output)
```

Fields: AWS CLI reference of [head-object](https://docs.aws.amazon.com/cli/latest/reference/s3api/head-object.html), output `ServerSideEncryption` and `BucketKeyEnabled`.

The backend blocks set no `encrypt` argument, so S3 encrypts the state and lock objects with the default encryption of the state bucket: SSE-KMS with the AWS managed key `aws/s3` and S3 Bucket Keys (`docs/runbook.md`, "Backend configuration file"; ADR 0002, "Update 2026-12-24"). Expected output: `aws:kms` and `True`.

- [ ] `ServerSideEncryption` is `aws:kms`
- [ ] `BucketKeyEnabled` is `True`

If `ServerSideEncryption` reads `AES256` (SSE-S3), the backend still sends an encryption header: tell the tech lead.

## Final cleanup

Order: stop dev deployments, tear down prod, then dev (`docs/runbook.md`, "Turn dev deployments on and off" and "Tear down prod (Task 11)"). Keep `bootstrap/`, including the KMS key.

### 1. Stop dev deployments

GitHub: **Settings**, **Secrets and variables**, **Actions**, tab **Variables**: set `DEV_AUTO_APPLY` to `false`. With `true`, the next merge rebuilds dev. Check, read-only ([gh variable get](https://cli.github.com/manual/gh_variable_get)):

```text
> gh variable get DEV_AUTO_APPLY
(paste the output; expected: false)
```

### 2. Tear down prod

Follow `docs/runbook.md`, "Tear down prod (Task 11)": the block below has the commands of its steps 1-4, and "4. Check the account" below has the checks of its step 5. A plain terraform destroy fails on the load balancer while deletion protection is on, so the protection goes off first, through a saved plan. Run `terraform state list` first: if it prints nothing, prod is already torn down; write that here and go to step 3.

```text
> $env:AWS_PROFILE = "devop2"
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\prod"
> terraform init -backend-config=backend.hcl
> terraform state list
(paste the output; if it is empty, prod is already torn down: skip to step 3)

> terraform plan -var="alb_deletion_protection=false" -out=tfplan
(paste the "Plan:" line; expected: Plan: 0 to add, 1 to change, 0 to destroy.)
> terraform apply tfplan
(paste the "Apply complete!" line)
> $lb = aws elbv2 describe-load-balancers --names devop2-prod-alb --query "LoadBalancers[0].LoadBalancerArn" --output text --region ap-southeast-1
> aws elbv2 describe-load-balancer-attributes --load-balancer-arn $lb --query "Attributes[?Key=='deletion_protection.enabled'].Value" --output text --region ap-southeast-1
(paste the output; expected: false. $lb holds the account ID: do not paste it)
> terraform destroy -var="alb_deletion_protection=false"
(paste the "Destroy complete!" line; compare the count with "Resource counts")
> terraform state list
(paste the output; it must be empty)
```

### 3. Tear down dev

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform init -backend-config=backend.hcl
> terraform destroy
(paste the "Destroy complete!" line; compare the count with "Resource counts")
> terraform state list
(paste the output; it must be empty)
```

### 4. Check the account

Every command is read-only. The tag search prints the `Environment` tag of each resource, not its ARN:

```text
> aws resourcegroupstaggingapi get-resources --region ap-southeast-1 --tag-filters Key=Project,Values=devop2 --query "ResourceTagMappingList[].Tags[?Key=='Environment'].Value[]" --output text
(paste the output; expected: only "bootstrap")
```

The tagging API searches one Region per call and returns tagged and previously tagged resources ([get-resources](https://docs.aws.amazon.com/cli/latest/reference/resourcegroupstaggingapi/get-resources.html)). Whether it still lists a deleted resource for a while, and which bootstrap resource types it returns, is to verify. If `dev` or `prod` appears, check that resource in its console before you act.

The billable resources, one by one. Each command must print nothing, except the last two, which must fail with `LoadBalancerNotFound`:

```text
> aws ec2 describe-nat-gateways --filter "Name=tag:Project,Values=devop2" "Name=state,Values=pending,available,deleting" --query "NatGateways[].[NatGatewayId,State]" --output text --region ap-southeast-1
> aws ec2 describe-addresses --filters "Name=tag:Project,Values=devop2" --query "Addresses[].[AllocationId,PublicIp]" --output text --region ap-southeast-1
> aws ec2 describe-instances --filters "Name=tag:Project,Values=devop2" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query "Reservations[].Instances[].InstanceId" --output text --region ap-southeast-1
> aws resourcegroupstaggingapi get-resources --region ap-southeast-1 --tag-filters Key=Project,Values=devop2 --resource-type-filters elasticloadbalancing:loadbalancer --query "ResourceTagMappingList[].Tags[?Key=='Environment'].Value[]" --output text
> aws elbv2 describe-load-balancers --names devop2-dev-alb --query "LoadBalancers[].LoadBalancerName" --output text --region ap-southeast-1
> aws elbv2 describe-load-balancers --names devop2-prod-alb --query "LoadBalancers[].LoadBalancerName" --output text --region ap-southeast-1
(paste the output of each command)
```

Sources: the NAT gateway, Elastic IP, instance and load balancer commands are the checks of `docs/runbook.md`, "Tear down prod (Task 11)", step 5, with the tag `Project` instead of `Environment` (filter `tag:<key>` in the AWS CLI reference of [describe-nat-gateways](https://docs.aws.amazon.com/cli/latest/reference/ec2/describe-nat-gateways.html) and [describe-addresses](https://docs.aws.amazon.com/cli/latest/reference/ec2/describe-addresses.html)). The `--query` on the two load balancer commands is added here, so that a load balancer that still exists prints its name and not its ARN. The load balancer search by tag uses `--resource-type-filters` of get-resources. A deleted NAT gateway stays visible in the `deleted` state for a while; the state filter leaves it out.

- [ ] `terraform state list` prints nothing in `envs/prod` and in `envs/dev`
- [ ] The tag search shows only `Environment = bootstrap`
- [ ] No NAT gateway, Elastic IP, running instance or load balancer with the tag `Project = devop2`
- [ ] `DEV_AUTO_APPLY` is `false`
- [ ] KMS console: the key `alias/devop2-alerts` still exists (kept on purpose; `docs/runbook.md` says how to schedule its deletion)
- [ ] The next day, Billing shows no new hourly charges for NAT gateways, load balancers or EC2

## Cost note

After the cleanup, only `bootstrap/` remains. Source: `docs/cost-estimate.md`, sections 1 and 3, which name the source of each price: the AWS price list files, checked 2026-12-17, and https://aws.amazon.com/kms/pricing/ for the KMS rows, checked 2026-12-22.

| Item | Price (USD) |
|---|---|
| S3 Standard storage, first 50 TB, per GB-month | 0.025 |
| KMS customer managed key, per month | 1.00 |
| SSM standard parameter | to verify |
| SNS topic and email subscription | to verify |
| AWS Budgets | to verify |

Expected monthly cost after the cleanup: about 1 USD plus a few cents in the first year of the key. The KMS key is most of it; the automatic key rotation raises it to 2 USD per month in the second year and 3 USD from the third (`docs/cost-estimate.md`, section 3). It stays until the owner schedules its deletion with the runbook.

## Pull request

Task 16 pull request URL:

Evidence pull request URL (branch `task-16-evidence`):

- [ ] Job `checks` is green on both
- [ ] The description of the Task 16 pull request contains `Closes #<issue>`
