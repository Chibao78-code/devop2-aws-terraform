# Task 14: CD with production approval

Milestone: M5 Delivery and governance

## User story

As a DevOps engineer, I want a merge to `main` to deploy dev automatically when I am working, and prod to apply exactly the plan that a reviewer approved, with apply roles that cannot raise their own privileges, so that every change reaches production through the same reviewed path and nobody applies from a laptop.

## Business problem

- Problem 8: changes are not reviewed. A merge to `main` deploys dev, then plans prod when prod exists. The prod plan waits in the GitHub environment `prod` until a required reviewer approves it, and the job applies that saved plan, not a new one. The first prod deployment goes through the same path, started by hand.
- Problem 4 (shared access keys, too much privilege) for CI: each environment has its own apply role, which trusts only the OIDC subject of its own GitHub environment. The apply roles can manage IAM roles only under their own name prefix, and only with the permissions boundary `devop2-workload-boundary`, so a pipeline change cannot create an admin role.
- Problem 10: the bill grows without explanation. dev is rebuilt after a merge only while the repository variable `DEV_AUTO_APPLY` is `true`, so a merge after the end-of-session teardown does not start a NAT gateway and a load balancer again. While prod is torn down, a merge skips the prod plan, so it never offers an approval that would rebuild prod.

## Scope

The owner approved the `push` trigger on `main`, `id-token: write` on the jobs that assume a role, the apply role permissions below (`PowerUserAccess` plus IAM limited to the names `devop2-<env>-*`) and the switch `DEV_AUTO_APPLY`. The tech lead approved the manual trigger `workflow_dispatch` without inputs: a manual run of the workflow on `main` is the only way this pipeline builds prod from an empty state, for the first deployment or after a teardown. The OIDC subjects are the ones in the table of Task 13 (`docs/backlog/task-13.md`, Scope).

- `bootstrap/`:
  - `aws_iam_policy.workload_boundary`, named `devop2-workload-boundary`, written with `jsonencode()`. It is the upper limit for every role that an apply role creates. Assumption for its content: the actions that `AmazonSSMManagedInstanceCore` allows (list to verify in the [AWS managed policy reference](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/AmazonSSMManagedInstanceCore.html)) and `s3:GetObject` on `arn:aws:s3:::<artifacts bucket>/app/*`. The app role of Task 08 then keeps exactly its current permissions.
  - `aws_iam_role.ci_apply_dev` (`devop2-ci-apply-dev`) and `aws_iam_role.ci_apply_prod` (`devop2-ci-apply-prod`). The two roles may come from one `for_each` over `dev` and `prod`, keyed by the environment. The CI roles keep the names `devop2-ci-*`, which lie outside the prefix that the apply roles can change.
    - Trust policy written with `jsonencode()`: one statement, action `sts:AssumeRoleWithWebIdentity`, the OIDC provider of Task 13, and `StringEquals` on `aud` = `sts.amazonaws.com` and `sub` = exactly `<prefix>:environment:dev` for the dev role and `<prefix>:environment:prod` for the prod role. A job gets that subject only when it runs in the GitHub environment of the same name ([GitHub OIDC reference](https://docs.github.com/en/actions/reference/security/oidc)).
    - The AWS managed policy `arn:aws:iam::aws:policy/PowerUserAccess` (ARN to verify). It allows all services except most of IAM and Organizations; which IAM actions it still allows (for example service-linked roles): to verify in the managed policy reference.
    - An inline IAM policy written with `jsonencode()`, for `<env>` = the environment of the role:
      - `iam:CreateRole`, `iam:PutRolePolicy`, `iam:AttachRolePolicy`, `iam:DetachRolePolicy`, `iam:DeleteRolePolicy` and `iam:PutRolePermissionsBoundary` on `arn:aws:iam::<account>:role/devop2-<env>-*`, only with the condition `iam:PermissionsBoundary` equal to the ARN of `devop2-workload-boundary` (condition key support per action to verify in the IAM service authorization reference).
      - Read, tag and delete actions on the same roles, and the instance profile actions on `arn:aws:iam::<account>:instance-profile/devop2-<env>-*`. The exact list comes from the calls that Terraform makes for `modules/app-iam`; to verify on the first apply (CloudTrail shows `AccessDenied` events).
      - `iam:PassRole` on `role/devop2-<env>-*`, only with the condition `iam:PassedToService` = `ec2.amazonaws.com`.
      - The read actions that `data "aws_iam_policy"` needs to find the boundary by name (to verify in the provider source or with CloudTrail).
      - An explicit Deny of `iam:DeleteRolePermissionsBoundary` on every role, and of `iam:CreatePolicyVersion`, `iam:DeletePolicy`, `iam:DeletePolicyVersion` and `iam:SetDefaultPolicyVersion` on the boundary policy.
      - The account ID comes from `data "aws_caller_identity"`, never from the code.
    - The prefix `devop2-<env>-` does not match `devop2-ci-*` or `devop2-workload-boundary`, so an apply role cannot change the CI roles or the boundary.
    - An explicit Deny of the write actions on the bootstrap resources, because `PowerUserAccess` allows changes to most of them and a deployment never needs to change them. An explicit Deny wins over every Allow, also over a policy attached later. The resources:
      - the bucket-level settings of the state bucket and the artifacts bucket (for example `s3:PutBucketPolicy`, `s3:DeleteBucketPolicy`, `s3:PutBucketVersioning`, `s3:PutEncryptionConfiguration`, `s3:PutBucketPublicAccessBlock`, `s3:PutLifecycleConfiguration`, `s3:DeleteBucket`), on the bucket ARNs only, not on `<bucket>/*`;
      - the KMS key of the alerts topic (alias `alias/devop2-alerts`) and the SNS topic `devop2-alerts`;
      - the SSM parameter `/devop2/artifacts-bucket-name`;
      - the budget `devop2-bootstrap-monthly-budget`;
      - the GitHub OIDC provider and the roles `devop2-ci-*`. `PowerUserAccess` already leaves out most IAM actions; the Deny keeps it that way if an Allow is added later.
      - The exact action names per service: to verify in the Service Authorization Reference. The resource ARNs come from the bootstrap resources themselves and `data "aws_caller_identity"`, never from the code. Whether the Deny is part of `manage-workload-roles`, `terraform-state` or a new inline policy is the dev's choice.
      - Not denied: object actions, so a deployment still writes its release under `app/<env>/*` and its own state; `s3:ListBucket`; and the read actions that the roots use to find the SSM parameter, the topic and the boundary by name.
  - Outputs: `ci_apply_dev_role_arn`, `ci_apply_prod_role_arn` and `workload_boundary_policy_name`. The ARNs are printed on the engineer's screen only and go into repository secrets (the first design used repository variables; see the GitHub settings below).
- Roots `envs/dev` and `envs/prod` (same files, Task 11):
  - `data "aws_iam_policy" "workload_boundary"` with the name `devop2-workload-boundary`, found by name because its ARN contains the account ID, and its ARN passed to `module "app_iam"` as `permissions_boundary_arn` (input added in Task 08).
  - `modules/app-iam`: new output `permissions_boundary_arn`, read from the role, so the root tests can check it (a root test reads module outputs only, R4-01).
  - Tests replace the policy with `override_data`.
- `.github/workflows/cd.yml` (new):
  - Triggers: `push` to `main`, and `workflow_dispatch` without inputs. A manual run on `main` builds prod the first time or rebuilds it after a teardown (see `plan-prod`). A manual run on `main` gets the same subjects as a push (`<prefix>:ref:refs/heads/main` without an environment, `<prefix>:environment:<env>` in an environment). A manual run on another branch cannot get credentials: the plan role trusts only `main`, and both GitHub environments allow deployments from `main` only. Workflow-level `permissions: contents: read`; `id-token: write` only on the jobs that assume a role.
  - Every action is pinned to a full commit SHA with the version in a comment; SHAs and versions are looked up at implementation time. Variables and secrets reach scripts through `env:` entries, never through `${{ }}` inside `run`.
  - Every role ARN comes from a repository secret (`secrets.AWS_APPLY_DEV_ROLE_ARN`, `secrets.AWS_PLAN_ROLE_ARN`, `secrets.AWS_APPLY_PROD_ROLE_ARN`). A job-level `if` cannot read secrets, so every job is switched on by `vars.TF_STATE_BUCKET != ''`; a job that starts while its secret is missing fails at **Configure AWS credentials**.
  - Every step that runs a Terraform plan or deployment turns workflow commands off around Terraform with `::stop-commands::` and a random token, and on again on every path, because Terraform prints values read from AWS (header of `.github/workflows/cd.yml`).
  - Job `deploy-dev`:
    - Runs only when `github.ref` is `refs/heads/main`, `vars.DEV_AUTO_APPLY == 'true'` and `vars.TF_STATE_BUCKET` is set. The same rule holds for a manual run (assumption: the simplest rule; a manual run is about prod and does not change the rule for dev).
    - `environment: dev`, so the token subject is `<prefix>:environment:dev`.
    - `concurrency` group `cd-dev`, `cancel-in-progress: false`, so two merges never deploy at the same time and a newer run never cancels a running deployment. A manual cancel or `timeout-minutes` (60) still can, and Terraform cannot stop cleanly in the about 10 seconds that the runner gives it: it can leave the lock object and resources that exist in AWS but not in the state. Never cancel a running deployment; recovery is in `docs/runbook.md`, "A deployment job was cancelled or timed out (Task 16)".
    - Steps: checkout, Terraform 1.17.3, credentials with `secrets.AWS_APPLY_DEV_ROLE_ARN`, `terraform init` with the bucket, `terraform plan -lock-timeout=60s -out=tfplan`, `terraform apply -input=false -lock-timeout=60s tfplan`, and the masked plan in the job summary as in Task 13.
  - Job `plan-prod`:
    - Runs after `deploy-dev` has succeeded or was skipped, never after a failed or cancelled `deploy-dev`. Current code: `!cancelled() && (needs.deploy-dev.result == 'success' || needs.deploy-dev.result == 'skipped') && github.ref == 'refs/heads/main' && vars.TF_STATE_BUCKET != ''`.
    - No GitHub environment, so the subject is `<prefix>:ref:refs/heads/main` and the plan role of Task 13 is used, with `secrets.AWS_PLAN_ROLE_ARN`.
    - Empty state: after `terraform init`, `terraform state list` in `envs/prod`, as in the drift workflow of Task 15. When it prints nothing, prod is torn down or was never built. When the run was started by a push (`github.event_name` is `push`), the job writes "skipped: prod state is empty" to the job summary, makes no plan, uploads nothing, sets the job output to "no changes" and ends with success. Without this step, every merge while prod is torn down would plan a full create and ask for an approval that would rebuild prod. Whether a missing state object and a state without resources both print nothing: to verify on the first run.
    - When the run was started by hand (`github.event_name` is `workflow_dispatch`) and the state is empty, the job plans as below, so the plan is a full create of prod. With a state that is not empty, a push and a manual run do the same.
    - `terraform plan -input=false -detailed-exitcode -lock-timeout=60s -out=tfplan` in `envs/prod`. This plan saves a file that `deploy-prod` deploys, so it takes the lock of prod, unlike the plans of pull requests and of the drift check. Exit code 0 means no changes, 2 means changes, 1 means an error ([terraform plan](https://developer.hashicorp.com/terraform/cli/commands/plan)). The job passes on 0 and 2, fails on 1, and sets a job output that says whether there are changes.
    - The masked plan in the job summary, so the reviewer reads it before approving.
    - When the plan has changes: pack `tfplan` and the `build/` folder of `envs/prod` into one archive (for example with `tar`). The saved plan refers to the zip that the release module wrote into `build/` (Task 07), so `deploy-prod` needs both.
    - Encrypt the archive before the upload, because a plan file holds sensitive values in plain text ([terraform plan](https://developer.hashicorp.com/terraform/cli/commands/plan)): `openssl enc -aes-256-cbc -pbkdf2 -salt`, with the repository secret `PLAN_ENCRYPTION_KEY` passed through an environment variable (`-pass env:<name>`), never as a command-line argument. `openssl enc` adds no integrity check; a wrong key or a damaged file fails at decryption or when `terraform apply` reads a file that is not a valid plan. Whether `openssl` is on the runner image and the option spelling for the pinned runner: to verify with `openssl enc -help`. Only the encrypted file is uploaded.
    - Upload with `actions/upload-artifact`, `retention-days: 1`.
  - Job `deploy-prod`:
    - `needs: plan-prod`, runs only when the plan has changes (exit code 2), so a merge that does not touch prod, and a merge while prod is torn down, ask for no approval.
    - `environment: prod`. The environment has Required reviewers, so the job waits for the approval before it starts and before it gets the token with the subject `<prefix>:environment:prod` ([GitHub environments](https://docs.github.com/en/actions/managing-workflow-runs-and-deployments/managing-deployments/managing-environments-for-deployment)).
    - `concurrency` group `cd-prod`, shared with `plan-prod`, `cancel-in-progress: false`. As for `deploy-dev`, a manual cancel or `timeout-minutes` (60) can still stop a running deployment; never cancel it. A `deploy-prod` that still waits for review has not started, so rejecting it changes nothing in AWS.
    - Steps: checkout of the same commit, Terraform 1.17.3, credentials with `secrets.AWS_APPLY_PROD_ROLE_ARN`, download the artifact, decrypt it with `openssl enc -d -aes-256-cbc -pbkdf2` and the same key from the environment, unpack `tfplan` and `build/` into `envs/prod`, `terraform init` with the bucket, `terraform apply -input=false -lock-timeout=60s tfplan`. No new plan is made. If the state changed after the plan, Terraform refuses the stale plan, and the run fails instead of applying something nobody reviewed.
  - The decrypted plan and the `build/` folder exist only on the runner and are never uploaded.
- GitHub settings (owner):
  - Environment `dev`: no reviewer. Environment `prod`: Required reviewers with the owner, "Prevent self-review" off, because the owner works alone and must be able to approve their own deploy. The Free plan has environments for public repositories only; this repository is public.
  - Environments `dev` and `prod` allow deployments from the branch `main` only (deployment branch rule), so a job on another branch, including a manual run, cannot get an environment subject.
  - Repository secrets `AWS_APPLY_DEV_ROLE_ARN`, `AWS_APPLY_PROD_ROLE_ARN` and `PLAN_ENCRYPTION_KEY` (a random value of at least 32 bytes, generated on the engineer's machine and never written to a file or the chat; the learning note gives a PowerShell 5.1 command that uses `System.Security.Cryptography.RandomNumberGenerator`), and the repository variable `DEV_AUTO_APPLY`. The first design kept the two role ARNs in repository variables; the final review moved them to secrets, because each ARN holds the account ID and the runner prints the inputs of a step at the top of its public log, where it masks a secret but not a variable (`docs/runbook.md`, "CI plans for pull requests (Task 13)"). The secrets are created before `TF_STATE_BUCKET`, which switches the jobs on.
- ADR 0006, apply role permissions and plan encryption: the decision above; why `PowerUserAccess` plus a prefix-limited IAM policy with a required boundary; the explicit Deny on the bootstrap resources; the plan encrypted with `openssl enc -aes-256-cbc -pbkdf2` and kept 1 day; `DEV_AUTO_APPLY`; the prod plan skipped on a push while the prod state is empty, and the manual run that plans prod from an empty state. Alternatives considered: `AdministratorAccess`; a hand-written policy per service; one AWS account per environment; HCP Terraform; `gpg --symmetric`, which adds an integrity check but whose presence on the runner image is not verified; the first prod deployment from the engineer's machine, which skips the reviewed pipeline path.
- `docs/runbook.md`: a short section on approving or rejecting a prod deployment, on building prod for the first time, or again after a teardown, with a manual run of `cd.yml` on `main`, and on turning `DEV_AUTO_APPLY` on and off (assumption: under "Order of operations"; the section name is the dev's choice).
- Learning note: GitHub environments and required reviewers; the environment subject; saved plans and why `deploy-prod` applies the file; why the plan is encrypted; why an empty prod state skips the plan on a push, and why a manual run (`workflow_dispatch`) plans it; permissions boundaries and how they stop privilege escalation; explicit Deny statements and the policy simulator; `concurrency`; the cost switch.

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
- [ ] `terraform test` in `bootstrap/`: no Allow statement in the inline policies has a resource that matches `devop2-ci-*`, and the dev role has no resource with `devop2-prod-`.
- [ ] `terraform test` in `bootstrap/`: each apply role has an explicit Deny whose resources include the ARNs of the state bucket and the artifacts bucket, the alerts KMS key, the topic `devop2-alerts`, the SSM parameter `/devop2/artifacts-bucket-name`, the budget, the OIDC provider and `role/devop2-ci-*`, and no Deny resource matches `<artifacts bucket>/app/<env>/*` of the role's own environment.
- [ ] The deployment roles cannot change the bootstrap resources but can still write their releases: `aws iam simulate-principal-policy` (read-only) with `devop2-ci-apply-prod` returns `explicitDeny` for `s3:PutBucketPolicy` on the state bucket and on the artifacts bucket, and `allowed` for `s3:PutObject` on `<artifacts bucket>/app/prod/app-test.zip`. The evidence masks the account ID.
- [ ] `terraform test` in `bootstrap/`: the boundary policy is named `devop2-workload-boundary` and allows `s3:GetObject` on the artifacts bucket under `app/`.
- [ ] `terraform test` in `envs/dev` and `envs/prod`: with the policy from `override_data`, the `permissions_boundary_arn` output of `module.app_iam` equals the overridden ARN.
- [ ] Apply roles trust only their own environment sub claim: the IAM console shows one subject per apply role, as above.
- [ ] By reading `.github/workflows/cd.yml`: the only triggers are `push` to `main` and `workflow_dispatch` without inputs; `deploy-dev` runs in the `dev` environment and only when `DEV_AUTO_APPLY` is `true`; `deploy-prod` runs in the `prod` environment and only when `plan-prod` found changes; each deploy job has its own `concurrency` group with `cancel-in-progress: false`; every `role-to-assume` reads a repository secret and every job condition checks `vars.TF_STATE_BUCKET`; every action is pinned to a full SHA.
- [ ] By reading `.github/workflows/cd.yml`: `plan-prod` runs `terraform state list` before the plan; when it prints nothing and the run was started by a push, the job writes "skipped: prod state is empty" to the job summary, makes no plan, uploads no artifact and ends with success, so `deploy-prod` is skipped; when it prints nothing and the run was started by hand (`workflow_dispatch`), the job plans prod.
- [ ] By reading `.github/workflows/cd.yml`: the prod plan and `build/` are encrypted with `openssl enc -aes-256-cbc -pbkdf2` and `PLAN_ENCRYPTION_KEY` before the upload, the key never appears as a command-line argument, only the encrypted file is uploaded, and `retention-days` is 1.
- [ ] deploy-dev runs on push to main in the dev environment: with `DEV_AUTO_APPLY = true`, a merge to `main` starts `deploy-dev`, the run page shows the deployment to `dev`, and the job applies.
- [ ] With `DEV_AUTO_APPLY` unset or `false`, a merge to `main` skips `deploy-dev`.
- [ ] The prod plan is encrypted before it is uploaded as an artifact: the engineer downloads the artifact from the run page, and the file inside is not a readable archive or plan; its first 8 bytes are the `Salted__` header that `openssl enc -salt` writes.
- [ ] deploy-prod waits for a required reviewer and runs the saved plan: the run page shows "Waiting for review" on `deploy-prod`; after the approval, the job log shows `terraform apply` of the downloaded `tfplan` and no new plan, and the "Apply complete!" numbers match the "Plan:" line of `plan-prod`.
- [ ] While prod is torn down (or was never built), a merge to `main` shows "skipped: prod state is empty" in the summary of `plan-prod`, skips `deploy-prod` and asks for no approval.
- [ ] The first prod deployment, and a rebuild after a teardown, is a manual run: **Actions**, **CD**, **Run workflow** on `main`, with no input to fill in; `plan-prod` plans a full create of prod, and `deploy-prod` waits for the review as above.
- [ ] A merge that changes nothing in prod, while prod is deployed: `plan-prod` reports no changes, and `deploy-prod` is skipped without asking for a review.
- [ ] The environments `dev` and `prod` allow deployments from `main` only: the environment settings show the deployment branch rule.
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
- Task 13: the OIDC provider, the plan role, the secret `AWS_PLAN_ROLE_ARN`, the variable `TF_STATE_BUCKET` and the masked job summary.
- The owner approved the `push` trigger, `id-token: write`, the apply role permissions and `DEV_AUTO_APPLY`.
- The engineer does these steps at the end of the project, in task order, on the branch of this task:
  1. Apply `bootstrap/`, copy the two apply role ARNs from `terraform output`, and run the read-only policy simulation of the evidence (section "Deployment roles and bootstrap resources").
  2. Create the environments `dev` and `prod` (both with deployments from `main` only; Required reviewers on `prod`, "Prevent self-review" off), the secrets `AWS_APPLY_DEV_ROLE_ARN`, `AWS_APPLY_PROD_ROLE_ARN` and `PLAN_ENCRYPTION_KEY`, and the variable `DEV_AUTO_APPLY`.
  3. Merge the pull request with "Create a merge commit"; the push to `main` starts `cd.yml`. prod is still empty, so `plan-prod` is skipped.
  4. Build prod with a manual run of `cd.yml` on `main`, and approve `deploy-prod`. Reject a deployment when prod should not change; rejecting does not touch AWS.
- The first apply by an apply role may hit `AccessDenied` for an IAM action that the inline policy lacks. The fix is a change to the inline policy in bootstrap, never a wider policy such as `IAMFullAccess`.
- The AWS CLI is signed in on the engineer's machine for the bootstrap apply and the teardown.

## Estimate

4-6 hours

## Cost

- IAM roles and policies, STS calls and GitHub environments: no charge expected (to verify in the IAM documentation and on the GitHub billing page).
- Artifacts: a plan and a small zip, kept 1 day; within the free artifact storage of a public repository (to verify on the GitHub Actions billing page).
- The real cost risk is what the pipeline builds: dev costs about 0.128 USD per hour (Task 09) and prod about 0.218 USD per hour (Task 11) while they run (`docs/cost-estimate.md`, section 1, checked 2026-12-17). A merge with `DEV_AUTO_APPLY = true` starts dev, and only a manual run of `cd.yml` followed by an approval starts prod from an empty state. Tear both down by hand at the end of the session and set `DEV_AUTO_APPLY` to `false`.
