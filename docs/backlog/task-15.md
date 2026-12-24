# Task 15: Drift detection

Milestone: M5 Delivery and governance

## User story

As a DevOps engineer, I want a scheduled workflow that compares each deployed environment with the code and opens an issue when they differ, so that a change made in the console is noticed, traced to the person who made it, and either reverted or brought into the code.

## Business problem

- Problem 5: manual console changes; nobody knows the real configuration. A daily `terraform plan` on dev and prod reports every difference between the code and the resources that Terraform manages. A difference opens or updates the issue "Drift detected: <env>", and CloudTrail Event history shows who made the change.

## Scope

The owner approved a scheduled trigger and the permission `issues: write` for this workflow.

- `.github/workflows/drift.yml` (new):
  - Triggers: `schedule` once a day at 01:17 UTC (`cron: "17 1 * * *"`) and `workflow_dispatch` without inputs for a manual run. GitHub runs schedules in UTC on the latest commit of the default branch. A scheduled run can be delayed when GitHub Actions is under high load, which includes the start of every hour, and some queued jobs may then be dropped; GitHub advises another minute of the hour ([GitHub docs, events that trigger workflows](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows), `schedule`, read 2026-12-22). A scheduled run and a manual run on `main` get the OIDC subject `<prefix>:ref:refs/heads/main`, which the plan role of Task 13 trusts.
  - Workflow-level `permissions: contents: read`. Job-level: `id-token: write`, `contents: read` and `issues: write`.
  - The job runs only when `github.ref` is `refs/heads/main` and the repository variable `TF_STATE_BUCKET` is set, so the workflow stays green before the owner has set it, and a manual run on another branch is skipped. A job-level `if` cannot read secrets, so the variable is the switch; the role ARN is the repository secret `AWS_PLAN_ROLE_ARN` of Task 13, which the owner creates before the variable.
  - `strategy.matrix` with `env: [dev, prod]` and `fail-fast: false`. A `concurrency` group per environment, `drift-<env>`, with `cancel-in-progress: false`, so two drift runs of one environment never run at the same time and a newer run never cancels a running plan.
  - Every action is pinned to a full commit SHA with the version in a comment, the same pins as `ci.yml` where the action is the same. Variables and secrets reach scripts through `env:` entries, never through `${{ }}` inside `run`.
  - Steps:
    1. Checkout, Terraform 1.17.3, credentials with `secrets.AWS_PLAN_ROLE_ARN` and the account ID masked (as in Task 13), `terraform init` with the bucket.
    2. Empty state: `terraform state list`. When it prints nothing, or fails with "No state file was found", the environment has been torn down; the job writes `skipped: <env> has no state (state is empty), so there is nothing to compare. No plan, no issue.` to the job summary and ends with success, without a plan and without an issue. Any other error fails the step. Without this step, every plan of a torn-down environment would report a full create and open a false issue.
    3. `terraform plan -detailed-exitcode -no-color -input=false -lock=false | tee plan.txt`: a normal plan, not `-refresh-only`, so it also reports code on `main` that is not deployed yet. Exit code 0: no changes; 1: error; 2: changes ([terraform plan](https://developer.hashicorp.com/terraform/cli/commands/plan)). The step turns off `-e` for the plan and keeps the exit code of `terraform` from `PIPESTATUS`, so exit code 2 does not fail the step. The text of the plan goes to the log (masked) and to `plan.txt`. There is no `-out` and no `terraform show`, so no plan file is written on the runner.
       - `-lock=false`: the plan saves nothing and writes nothing, so it needs no state lock. A cancelled or timed-out drift run then cannot leave a lock that blocks the next deployment, and a deployment never makes the drift plan fail on the lock. A plan that runs during a deployment can show the changes that the deployment is making; the runbook says to run the check again after the deployment.
       - Workflow commands are turned off around the plan with `::stop-commands::` and a random token, as in Task 13, and on again before the step writes `::error::`.
    4. Exit code 0: the job summary says `No drift: the resources match the code on main.` An open drift issue is not closed automatically; the engineer closes it after the fix (runbook).
    5. Exit code 1 (or any code other than 0 and 2): the step writes an error annotation and fails, so the job is red. GitHub notifies the user who last changed the cron line of a failed scheduled run ([GitHub docs, notifications for workflow runs](https://docs.github.com/en/actions/concepts/workflows-and-actions/notifications-for-workflow-runs), read 2026-12-22).
    6. Exit code 2: the job stays green, and the step opens or updates an issue with the exact title `Drift detected: <env>`. It finds the issue by reading the list of open issues, `gh issue list --state open --limit 1000`, and keeps only the issue whose title is exactly `Drift detected: <env>`; it does not use `--search`, because the search index can lag behind a new issue and a second run soon after the first would open a duplicate. If that issue exists, the step adds a comment; otherwise it creates the issue. The body has a link to the run, the time in UTC, the `Plan:` line and the text of `plan.txt`, with every account ID replaced by a mask before the text leaves the runner (12 digits in a row, or with a hyphen after the 4th and 8th digit, as in Task 13). GitHub refuses a body longer than 65536 characters, so the plan is cut after 60000 bytes with a note. The step uses the GitHub CLI on the runner image with `GH_TOKEN` set to the job token and `GH_REPO` set to the repository. The job summary gets the `Plan:` line and the issue number or link.
  - No plan file is saved, and nothing is uploaded.
- Limits that the learning note and the runbook explain:
  - The plan finds changes only on resources and attributes that Terraform manages. A resource created in the console (for example an extra security group rule, Task 05) does not show as drift.
  - A normal plan also shows code on `main` that is not applied yet, for example when `DEV_AUTO_APPLY` is off. Such a difference is not a console change; the runbook tells how to tell them apart.
  - The plan takes no lock, so a drift run during a CD deployment can show the changes that the deployment is making. The runbook says to compare the time of the drift run with the CD runs and to run the drift check again after the deployment.
- `docs/runbook.md`, section "Handling drift (Task 15)":
  1. Read the plan in the issue: which resource, which attribute, old and new value.
  2. Find who made the change: CloudTrail console, **Event history**, filter by resource name or event name (for example `CreateTags` or `AuthorizeSecurityGroupIngress`), or `aws cloudtrail lookup-events` with `--lookup-attributes` and `--max-items` (read-only). `lookup-events` is a paginated command: its synopsis lists `--max-items`, `--page-size` and `--starting-token`, and no `--max-results` ([AWS CLI reference](https://docs.aws.amazon.com/cli/latest/reference/cloudtrail/lookup-events.html), read 2026-12-22). Event history keeps management events for 90 days at no charge (to verify on https://aws.amazon.com/cloudtrail/pricing/). How soon an event appears: to verify in the CloudTrail documentation.
  3. Decide: revert (the code is right; deploy the code again, from the laptop with a saved plan or by a merge to `main`) or adopt (the console change is right; change the code in a pull request, so the next plan shows no changes).
  4. Run the drift workflow by hand on `main`; it ends with "No drift". Close the issue with a comment that links the fix.
  5. If the plan shows code that was not applied, not a console change, deploy it or note it in the issue and close it.
- Learning note: what drift is; normal plan versus `-refresh-only`; `-detailed-exitcode`; why an empty state is skipped; `issues: write`; scheduled workflows run in UTC on the default branch; CloudTrail Event history.

## Out of scope

- Automatic remediation (an apply from the drift workflow).
- AWS Config rules and conformance packs.
- Drift detection for `bootstrap/`. It has no CI role that can read its lock, and it changes rarely.
- Detection of resources created outside Terraform.
- Closing drift issues automatically.

## Acceptance criteria

- [ ] By reading `.github/workflows/drift.yml`: the triggers are `schedule` (`17 1 * * *`, 01:17 UTC) and `workflow_dispatch` only; the job uses `secrets.AWS_PLAN_ROLE_ARN`; the job permissions are `id-token: write`, `contents: read` and `issues: write`; the job runs only on `refs/heads/main` and when the variable `TF_STATE_BUCKET` is set; the plan runs with `-lock=false`.
- [ ] The drift workflow runs `terraform plan -detailed-exitcode` for dev and prod: by reading the workflow, the matrix has `dev` and `prod`, the plan step keeps exit code 2 instead of failing, and it writes no plan file (no `-out`); a manual run on `main` shows two jobs.
- [ ] By reading the workflow: when `terraform state list` is empty, the job ends with success without a plan and without an issue. A run with prod torn down shows `skipped: prod has no state (state is empty), so there is nothing to compare. No plan, no issue.` in the summary of the prod job.
- [ ] By reading the workflow: the issue text is built from the plan with the 12-digit account ID replaced, and the title is exactly `Drift detected: <env>`; the step finds an open issue with that exact title in `gh issue list --state open --limit 1000`, not with `--search`; an existing open issue gets a comment instead of a second issue; no step closes an issue.
- [ ] By reading the workflow: every new action is pinned to a full commit SHA with the version in a comment, and no `${{ }}` expression with a variable is written into a `run` script.
- [ ] Exit code 2 opens or updates an issue "Drift detected: <env>" with the account ID masked: the engineer applies dev, changes a tag of the dev VPC in the console, runs the workflow by hand on `main`, and an issue `Drift detected: dev` appears with the tag change in the plan and no account ID. A second manual run adds a comment to the same issue.
- [ ] CloudTrail Event history identifies who made the change: the evidence shows the `CreateTags` event (or the event the learning note names) with the user `devop2-admin` and the time.
- [ ] After the revert (or the code change), a manual run reports `No drift: the resources match the code on main.` for dev, and the engineer closes the issue with a comment.
- [ ] The runbook explains how to handle drift: `docs/runbook.md` has the section "Handling drift (Task 15)" with the steps above and the limits.
- [ ] `scripts/check.ps1` passes; this task changes no Terraform code, so no new `terraform test` is expected.
- [ ] At the end of the session, the engineer runs `terraform destroy` in `envs/dev`, and the next scheduled run skips dev because its state is empty.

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

- Task 13: the plan role, which trusts `<prefix>:ref:refs/heads/main`, the variable `TF_STATE_BUCKET`, the secret `AWS_PLAN_ROLE_ARN`, and the masking of the account ID. The drift plan does not use the lock permissions of the role.
- Task 14: the deployment path that the runbook uses to revert drift.
- Scheduled workflows run only from the default branch. The workflow runs on a schedule only after this branch is merged into `main`, so the engineer's drill comes after the merge, at the end of the project in task order.
- The engineer's steps: merge; apply dev; change a tag in the console; run the workflow by hand; check the issue; find the event in CloudTrail; revert; run again; close the issue; tear dev down.
- The AWS CLI is signed in on the engineer's machine.

## Estimate

2-3 hours

## Cost

- A drift run reads AWS APIs and the state; no resource is created. S3 and API request charges are a fraction of a cent (S3 request prices to verify on https://aws.amazon.com/s3/pricing/).
- CloudTrail Event history: no charge for the 90-day management event history (to verify on https://aws.amazon.com/cloudtrail/pricing/).
- GitHub-hosted standard runners for public repositories: free (to verify on the GitHub Actions billing page).
- The drill needs dev running: about 0.128 USD per hour (Task 09; `docs/cost-estimate.md`, section 1, checked 2026-12-17). Destroy dev at the end of the session.
