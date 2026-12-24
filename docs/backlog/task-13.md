# Task 13: CI for pull requests with OIDC

Milestone: M5 Delivery and governance

## User story

As a DevOps engineer, I want every pull request to run the quality checks and show the Terraform plans of dev and prod, with AWS access through short-lived OIDC credentials and a read-only role, so that reviewers see exactly what a change will do before it is merged, and no AWS access key is stored in GitHub.

## Business problem

- Problem 8: changes are not reviewed. Every pull request runs `scripts/check.ps1` (job `checks`, already in place) and a new job `plan` that writes the dev and prod plans to the job summary. The ruleset of `main` blocks the merge while `checks` fails, so a pull request with a `terraform fmt` error cannot be merged.
- Problem 4 (shared access keys) for CI: GitHub Actions gets temporary credentials from AWS STS with its OIDC token. No access key exists for CI, and the plan role can read but not change resources.

## Scope

OIDC subjects that the project uses, with `<prefix>` = the subject prefix below ([GitHub OIDC reference](https://docs.github.com/en/actions/reference/security/oidc)):

| Workflow event | Subject (`sub`) | Role |
|---|---|---|
| Pull request into `main` | `<prefix>:pull_request` | `devop2-ci-plan` (this task) |
| Job on `main` without a GitHub environment (prod plan, drift) | `<prefix>:ref:refs/heads/main` | `devop2-ci-plan` (Tasks 14 and 15) |
| Job in the GitHub environment `dev` or `prod` | `<prefix>:environment:<env>` | `devop2-ci-apply-<env>` (Task 14) |

- `bootstrap/`:
  - `aws_iam_openid_connect_provider.github`: URL `https://token.actions.githubusercontent.com`, client ID (audience) `sts.amazonaws.com` ([GitHub docs](https://docs.github.com/en/actions/security-for-github-actions/security-hardening-your-deployments/configuring-openid-connect-in-amazon-web-services)). Whether `thumbprint_list` is required or optional in provider v6.75.0: to verify with `terraform providers schema -json`.
  - New variable for the subject prefix of this repository (assumption: `github_oidc_subject_prefix`, string), set in `bootstrap/terraform.tfvars` to `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476`. The repository was created after 2026-07-15, so GitHub uses the immutable subject format with the owner ID and the repository ID ([GitHub OIDC reference](https://docs.github.com/en/actions/reference/security/oidc)); the two IDs were read from the GitHub API on 2026-12-21. The IDs are public and contain no account ID. Validation: the value starts with `repo:` and contains no `*`.
  - `aws_iam_role.ci_plan`, named `devop2-ci-plan`:
    - Trust policy written with `jsonencode()`: one statement, effect Allow, action `sts:AssumeRoleWithWebIdentity`, the federated principal of the OIDC provider, and a `StringEquals` condition on `token.actions.githubusercontent.com:aud` = `sts.amazonaws.com` and `token.actions.githubusercontent.com:sub` = exactly `<prefix>:pull_request` and `<prefix>:ref:refs/heads/main`. No `StringLike`, no wildcard. The second subject is used by `plan-prod` in Task 14 and by the drift workflow in Task 15, which run on `main` without a GitHub environment.
    - The AWS managed policy `arn:aws:iam::aws:policy/ReadOnlyAccess` (the code builds the ARN with the partition: `arn:${local.partition}:iam::aws:policy/ReadOnlyAccess`).
    - The inline policy `terraform-state-lock`, written with `jsonencode()`, with the S3 backend permissions of a plan: `s3:ListBucket` on the state bucket; `s3:GetObject` on `dev/terraform.tfstate` and `prod/terraform.tfstate`; and `s3:GetObject`, `s3:PutObject` and `s3:DeleteObject` on `dev/terraform.tfstate.tflock` and `prod/terraform.tfstate.tflock`. A plan that takes the state lock writes and deletes the `.tflock` object (ADR 0002; `docs/runbook.md`, "Verify state locking"), and a plan never writes the state. `ReadOnlyAccess` already grants the reads; they are listed so the role keeps them if that policy changes. Current code: the plan of a pull request (this task) and the drift plan (Task 15) run with `-lock=false` and take no lock; `plan-prod` of Task 14, which uses the same role, still takes the lock of prod (`-lock-timeout=60s` in `.github/workflows/cd.yml`), so the role keeps the lock permissions.
    - The inline policy `deny-bootstrap-state`: an explicit Deny of `s3:GetObject`, `s3:GetObjectVersion`, `s3:PutObject`, `s3:DeleteObject` and `s3:DeleteObjectVersion` on `bootstrap/*` in the state bucket. `ReadOnlyAccess` allows reading every object, and the bootstrap state holds the alert and budget email addresses in plain text; a Deny wins over every Allow, and CI never plans `bootstrap/` (ADR 0005).
    - `aws_iam_role_policy_attachments_exclusive` and `aws_iam_role_policies_exclusive` keep the role at exactly these three policies, so a policy attached by hand shows up in the next plan.
    - Whether `ReadOnlyAccess` covers everything a plan reads (S3 state objects, the SSM parameter of Task 07, the SNS topic of Task 12, the boundary policy of Task 14): to verify on the first real run. The state and lock objects use SSE-KMS with `aws/s3`; whether the key policy of `aws/s3` lets the role decrypt and write them without an IAM statement for KMS: to verify on the first run (same question as Task 08).
  - Outputs: `github_oidc_provider_arn` and `ci_plan_role_arn`. They are printed on the engineer's screen only; the role ARN goes into the repository secret `AWS_PLAN_ROLE_ARN`, never into a file. The first design used a repository variable; the final review moved the ARN to a secret, because the ARN holds the account ID and the runner prints the inputs of every step at the top of its public log, before the AWS action can mask the account ID, and masks a secret there but prints a variable as it is ([GitHub docs, variables](https://docs.github.com/en/actions/concepts/workflows-and-actions/variables), read 2026-12-24, as cited in `docs/runbook.md`, "CI plans for pull requests (Task 13)").
- `.github/workflows/ci.yml`, new job `plan`:
  - `needs: checks`, `runs-on` the same runner as `checks`, a timeout.
  - Job-level `permissions`: `id-token: write` and `contents: read`. The workflow-level `permissions: contents: read` stays.
  - Skipped until the repository variable `TF_STATE_BUCKET` is set, so pull requests stay green before the owner has set it. A job-level `if` can read `vars` but not `secrets` ([GitHub docs, contexts reference](https://docs.github.com/en/actions/reference/workflows-and-actions/contexts), "Context availability"), so the variable is the switch of the job. The owner creates the secret `AWS_PLAN_ROLE_ARN` before the variable; a job that starts while the secret is missing fails at **Configure AWS credentials**.
  - Skipped for pull requests from forks and for runs triggered by Dependabot. Current code (`.github/workflows/ci.yml`, job `plan`): `vars.TF_STATE_BUCKET != '' && github.event.pull_request.head.repo.full_name == github.repository && github.actor != 'dependabot[bot]'`. A run from a fork gets no write permission and therefore no OIDC token. `github.actor` is the account that triggered the first run of the workflow, not the author of the pull request, so when the owner pushes to a Dependabot branch or reopens its pull request, the plan runs.
  - `strategy.matrix` with `env: [dev, prod]` and `fail-fast: false`. `defaults.run` sets `shell: bash` and `working-directory: envs/${{ matrix.env }}`; the job sets `TF_IN_AUTOMATION: "true"`.
  - Steps:
    1. `actions/checkout` and `hashicorp/setup-terraform` with the same SHAs, version 1.17.3 and `terraform_wrapper: false` as `checks`.
    2. `aws-actions/configure-aws-credentials`, pinned to a full commit SHA with the version in a comment. The SHA and the version are looked up on GitHub at implementation time, never invented. `role-to-assume` from `secrets.AWS_PLAN_ROLE_ARN`, `aws-region: ap-southeast-1` and `mask-aws-account-id: true`. The inputs at the top of the log of this step then show `role-to-assume: ***`.
    3. Read the account ID with `aws sts get-caller-identity` and register it with `::add-mask::`, which masks it in the log of every later step.
    4. `terraform init -input=false -backend-config="bucket=${TF_STATE_BUCKET}"` in `envs/<env>`, with the bucket from `vars.TF_STATE_BUCKET` passed through an `env:` entry of the step, not written into the script with `${{ }}` (script injection; [GitHub security hardening](https://docs.github.com/en/actions/security-for-github-actions/security-guides/security-hardening-for-github-actions)).
    5. `terraform plan -input=false -no-color -lock=false | tee plan.txt`. The text of the plan goes to the log (masked) and to `plan.txt`. There is no `-out=tfplan` and no `terraform show`, so no binary plan file with sensitive values is written on the runner. `shell: bash` runs with `-o pipefail`; the step keeps the exit code of the pipe and ends with it, so a failed plan fails the step.
       - `-lock=false`: the plan saves nothing and writes nothing, so it needs no state lock. The workflow has `concurrency` per pull request with `cancel-in-progress: true`, so a new push cancels a running plan, and a cancelled Terraform does not get to release a lock; without a lock nothing is left behind. A plan that runs while a deployment of the same environment runs can show the changes that the deployment is making; run the job again after the deployment (`docs/runbook.md`, "CI plans for pull requests (Task 13)").
       - The plan prints values read from AWS, and the runner reads a line that starts with `::` as a workflow command. The step turns workflow commands off before the plan with `::stop-commands::` and a random token (`openssl rand -hex 16`), and on again with the token after it (GitHub docs, Workflow commands, "Stopping and starting workflow commands", as cited in `.github/workflows/ci.yml`).
    6. Write the plan to the job summary (`$GITHUB_STEP_SUMMARY`): `sed -E 's/[0-9]{4}-?[0-9]{4}-?[0-9]{4}/************/g'` replaces every account ID with a mask and writes `plan-masked.txt`. The pattern matches 12 digits in a row, as AWS APIs and Terraform print an account ID, and the same digits with an optional hyphen after the 4th and the 8th digit, as the AWS console shows it (`1234-5678-9012`); the summary gets a heading, the first `Plan:` or `No changes.` line, and the masked plan inside a collapsible block. Whether `::add-mask::` also masks the job summary: to verify; the replacement in the text does not depend on it. The job summary has a size limit (1 MiB per step; to verify); a plan longer than 900,000 bytes is cut with a note.
  - No plan file is saved, and nothing is uploaded as an artifact in this task.
  - No new trigger: the workflow still runs on `pull_request` into `main`.
- Ruleset of `main` (owner): the required check stays `checks`. `plan` is not a required check, because it is skipped until the variable `TF_STATE_BUCKET` exists and for pull requests from forks and Dependabot.
- ADR 0005, OIDC for CI: decision, the exact `sub` values, the read-only plan role and the lock permissions. Alternatives considered: an IAM user with access keys in GitHub secrets; a self-hosted runner with an instance role; HCP Terraform. Consequence: the plan role can read every object in the account, including state, so the state must not hold secrets that the plan role should not see.
- `docs/runbook.md`, section "Backend configuration file": the CI line already exists. Current code: the section "CI plans for pull requests (Task 13)" says how to set the secret `AWS_PLAN_ROLE_ARN` and then the variable `TF_STATE_BUCKET`, why the plan takes no lock, and what to do when the job fails.
- Learning note: what an OIDC token is; `aud` and `sub`; why an exact `sub` and no wildcard; the immutable subject format; `id-token: write`; how the plan reaches the job summary; why the account ID is masked.

## Out of scope

- Apply from CI, the apply roles, GitHub environments and the encrypted plan artifact (Task 14).
- The drift workflow (Task 15).
- A plan for `bootstrap/` in CI. Bootstrap is applied by hand.
- Posting the plan as a pull request comment. The job summary needs no write permission on pull requests.
- Checkov scanning of the workflows. `.checkov.yaml` scans the `terraform` framework only.

## Acceptance criteria

- [ ] `terraform test` in `bootstrap/` (mock provider): the OIDC provider has URL `https://token.actions.githubusercontent.com` and the single client ID `sts.amazonaws.com`.
- [ ] `terraform test` in `bootstrap/`: the trust policy of `devop2-ci-plan` has exactly one statement, with action `sts:AssumeRoleWithWebIdentity`, the OIDC provider as federated principal, and a `StringEquals` condition with `aud` = `sts.amazonaws.com` and `sub` = exactly the two subjects `<prefix>:pull_request` and `<prefix>:ref:refs/heads/main`.
- [ ] `terraform test` in `bootstrap/`: the trust policy has no `StringLike` condition, and no `sub` value contains `*`.
- [ ] `terraform test` in `bootstrap/`: a subject prefix with `*`, or one that does not start with `repo:`, fails validation (`expect_failures`).
- [ ] `terraform test` in `bootstrap/`: the only managed policy attached is `ReadOnlyAccess`. The inline policy `terraform-state-lock` allows only `s3:ListBucket` on the state bucket, `s3:GetObject` on the dev and prod state objects, and `s3:GetObject`, `s3:PutObject` and `s3:DeleteObject` on the two `.tflock` objects of dev and prod; it allows no `s3:PutObject` on a state object. The inline policy `deny-bootstrap-state` denies `s3:GetObject`, `s3:GetObjectVersion`, `s3:PutObject`, `s3:DeleteObject` and `s3:DeleteObjectVersion` on `bootstrap/*` in the state bucket.
- [ ] GitHub OIDC provider and a read-only plan role whose trust policy lists exact sub claims, without wildcards: the engineer applies `bootstrap/`, and the IAM console shows the provider and the trust policy of `devop2-ci-plan` with the two exact subjects.
- [ ] By reading `.github/workflows/ci.yml`: `plan` needs `checks`; only `plan` has `id-token: write`; the job is skipped until the variable `TF_STATE_BUCKET` is set and when the pull request comes from a fork or the run was triggered by Dependabot; `role-to-assume` reads the secret `AWS_PLAN_ROLE_ARN`; the plan runs with `-lock=false` between `::stop-commands::` and its token; every new action is pinned to a full commit SHA with the version in a comment; no `${{ }}` expression with a variable is written into a `run` script.
- [ ] Before the owner sets the variable `TF_STATE_BUCKET`, a pull request shows `checks` green and `plan` skipped.
- [ ] The plan job runs for dev and prod and writes the plan to the job summary with the account ID masked: after the secret and the variable are set, a pull request shows two `plan` runs, each with a plan in the summary, a search of the summary and the log for the 12-digit account ID finds nothing, and the inputs of **Configure AWS credentials** show `role-to-assume: ***`.
- [ ] Tokens that must be refused are refused. Assumption: the `terraform test` runs above are the proof, because a live negative run would need a new trigger such as `workflow_dispatch` on another branch, which this task does not add. The evidence copies the trust policy from the IAM console, so a reviewer can see that a token from another repository, another branch or an environment matches no listed `sub`.
- [ ] A pull request with a `terraform fmt` error cannot be merged: the owner opens a pull request with a badly formatted `.tf` file; `checks` fails and the merge button is blocked by the ruleset.
- [ ] ADR 0005 records the OIDC decision, the exact subjects and the alternatives.
- [ ] Checkov reports no failed check. Every new skip has an inline reason and a row in ADR 0007.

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

- Task 02: the state bucket and `docs/runbook.md`, "Backend configuration file", which already gives the CI form of `terraform init`.
- Task 11: `envs/prod`, so the matrix has two roots.
- Task 12: the SNS topic in bootstrap; the plans read it by name.
- The owner approved `id-token: write` for CI.
- The engineer does these steps at the end of the project, in task order, on the branch of this task:
  1. Apply `bootstrap/` (with `TF_VAR_budget_email` and `TF_VAR_alert_email` set).
  2. In the repository settings, **Secrets and variables**, **Actions**: first tab **Secrets**, create `AWS_PLAN_ROLE_ARN` (from `terraform output -raw ci_plan_role_arn`); then tab **Variables**, create `TF_STATE_BUCKET` (the state bucket name).
  3. Push the branch, open the pull request, and check the two plan runs.
  4. The ruleset of `main` requires `checks` (created after the first run of `checks`, Task 02); open the `terraform fmt` demo pull request, then close it without merging.
- The subject prefix holds the owner ID and the repository ID. If the repository is renamed, transferred or recreated, the IDs change and the variable must be updated.

## Estimate

4-6 hours

## Cost

- IAM roles, OIDC providers and AWS STS calls have no charge (to verify in the IAM documentation).
- GitHub-hosted runners are free for public repositories on standard runners (to verify on the GitHub Actions billing page).
- A plan reads the state from S3: a few requests per run, a fraction of a cent (S3 request prices to verify on https://aws.amazon.com/s3/pricing/).
- A plan creates no resource. The plan role cannot create resources, so CI on pull requests adds no hourly cost.
