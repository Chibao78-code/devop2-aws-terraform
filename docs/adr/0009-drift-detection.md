# 9. Drift detection with a daily plan and one open issue per environment

- Date: 2026-12-22
- Status: Accepted

## Context

Everything in dev and prod is managed by Terraform, but anyone with console access can still change a resource by hand: a tag, a security group, a load balancer attribute. Such a change is invisible in the repository, and the next deployment either undoes it without warning or fails on it. The team needs to notice it, find who made it, and decide whether the code or the console is right.

From Task 13 the read-only role `devop2-ci-plan` trusts the subject `<prefix>:ref:refs/heads/main` (ADR 0005). A scheduled GitHub Actions run uses the latest commit of the default branch, so its jobs get that subject ([GitHub docs, events that trigger workflows](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows), `schedule`; [OIDC reference](https://docs.github.com/en/actions/reference/security/oidc), "Filtering for a specific branch", read 2026-12-22). The owner approved a scheduled trigger and the permission `issues: write` for this workflow.

## Decision

- `.github/workflows/drift.yml` runs at 01:00 UTC every day (`cron: "0 1 * * *"`) and by hand (`workflow_dispatch`, no inputs). One job, `drift`, with a matrix of `dev` and `prod`, `fail-fast: false`, and a concurrency group `drift-<env>` that never cancels a running plan. The job runs only on `main` and only when `TF_STATE_BUCKET` and `AWS_PLAN_ROLE_ARN` are set. Workflow permissions: `contents: read`; job permissions: `contents: read`, `id-token: write`, `issues: write`.
- **A normal plan, not `-refresh-only`.** `terraform plan -detailed-exitcode -no-color -input=false -lock-timeout=5m`. Exit code 0 means no changes, 1 an error, 2 changes ([Terraform docs, `terraform plan`](https://developer.hashicorp.com/terraform/cli/commands/plan)). A normal plan reports both a change in AWS and code on `main` that is not deployed. A refresh-only plan would report only the first, but it also lists changes to attributes that the code does not set, and it says nothing about what a deployment would do. The question for the engineer is "would a deployment change something?", so the normal plan answers it. The runbook explains how to tell the two causes apart.
- **An empty state is skipped.** `terraform state list` prints nothing for a torn-down environment, or fails with "No state file was found" when the state object is missing. Then the job writes "skipped: <env> has no state (state is empty)" to the summary and ends with success, with no plan and no issue. Without this, every run while an environment is torn down would report a full create.
- **Exit code 2 keeps the job green and opens an issue.** The issue `Drift detected: <env>` is the alert. When an open issue has exactly that title, the job adds a comment with the new plan; otherwise it creates the issue. Only exit code 1 makes the job red, so a red run always means that the check itself is broken, not that someone changed a tag.
- **No step closes an issue.** The engineer closes it by hand after a run reports "No drift", with a comment that links the fix. A closed issue is a statement that the cause was understood, which a workflow cannot make.
- The issue body holds the run link, the time, the `Plan:` line and the plan in a `<details>` block. Every account ID is replaced with the `sed` expression of `ci.yml` before the text leaves the runner, and the plan is cut after 60000 bytes, below the limit of 65536 characters that GitHub sets for an issue body or a comment (the API refuses a longer body with "Body is too long (maximum is 65536 characters)"; the REST documentation does not list the limit, read 2026-12-22).
- The issue is written with the GitHub CLI and the job token (`GH_TOKEN: ${{ github.token }}`). The CLI is installed on the runner image (GitHub CLI 2.107.0 in the Ubuntu 26.04 image of [actions/runner-images](https://github.com/actions/runner-images/blob/main/images/ubuntu/Ubuntu2604-Readme.md), read 2026-12-22). No new action and no secret.
- No plan file is saved and nothing is uploaded.

## Consequences

- A change in the console shows up within a day, and CloudTrail Event history (90 days, no charge) shows who made it. The runbook section "Handling drift (Task 15)" is the procedure.
- The check finds changes only on resources and attributes in the state. A resource created by hand, for example an extra security group rule, is not reported. AWS Config would cover that, at a charge per recorded item; it is out of scope.
- A newer Amazon Linux 2023 AMI shows as a change of the launch template, because the roots read the AMI ID from a public SSM parameter at every plan (ADR 0004). Such an issue is not a console change; the engineer deploys or closes it.
- While `DEV_AUTO_APPLY` is off, a merge to `main` leaves dev behind the code, and the next drift run of a deployed dev opens an issue for it.
- One plan per environment per day reads the state, takes the lock for a moment and refreshes every resource with read-only calls. The concurrency group of the workflow does not cover `cd.yml`: if a deployment holds the lock, the drift plan waits up to 5 minutes (`-lock-timeout=5m`) and then fails red.
- GitHub may start a scheduled run late under load, and disables the schedule of a public repository after 60 days without activity. The runbook tells how to enable it again.
- `bootstrap/` is not checked. CI never reads its state (ADR 0005).

## Alternatives considered

- **`terraform plan -refresh-only`.** Reports only changes made outside Terraform, which matches the word "drift" more closely. But it misses the question that matters before the next deployment, and a scheduled run cannot tell the engineer whether `main` is deployed. Not chosen; the runbook covers the extra case of undeployed code.
- **A red job on drift.** GitHub would send a failure email for every finding, and a real failure of the check would look the same as a changed tag. Rejected in favour of the issue.
- **Closing the issue automatically after a run with no changes.** Less manual work, but the issue would close when someone undoes the change in the console, with nobody having read it. Rejected.
- **AWS Config rules.** Detect changes on any resource, also those outside Terraform, and keep a history. They are billed per configuration item recorded and per rule evaluation (amounts to verify on https://aws.amazon.com/config/pricing/), and they do not know the code. Out of scope for this project.
- **HCP Terraform health assessments.** Drift detection as a service, but it needs HCP Terraform workspaces and moves the state out of the S3 backend of ADR 0002. Rejected.
