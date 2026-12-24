# Evidence: Task 15 - drift detection

Mask the 12-digit account ID (for example `1234********`) before committing this file. CloudTrail events contain it in the `userIdentity` and resource ARNs, and the `recipientAccountId` field. Times in this file use one time zone; write it next to the first time. Scheduled runs use UTC.

## Local checks

Paste the Summary section of the last full run on this branch (no `-Skip*` switches). Run it again before you open the pull request.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
(paste the Summary section)
```

## Workflow on main

The schedule works only after the branch is merged into `main`. The job is skipped until the repository variable `TF_STATE_BUCKET` exists, and it needs the repository secret `AWS_PLAN_ROLE_ARN` for the plan role, created before the variable (`docs/evidence/task-13.md`, "Repository secret and variable"). A job condition cannot read secrets, so with the variable set and the secret missing the job runs and fails at **Configure AWS credentials**.

- [ ] Before the first run: the variable `TF_STATE_BUCKET` and the secret `AWS_PLAN_ROLE_ARN` exist (**Settings**, **Secrets and variables**, **Actions**)
- [ ] **Actions**, **Drift detection** (the `name` in `.github/workflows/drift.yml`) is listed, with the daily schedule at 01:17 UTC (`cron: "17 1 * * *"`) and **Run workflow**
- [ ] A first manual run on `main` with dev and prod torn down: both jobs end with success, and the job summaries read `skipped: dev has no state (state is empty), so there is nothing to compare. No plan, no issue.` and the same line with `prod`

URL of the run:

## Drift drill

1. Have dev deployed (`docs/runbook.md`, "End-of-session checklist" for the teardown later). Either paste the URL of the CD run whose `deploy-dev` built it, or deploy it from your machine:

```text
(CD run that deployed dev, if any: URL)
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform init -backend-config=backend.hcl
> terraform plan -out=tfplan
(paste the "Plan:" line; after a CD deployment it reads "No changes.")
> terraform apply tfplan
(paste the "Apply complete!" line, or "not run: no changes")
```

2. In the VPC console, change the value of the tag `Owner` on `devop2-dev-vpc` (or the change that `docs/learning/task-15.md` gives).

| Event | Time |
|---|---|
| Tag changed in the console | |
| Manual drift run started | |
| Issue `Drift detected: dev` opened | |
| Revert applied | |
| Run with "No drift" | |

3. **Actions**, drift workflow, **Run workflow** on `main`.

- [ ] No CD deployment of dev ran during the drift run (compare the times of the runs on **Actions**). The drift plan takes no state lock (`-lock=false`), so a plan that runs during a deployment can show the changes that the deployment is making; if a `deploy-dev` ran, run the drift workflow again after it has ended and use that run (`docs/runbook.md`, "Handling drift (Task 15)", step 3)
- [ ] The dev job ends with success and its summary shows the `Plan:` line and `Drift found. New issue: <URL>`; the prod job summary reads `skipped: prod has no state (state is empty), so there is nothing to compare. No plan, no issue.`
- [ ] Issue `Drift detected: dev` exists, and its plan shows the tag change on the VPC
- [ ] The issue text contains no 12-digit account ID (write here only "not found")
- [ ] A second manual run adds a comment to the same issue instead of a new issue; the dev job summary reads `Drift found. Comment added to the open issue #<number>.`

URL of the issue:

## CloudTrail: who made the change

CloudTrail console, **Event history**, filter **Event name** = `CreateTags` (or the event that the learning note names), or:

```text
> aws cloudtrail lookup-events --region ap-southeast-1 --lookup-attributes AttributeKey=EventName,AttributeValue=CreateTags --max-items 5 --query "Events[].[EventTime,EventName,Username]" --output table
(paste the table)
```

- [ ] The event shows the user `devop2-admin` and a time that matches the table above
- [ ] Screenshot of the event record, with the account ID masked

## Revert and close

Follow `docs/runbook.md`, "Handling drift (Task 15)". Revert the tag by deploying the code again:

```text
> terraform plan -out=tfplan
(paste the "Plan:" line. Expected: 0 to add, 1 to change, 0 to destroy.)
> terraform apply tfplan
(paste the "Apply complete!" line)
```

- [ ] A manual drift run on `main` reports `No drift: the resources match the code on main.` in the summary of the dev job
- [ ] The issue is still open after that run (the workflow never closes issues)
- [ ] You close the issue by hand, with a comment that links the run

## Destroy at the end of the session

```text
> terraform destroy
(paste the "Destroy complete!" line)
```

- [ ] EC2 console, **Load balancers**: `devop2-dev-alb` is gone
- [ ] VPC console, **NAT gateways**: no NAT gateway in the Available state
- [ ] The next scheduled run (01:17 UTC) shows `skipped: dev has no state (state is empty), so there is nothing to compare. No plan, no issue.` for dev. URL:

## Cost note

A drift run creates no resource. CloudTrail Event history: no charge for 90 days of management events (to verify on https://aws.amazon.com/cloudtrail/pricing/). dev costs about 0.128 USD per hour during the drill (Task 9; `docs/cost-estimate.md`, section 1, checked 2026-12-17).

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] The description contains `Closes #<issue>`
