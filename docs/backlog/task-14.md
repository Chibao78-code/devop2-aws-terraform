# Task 14: CD with production approval

Milestone: M5 Delivery and governance

## User story

As a DevOps engineer, I want a merge to `main` to deploy dev automatically when I am working, and prod to apply exactly the plan that a reviewer approved, with apply roles that cannot raise their own privileges, so that every change reaches production through the same reviewed path and nobody applies from a laptop.

## Business problem

- Problem 8: changes are not reviewed. A merge to `main` deploys dev, then plans prod. The prod plan waits in the GitHub environment `prod` until a required reviewer approves it, and the job applies that saved plan, not a new one.
- Problem 4 (shared access keys, too much privilege) for CI: each environment has its own apply role, which trusts only the OIDC subject of its own GitHub environment. The apply roles can manage IAM roles only under their own name prefix, and only with the permissions boundary `devop2-workload-boundary`, so a pipeline change cannot create an admin role.
- Problem 10: the bill grows without explanation. dev is rebuilt after a merge only while the repository variable `DEV_AUTO_APPLY` is `true`, so a merge after the end-of-session teardown does not start a NAT gateway and a load balancer again.

## Scope

Decision D-10 (`docs/plan.md`, section 4), the OIDC table in section 3.5 and PO decisions 10 and 11 (section 5.8) apply.

- `bootstrap/`:
  - `aws_iam_policy.workload_boundary`, named `devop2-workload-boundary`, written with `jsonencode()`. It is the upper limit for every role that an apply role creates. Assumption for its content: the actions that `AmazonSSMManagedInstanceCore` allows (list to verify in the [AWS managed policy reference](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/AmazonSSMManagedInstanceCore.html)) and `s3:GetObject` on `arn:aws:s3:::<artifacts bucket>/app/*`. The app role of Task 08 then keeps exactly its current permissions.
  - `aws_iam_role.ci_apply_dev` (`devop2-ci-apply-dev`) and `aws_iam_role.ci_apply_prod` (`devop2-ci-apply-prod`). The two roles may come from one `for_each` over `dev` and `prod`, keyed by the environment.
    - Trust policy written with `jsonencode()`: one statement, action `sts:AssumeRoleWithWebIdentity`, the OIDC provider of Task 13, and `StringEquals` on `aud` = `sts.amazonaws.com` and `sub` = exactly `<prefix>:environment:dev` for the dev role and `<prefix>:environment:prod` for the prod role (`docs/plan.md`, section 3.5). A job gets that subject only when it runs in the GitHub environment of the same name ([GitHub OIDC reference](https://docs.github.com/en/actions/reference/security/oidc)).
    - The AWS managed policy `arn:aws:iam::aws:policy/PowerUserAccess` (ARN to verify). It allows all services except most of IAM and Organizations; which IAM actions it still allows (for example service-linked roles): to verify in the managed policy reference.
    - An inline IAM policy written with `jsonencode()`, for `<env>` = the environment of the role:
      - `iam:CreateRole`, `iam:PutRolePolicy`, `iam:AttachRolePolicy`, `iam:DetachRolePolicy`, `iam:DeleteRolePolicy` and `iam:PutRolePermissionsBoundary` on `arn:aws:iam::<account>:role/devop2-<env>-*`, only with the condition `iam:PermissionsBoundary` equal to the ARN of `devop2-workload-boundary` (condition key support per action to verify in the IAM service authorization reference).
      - Read, tag and delete actions on the same roles, and the instance profile actions on `arn:aws:iam::<account>:instance-profile/devop2-<env>-*`. The exact list comes from the calls that Terraform makes for `modules/app-iam`; to verify on the first apply (CloudTrail shows `AccessDenied` events).
      - `iam:PassRole` on `role/devop2-<env>-*`, only with the condition `iam:PassedToService` = `ec2.amazonaws.com`.
      - The read actions that `data "aws_iam_policy"` needs to find the boundary by name (to verify in the provider source or with CloudTrail).
      - An explicit Deny of `iam:DeleteRolePermissionsBoundary` on every role, and of `iam:CreatePolicyVersion`, `iam:DeletePolicy`, `iam:DeletePolicyVersion` and `iam:SetDefaultPolicyVersion` on the boundary policy.
      - The account ID comes from `data "aws_caller_identity"`, never from the code.
    - The prefix `devop2-<env>-` does not match `devop2-ci-*` or `devop2-workload-boundary`, so an apply role cannot change the CI roles or the boundary.
  - Outputs: `ci_apply_dev_role_arn`, `ci_apply_prod_role_arn` and `workload_boundary_policy_name`. The ARNs are printed on the engineer's screen only and go into repository variables.
- Roots `envs/dev` and `envs/prod` (same files, Task 11):
  - `data "aws_iam_policy" "workload_boundary"` with the name `devop2-workload-boundary` (decision D-02), and its ARN passed to `module "app_iam"` as `permissions_boundary_arn` (input added in Task 08).
  - `modules/app-iam`: new output `permissions_boundary_arn`, read from the role, so the root tests can check it (a root test reads module outputs only, R4-01).
  - Tests replace the policy with `override_data`.
- `.github/workflows/cd.yml` (new):
  - Trigger: `push` to `main` only (PO decision 10). Workflow-level `permissions: contents: read`; `id-token: write` only on the jobs that assume a role.
  - Every action is pinned to a full commit SHA with the version in a comment; SHAs and versions are looked up at implementation time. Variables reach scripts through `env:` entries, never through `${{ }}` inside `run`.
  - Job `apply-dev`:
    - Runs only when `vars.DEV_AUTO_APPLY == 'true'` and `TF_STATE_BUCKET` and `AWS_APPLY_DEV_ROLE_ARN` are set (D-10).
    - `environment: dev`, so the token subject is `<prefix>:environment:dev`.
    - `concurrency` group for dev (assumption: `deploy-dev`), `cancel-in-progress: false`, so two merges never apply at the same time and a running apply is never cancelled.
    - Steps: checkout, Terraform 1.17.3, credentials with `vars.AWS_APPLY_DEV_ROLE_ARN`, `terraform init` with the bucket, `terraform plan -out=tfplan`, `terraform apply -input=false tfplan`, and the masked plan in the job summary as in Task 13.
  - Job `plan-prod`:
    - Runs after `apply-dev` has succeeded or was skipped (expression to verify; for example `!failure() && !cancelled()`), and only when `TF_STATE_BUCKET`, `AWS_PLAN_ROLE_ARN` and `AWS_APPLY_PROD_ROLE_ARN` are set.
    - No GitHub environment, so the subject is `<prefix>:ref:refs/heads/main` and the plan role of Task 13 is used.
    - `terraform plan -input=false -detailed-exitcode -out=tfplan` in `envs/prod`. Exit code 0 means no changes, 2 means changes, 1 means an error ([terraform plan](https://developer.hashicorp.com/terraform/cli/commands/plan)). The job passes on 0 and 2, fails on 1, and sets a job output that says whether there are changes. Assumption: `apply-prod` runs only when there are changes, so a merge that does not touch prod asks for no approval.
    - The masked plan in the job summary, so the reviewer reads it before approving.
    - Pack `tfplan` and the `build/` folder of `envs/prod` into one archive. The saved plan refers to the zip that the release module wrote into `build/` (Task 07), so `apply-prod` needs both.
    - Encrypt the archive with the repository secret `PLAN_ENCRYPTION_KEY` before the upload, because a plan file holds sensitive values in plain text ([terraform plan](https://developer.hashicorp.com/terraform/cli/commands/plan)). Assumption: `gpg --symmetric` with AES256, which includes an integrity check, with the key passed on standard input, never as a command-line argument. Whether `gpg` is on the runner image: to verify. Only the encrypted file is uploaded.
    - Upload with `actions/upload-artifact`, `retention-days: 1` (D-10).
  - Job `apply-prod`:
    - `needs: plan-prod`, runs only when the plan has changes.
    - `environment: prod`. The environment has Required reviewers, so the job waits for the approval before it starts and before it gets the token with the subject `<prefix>:environment:prod` ([GitHub environments](https://docs.github.com/en/actions/managing-workflow-runs-and-deployments/managing-deployments/managing-environments-for-deployment)).
    - `concurrency` group for prod (assumption: `deploy-prod`), `cancel-in-progress: false`.
    - Steps: checkout of the same commit, Terraform 1.17.3, credentials with `vars.AWS_APPLY_PROD_ROLE_ARN`, download the artifact, decrypt it with `PLAN_ENCRYPTION_KEY`, unpack `tfplan` and `build/` into `envs/prod`, `terraform init` with the bucket, `terraform apply -input=false tfplan`. No new plan is made. If the state changed after the plan, Terraform refuses the stale plan, and the run fails instead of applying something nobody reviewed.
  - The decrypted plan and the `build/` folder exist only on the runner and are never uploaded.
- GitHub settings (PO, `docs/plan.md`, section 5.7):
  - Environment `dev`: no reviewer. Environment `prod`: Required reviewers with the PO, "Prevent self-review" off, because the PO works alone and must be able to approve their own deploy. The Free plan has environments for public repositories only; this repository is public.
  - Assumption: both environments allow deployments from `main` only (deployment branch rule), so a job on another branch cannot get the environment subject.
  - Repository variables `AWS_APPLY_DEV_ROLE_ARN`, `AWS_APPLY_PROD_ROLE_ARN` and `DEV_AUTO_APPLY`, and the repository secret `PLAN_ENCRYPTION_KEY` (a random value of at least 32 bytes, generated on the engineer's machine and never written to a file or the chat; the learning note gives a PowerShell 5.1 command that uses `System.Security.Cryptography.RandomNumberGenerator`).
- ADR 0006, apply role permissions and plan encryption: the decision above; why `PowerUserAccess` plus a prefix-limited IAM policy with a required boundary; the encrypted plan with a 1-day retention; `DEV_AUTO_APPLY`. Alternatives considered: `AdministratorAccess`; a hand-written policy per service; one AWS account per environment; HCP Terraform.
- `docs/runbook.md`: a short section on approving or rejecting a prod deployment and on turning `DEV_AUTO_APPLY` on and off (assumption: under "Order of operations"; the section name is the dev's choice).
- Learning note: GitHub environments and required reviewers; the environment subject; saved plans and why `apply-prod` applies the file; why the plan is encrypted; permissions boundaries and how they stop privilege escalation; `concurrency`; the cost switch.

## Out of scope

- Applying `bootstrap/` from CI. Bootstrap stays a manual step.
- Automatic rollback (`docs/runbook.md`, "Rollback (Task 16)").
- Destroying environments from CI.
- Drift detection (Task 15).
- A second human reviewer. The project has one person.

## Acceptance criteria

- [ ] `terraform test` in `bootstrap/` (mock provider): the trust policy of `devop2-ci-apply-dev` has exactly one `sub`, `<prefix>:environment:dev`, and that of `devop2-ci-apply-prod` exactly `<prefix>:environment:prod`, both with `StringEquals`, `aud` = `sts.amazonaws.com` and no wildcard.
- [ ] `terraform test` in `bootstrap/`: each apply role has `PowerUserAccess` attached, and its inline policy allows `iam:CreateRole` only on `role/devop2-<env>-*` and only with `iam:PermissionsBoundary` equal to the boundary policy ARN.
- [ ] `terraform test` in `bootstrap/`: the inline policy allows `iam:PassRole` only with `iam:PassedToService` = `ec2.amazonaws.com`, and denies `iam:DeleteRolePermissionsBoundary` and changes to the boundary policy.
- [ ] `terraform test` in `bootstrap/`: no resource in the inline policies matches `devop2-ci-*`, and the dev role has no resource with `devop2-prod-`.
- [ ] `terraform test` in `bootstrap/`: the boundary policy is named `devop2-workload-boundary` and allows `s3:GetObject` on the artifacts bucket under `app/`.
- [ ] `terraform test` in `envs/dev` and `envs/prod`: with the policy from `override_data`, the `permissions_boundary_arn` output of `module.app_iam` equals the overridden ARN.
- [ ] Apply roles trust only their own environment sub claim: the IAM console shows one subject per apply role, as above.
- [ ] By reading `.github/workflows/cd.yml`: the only trigger is `push` to `main`; `apply-dev` runs in the `dev` environment and only when `DEV_AUTO_APPLY` is `true`; `apply-prod` runs in the `prod` environment; each apply job has its own `concurrency` group with `cancel-in-progress: false`; every action is pinned to a full SHA.
- [ ] By reading `.github/workflows/cd.yml`: the prod plan and `build/` are encrypted with `PLAN_ENCRYPTION_KEY` before the upload, the key never appears as a command-line argument, only the encrypted file is uploaded, and `retention-days` is 1.
- [ ] apply-dev runs on push to main in the dev environment: with `DEV_AUTO_APPLY = true`, a merge to `main` starts `apply-dev`, the run page shows the deployment to `dev`, and the job applies.
- [ ] With `DEV_AUTO_APPLY` unset or `false`, a merge to `main` skips `apply-dev`.
- [ ] The prod plan is encrypted before it is uploaded as an artifact: the engineer downloads the artifact from the run page and sees that it is not a readable archive or plan (for example `gpg --list-packets` shows a symmetrically encrypted packet; tool to match the dev's choice).
- [ ] apply-prod waits for a required reviewer and applies the saved plan: the run page shows "Waiting for review" on `apply-prod`; after the approval, the job log shows `terraform apply` of the downloaded `tfplan` and no new plan, and the "Apply complete!" numbers match the "Plan:" line of `plan-prod`.
- [ ] ADR 0006 records the apply role permissions, the boundary, the plan encryption and the alternatives.
- [ ] Checkov reports no failed check. Every new skip has an inline reason and a row in ADR 0007. If Checkov reports the IAM write permissions of the apply roles, the reason refers to the boundary and the name prefix, and the TL approves it.
- [ ] At the end of the session, prod and dev are torn down by hand (`docs/runbook.md`, "Tear down prod (Task 11)" and "End-of-session checklist"), and `DEV_AUTO_APPLY` is set back to `false`.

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

- Task 08: the input `permissions_boundary_arn` of `modules/app-iam`.
- Task 11: `envs/prod` and the runbook section "Tear down prod (Task 11)".
- Task 13: the OIDC provider, the plan role, the variable `TF_STATE_BUCKET` and the masked job summary.
- PO decisions 10 and 11 approve the `push` trigger, `id-token: write`, the apply role permissions and `DEV_AUTO_APPLY`.
- The engineer's steps come after the code of all tasks, in task order, on the branch of this task (D-14):
  1. Apply `bootstrap/`, and copy the two apply role ARNs from `terraform output`.
  2. Create the environments `dev` and `prod` (Required reviewers on `prod`, "Prevent self-review" off), the variables `AWS_APPLY_DEV_ROLE_ARN`, `AWS_APPLY_PROD_ROLE_ARN` and `DEV_AUTO_APPLY`, and the secret `PLAN_ENCRYPTION_KEY`.
  3. Merge the pull request with "Create a merge commit"; the push to `main` starts `cd.yml`.
  4. Approve `apply-prod` only when prod should run. Otherwise reject the deployment; rejecting does not touch AWS.
- The first apply by an apply role may hit `AccessDenied` for an IAM action that the inline policy lacks. The fix is a change to the inline policy in bootstrap, never a wider policy such as `IAMFullAccess`.
- The AWS CLI is signed in on the engineer's machine for the bootstrap apply and the teardown.

## Estimate

4-6 hours

## Cost

- IAM roles and policies, STS calls and GitHub environments: no charge expected (to verify in the IAM documentation and on the GitHub billing page).
- Artifacts: a plan and a small zip, kept 1 day; within the free artifact storage of a public repository (to verify on the GitHub Actions billing page).
- The real cost risk is what the pipeline builds: dev costs about 0.128 USD per hour (Task 09) and prod about 0.218 USD per hour (Task 11) while they run (`docs/cost-estimate.md`, section 1, checked 2026-12-17). A merge with `DEV_AUTO_APPLY = true` starts dev, and an approved `apply-prod` starts prod. Tear both down by hand at the end of the session and set `DEV_AUTO_APPLY` to `false`.

