## What changes

<!-- One or two sentences. -->

## Why

<!-- The problem or task this solves. -->

Closes #

## How it was tested

<!-- Commands you ran and their result. scripts/check.ps1 must pass. -->

```text
powershell -ExecutionPolicy Bypass -File .\scripts\check.ps1
```

## Plan result

<!-- Summary line of terraform plan for each affected root, for example:
envs/dev: Plan: 3 to add, 0 to change, 0 to destroy.
Mask the account ID. Do not paste secrets. -->

## Risk

<!-- What could break, and who or what is affected. Note any resource that is
replaced or destroyed in the plan. -->

## Rollback

<!-- How to undo the change, for example: revert this pull request and apply. -->

## Checklist

- [ ] `scripts/check.ps1` passes and the `checks` job is green
- [ ] Tests were written or updated for the change
- [ ] Docs, runbook or ADRs are updated when a decision or procedure changed
- [ ] Every new Checkov skip has an inline reason and an entry in ADR 0007
- [ ] No secrets, email addresses, account IDs, state or plan files are committed
- [ ] New GitHub Actions are pinned to a full commit SHA
