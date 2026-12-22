# Evidence: Task 16 - documentation, evidence and cleanup

Mask the 12-digit account ID (for example `1234********`) before committing this file. Resource ARNs in the output of the tagging API contain it; the queries below print names and tags only where possible.

## Local checks

Paste the Summary section of the last full run on this branch (no `-Skip*` switches). Run it again before you open the pull request.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
(paste the Summary section)
```

- [ ] The Summary has a PASS line for the step that checks relative links
- [ ] The Summary has a PASS line for the step that compares `envs/dev` and `envs/prod` (Task 11)

## Links step fails on a broken link

Run by the tech lead. Add a link to a missing file in one doc, run the script, then revert the change.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1 -SkipTflint -SkipCheckov
(paste the FAIL line and the broken link it printed)
```

- [ ] The step failed and named the file and the link
- [ ] After the revert, `git status` shows no change

## Documentation review

- [ ] README: every row of "Problems this project solves" links evidence in `docs/evidence/`
- [ ] README: status line, roadmap and "Documentation" section are current; Task 17 is optional and not done
- [ ] `docs/architecture.md` exists and links the ADRs
- [ ] Every ADR in `docs/adr/` has Date, Status, Context, Decision, Consequences and Alternatives considered
- [ ] ADR 0007: every row has its inline skip in the code, and the Task 17 rows remain
- [ ] `docs/runbook.md`: no empty section; "Rollback (Task 16)" is written
- [ ] `docs/cost-estimate.md`: sections 2-7 are filled in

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

| # | Step | Evidence | Done |
|---|---|---|---|
| 1 | Sign in to AWS (`aws login --profile devop2`, then `aws sts get-caller-identity` shows `user/devop2-admin`) and to GitHub (`gh auth login`) | `docs/evidence/task-01.md` | [ ] |
| 2 | Check the account read-only for resources left from earlier applies (state bucket, budget, VPC with `Project = devop2`) before the first apply | this file, "Final cleanup" queries | [ ] |
| 3 | Apply `bootstrap/` with local state, move the state to the bucket, demo the state lock | `docs/evidence/task-02.md` | [ ] |
| 4 | Push the team branch and merge it first; turn on secret scanning and push protection; create the issues with `scripts/create-task-issues.ps1`; create the ruleset of `main` after the first `checks` run | `docs/evidence/task-02.md` | [ ] |
| 5 | Push the task branches in task order; one pull request each with `Closes #<issue>`, merged with "Create a merge commit" | the "Pull request" section of each evidence file | [ ] |
| 6 | Tasks 03-12: on each task branch, apply dev (and prod in Task 11), run the console checks and drills, fill the evidence, tear down at the end of the session | `docs/evidence/task-03.md` to `task-12.md` | [ ] |
| 7 | Tasks 13-15: apply `bootstrap/` for the OIDC provider and the CI roles; set the repository variables, the environments `dev` and `prod` and the secret `PLAN_ENCRYPTION_KEY`; run the CI, CD and drift demos | `docs/evidence/task-13.md` to `task-15.md` | [ ] |
| 8 | Task 16: copy the real cost from Cost Explorer, tear down prod and dev, keep `bootstrap/`, set `DEV_AUTO_APPLY` to `false` | this file | [ ] |

## Final cleanup

Tear down prod first (`docs/runbook.md`, "Tear down prod (Task 11)"), then dev.

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\prod"
> terraform destroy -var="alb_deletion_protection=false"
(paste the "Destroy complete!" line, or "No changes" if prod was already torn down)
> terraform state list
(paste the output; it must be empty)

> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform destroy
(paste the "Destroy complete!" line, or "No changes")
> terraform state list
(paste the output; it must be empty)
```

Search the account for resources with the project tag. The query prints the `Environment` tag of each resource, without the ARN:

```text
> aws resourcegroupstaggingapi get-resources --region ap-southeast-1 --tag-filters Key=Project,Values=devop2 --query "ResourceTagMappingList[].Tags[?Key=='Environment'].Value[]" --output text
(paste the output; expected: only "bootstrap")
```

The tagging API can list a deleted resource for a short time (to verify). If a dev or prod value appears, check the resource in its console before you act.

- [ ] Only `bootstrap` resources remain
- [ ] EC2 console: no load balancer, no running instance with the tag `Project = devop2`
- [ ] VPC console: no NAT gateway in the Available state, no Elastic IP with the tag `Project = devop2`
- [ ] GitHub: `DEV_AUTO_APPLY` is `false`
- [ ] The next day, Billing shows no new hourly charges for NAT gateways, load balancers or EC2
- [ ] KMS console: the key `alias/devop2-alerts` still exists (kept on purpose; `docs/runbook.md` says how to schedule its deletion)

## Cost note

After the cleanup, only `bootstrap/` remains. Sources: `docs/cost-estimate.md`, section 1 (checked 2026-12-17) and https://aws.amazon.com/kms/pricing/ (checked 2026-12-21).

| Item | Price (USD) |
|---|---|
| S3 Standard storage, first 50 TB, per GB-month | 0.025 |
| KMS customer managed key, per month | 1.00 |
| SSM standard parameter | to verify |
| SNS topic and email subscription | to verify |
| AWS Budgets | to verify |

Expected monthly cost after the cleanup: about 1 USD plus a few cents. The KMS key is most of it; it stays until the owner schedules its deletion with the runbook.

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] The description contains `Closes #<issue>`
