# Task 16: Documentation, evidence and cleanup

Milestone: M6 Wrap-up

## User story

As a DevOps engineer, I want the README, the architecture document, the ADRs, the runbook and the cost estimate to describe the finished system, with a link to the evidence for every problem, and every billable environment torn down, so that a reviewer or a future maintainer understands the project from the repository alone and the account costs only what `bootstrap/` needs.

## Business problem

This task proves the other tasks. A portfolio reader checks the claims in the README table "Problems this project solves"; each of the 10 rows gets a link to the evidence that proves it. The cleanup closes problem 10 (the bill grows without explanation): after the project, only `bootstrap/` stays, at a few cents per month plus the KMS key of Task 12.

## Scope

- `README.md`:
  - The status line says which tasks are done and that Task 17 is not part of this round, because it needs a paid domain and hosted zone.
  - The table "Problems this project solves" gets a link to the evidence for each of the 10 problems. Mapping, from the "Proof (task)" column:

    | # | Evidence |
    |---|---|
    | 1, 2, 3 | `docs/evidence/task-10.md` (drills 1, 2 and 3) |
    | 4 | `docs/evidence/task-05.md`, `task-08.md`, `task-09.md` (no public IP, IMDSv2, Checkov) |
    | 5 | `docs/evidence/task-15.md` |
    | 6 | `docs/evidence/task-11.md` |
    | 7 | `docs/evidence/task-02.md` (state locking) |
    | 8 | `docs/evidence/task-13.md`, `task-14.md` |
    | 9 | `docs/evidence/task-12.md` |
    | 10 | `docs/evidence/task-02.md` (budget), `task-12.md` (cost allocation tags) |

    Assumption: links point to the file, and to a heading anchor where the file has one for that proof.
  - The roadmap ticks the tasks that are merged. Task 17 stays unticked and is marked optional and not planned for now.
  - The section "Documentation" links `docs/architecture.md`, `docs/cost-estimate.md`, `docs/runbook.md`, `docs/adr/`, `docs/evidence/` and `docs/learning/`.
  - The architecture diagram matches the built system (for example the KMS key and the CI roles, if the dev adds them) or links to `docs/architecture.md` for the full version.
- `docs/architecture.md` (new; the dev writes it, `docs/team.md`, section 6), in English, based on `README.md` ("Architecture" and "Problems this project solves"), `docs/conventions.md` and the ADRs:
  - Context: the scenario and the 10 problems, with a link to the README.
  - Components by layer (account, environment, module, app, CI/CD), with the folder of each.
  - Flows: a customer request; an instance boot and the artifact download; a deploy through the instance refresh; a pull request, a merge and a prod approval; an alarm email; a drift run.
  - Security layers (account, network, instance, permissions, data, process).
  - The differences between dev and prod (the table in `docs/conventions.md`).
  - Links to the ADRs that explain each decision.
  - Diagrams in Mermaid, ASCII only.
- ADRs: read every ADR in `docs/adr/`. Each has Date, Status, Context, Decision, Consequences and Alternatives considered (ADR 0001). An accepted ADR is not rewritten; a changed decision gets a new ADR that supersedes it. In ADR 0007, every row is still true: the rows that say "Remove when: Task 17" stay, because Task 17 is not done in this round, and a row whose condition is met (for example `CKV2_AWS_5` after Tasks 06 and 09 attach the groups) is removed together with its inline skip, or the reason says why it stays.
- `docs/runbook.md`:
  - Every section marked "(Task NN)" has content; no heading is empty.
  - New content for "Rollback (Task 16)":
    - App release: revert the commit in `app/` with a pull request. The content hash brings back the earlier version and artifact key (Task 07), and the merge deploys it through the instance refresh (Tasks 10 and 14).
    - Infrastructure change: revert the pull request, review the plan, deploy it the same way as any change.
    - A failed instance refresh: how to see it in the console and how to cancel it (CLI command to verify in the EC2 Auto Scaling CLI reference; it is a write command, so the engineer runs it).
    - State: the state bucket keeps earlier versions for 90 days (Task 02). Restoring an earlier state version is a last resort, done by the engineer with the tech lead, after a copy of the current version. The runbook names the risk: the restored state may no longer match AWS.
  - New section on the KMS key of Task 12 (assumption: "Delete the alerts key (Task 16)"). The key stays after the cleanup, at 1 USD per month, because `bootstrap/` keeps the alert topic. The section tells the engineer how to schedule the deletion if the project is closed for good: KMS console, **Schedule key deletion**, or the matching AWS CLI command (command and arguments to verify in the KMS CLI reference; it is a write command, so the engineer runs it), with the 7-day waiting period; how to cancel during the waiting period; and what stops working (the topic can no longer deliver encrypted messages, and the next bootstrap plan no longer matches AWS; exact plan output to verify).
  - The sign-in, order of operations and teardown sections still match the code (for example the bootstrap apply order with `TF_VAR_budget_email` and `TF_VAR_alert_email`).
- `docs/cost-estimate.md`, sections 2-7. The status changes from "draft" when the real numbers are in:
  - 2. Hourly cost of each environment: dev about 0.128 USD per hour, prod about 0.218 USD per hour, itemized from section 1 (Tasks 09 and 11).
  - 3. Monthly cost if left running 730 hours: dev about 93 USD, prod about 159 USD (730 times the hourly cost), plus the fixed bootstrap cost.
  - 4. Expected total project cost: the real cost per month from Cost Explorer, grouped by the tag `Environment` (the engineer fills in the numbers; the agent prepares the table).
  - 5. Cost controls in the project: AWS Budgets with credits excluded, one NAT gateway in dev, the free S3 gateway endpoint, teardown at the end of each session, `DEV_AUTO_APPLY`, cost allocation tags, basic monitoring only, no access logs and no WAF (ADR 0007).
  - 6. What is not included: LCU charges, NAT data processing, data transfer, S3 and KMS requests beyond the free requests, SNS, the domain and Route 53 of Task 17.
  - 7. Comparison with the plan: estimate versus real cost for each session type, with the reason for each difference.
  - New prices that this task adds (for example the KMS key, 1 USD per month, https://aws.amazon.com/kms/pricing/, checked 2026-12-21) go into section 1 with source and date. A price that nobody checked is marked "to verify".
- `scripts/check.ps1`, step `markdown links` (function `Get-BrokenMarkdownLink` and the step after it). The tech lead owns `scripts/check.ps1` and writes this step; the dev does not edit it:
  - Checks every `.md` file that Git tracks, from the list of `git ls-files`: `README.md`, the files under `docs/`, the module READMEs and every other tracked `.md` file. A file that Git ignores or does not track is not checked.
  - For each Markdown link `[text](target)` outside fenced code blocks and inline code, skips targets that start with a URL scheme (`scheme:`, for example `https:` or `mailto:`), targets that start with `#`, and targets that contain `<` (template placeholders such as `<link>`).
  - For every other target: removes the `#anchor` and `?query` parts, decodes `%XX` escapes, and resolves the path relative to the file; a leading `/` means the repository root.
  - Fails when the resolved path is outside the repository, or is neither a tracked file nor a folder that holds a tracked file. A link to an ignored or untracked file therefore fails, because that file does not exist on GitHub or in CI.
  - Anchors are not checked: a link to a missing heading in an existing file passes.
  - ASCII only; runs on Windows PowerShell 5.1 and `pwsh` 7; prints every broken link as `<file>:<line>: <target>` and ends the step as FAIL with exit code 1. When `git` is not on the PATH, the step is skipped.
- The owner's final checklist: the tech lead writes the ordered list of every step the owner still has to do, task by task. The checklist is kept outside the repository. The evidence file of this task has a summary table of its main steps, in order, and the cleanup checklist.
  - All AWS work of the owner runs once, at the end of the project, on the final code of `main`, after every task branch is merged. The plans of the final code therefore show other resource counts than the learning note of each task, which describes the code of that task. `docs/evidence/task-16.md`, "Resource counts", lists the counts of the final code and has a column for the real `Plan:` lines.
  - The owner's evidence goes on branch `task-16-evidence`, created from `main`: the filled evidence files and the bootstrap backend change in `bootstrap/terraform.tf` after the state move. The branch is merged with its own pull request, with job `checks` green.
- Cleanup (engineer): tear down prod with "Tear down prod (Task 11)", then dev with `terraform destroy`; set `DEV_AUTO_APPLY` to `false`; keep `bootstrap/`, including the KMS key.
- Learning note: how to present the project in an interview (the 10 problems and their proofs); what each document is for; rollback options; reading Cost Explorer.

## Out of scope

- Task 17 (HTTPS with ACM and a custom domain): not done in this round, because it needs a paid domain and hosted zone. Its Checkov skips stay.
- VPC flow logs, an optional extension (ADR 0007, `CKV2_AWS_11`).
- New infrastructure or new features.
- Rewriting accepted ADRs.
- Translating the learning notes.
- Deleting the KMS key. The runbook describes it; the owner decides when.

## Acceptance criteria

- [ ] README links evidence for all 10 problems: each row of the table "Problems this project solves" has at least one link to a file in `docs/evidence/`, as mapped above.
- [ ] The README status line, the roadmap and the section "Documentation" match the finished state; Task 17 is shown as optional and not done.
- [ ] `docs/architecture.md` exists and covers the components, the six flows, the security layers, the dev and prod differences and the ADR links, in English and ASCII only.
- [ ] docs/architecture.md, ADRs and the runbook are reviewed: every ADR has the six parts of ADR 0001; every row of the ADR 0007 register is still true, and its inline skip exists in the code; every runbook section marked "(Task NN)" has content.
- [ ] `docs/runbook.md`, "Rollback (Task 16)" covers the app release, an infrastructure change, a failed instance refresh and the state, with the risks.
- [ ] `docs/runbook.md` says that the KMS key stays after the cleanup and how to schedule its deletion, cancel it, and what stops working.
- [ ] `docs/cost-estimate.md` sections 2-7 are filled in; every price has a source and a date or "to verify"; section 4 and 7 have the real numbers from Cost Explorer.
- [ ] Every relative link in README and docs points to an existing file: the `markdown links` step of `scripts/check.ps1` checks every tracked `.md` file in the repository (README, `docs/`, the module READMEs and any other), as described in Scope, and the Summary shows `PASS  markdown links`.
- [ ] The `markdown links` step fails on a broken link. After the dev finishes, the tech lead shows it once: bad links (a missing file, a path outside the repository, an ignored file) in a `.md` file that `git ls-files` lists, for example a test file added with `git add`; `scripts/check.ps1` ends with FAIL and prints each bad link as `<file>:<line>: <target>`; then the tech lead removes the test change and ticks the tech lead boxes in `docs/evidence/task-16.md`, "Links step fails on a broken link".
- [ ] No committed file links to a file that Git ignores or does not track (the `markdown links` step fails on such a link).
- [ ] The tech lead has written the owner's final ordered checklist (kept outside the repository), and `docs/evidence/task-16.md` has the summary table of its main steps.
- [ ] dev and prod are destroyed; only bootstrap remains: `terraform state list` in `envs/dev` and `envs/prod` prints nothing, and a search of the account for resources with the tag `Project = devop2` finds only resources with `Environment = bootstrap`.
- [ ] No NAT gateway, load balancer, running instance or Elastic IP with the tag `Project = devop2` is left, and `DEV_AUTO_APPLY` is `false`.
- [ ] `scripts/check.ps1` passes.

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

- Tasks 02-15: the code, the ADRs, the runbook sections and the evidence files of every task.
- The links in the README point to evidence files that exist on this branch. The proofs inside them come from the owner, who does every apply, drill and screenshot once, at the end of the project, on the final code of `main`, in task order, and commits them on branch `task-16-evidence` (Scope, "The owner's final checklist"). The link check passes before the owner fills the files; the "Proof" claims are true only after the owner has filled them.
- The tech lead adds the `markdown links` step to `scripts/check.ps1` and writes the owner's final checklist.
- Sections 4 and 7 of `docs/cost-estimate.md` need the owner's numbers from Cost Explorer, which shows a day's cost the next day (to verify).
- The cleanup is the owner's last step: tear down prod, then dev; keep `bootstrap/`.
- The AWS CLI is signed in on the engineer's machine for the cleanup checks.

## Estimate

3-4 hours

## Cost

- Writing the documents costs nothing.
- After the cleanup, only `bootstrap/` remains: the state and artifacts buckets (a few cents per month; S3 Standard 0.025 USD per GB-month, `docs/cost-estimate.md`, section 1, checked 2026-12-17), the budget, the SSM parameter (price to verify), the SNS topic and subscription (price to verify) and the KMS key of Task 12 (1 USD per month, https://aws.amazon.com/kms/pricing/, checked 2026-12-21). Expected: about 1 USD per month plus a few cents.
- AWS Budgets: the first budgets of an account have no charge (number and price to verify on https://aws.amazon.com/aws-cost-management/aws-budgets/pricing/).
- The KMS key is kept after the cleanup. To stop its charge after the project, the engineer schedules the deletion with the runbook (7-day waiting period). The topic then cannot deliver encrypted messages.
