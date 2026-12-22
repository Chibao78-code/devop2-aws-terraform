# 6. CI deployment roles with a permissions boundary, and an encrypted, approved prod plan

- Date: 2026-12-22
- Status: Accepted

## Context

From Task 14 a merge to `main` deploys from GitHub Actions instead of from the engineer's machine (`.github/workflows/cd.yml`). Plans already run in CI with the read-only role `devop2-ci-plan` (ADR 0005). A deployment needs a role that can change resources, and the change for prod must be the one that a reviewer read.

Two problems follow.

- **Privilege escalation.** The environments create one IAM role of their own, the instance role of `modules/app-iam` (`devop2-<env>-app`) with its instance profile. A deployment role that may create roles and attach policies can create a new role with `AdministratorAccess` and use it, which makes every limit on the deployment role meaningless. A change to the workflow or to the Terraform code would be enough.
- **The approved plan.** GitHub environments can make a job wait for a required reviewer ([GitHub docs, managing environments](https://docs.github.com/en/actions/managing-workflow-runs-and-deployments/managing-deployments/managing-environments-for-deployment), read 2026-12-22). If the approved job made a new plan, the reviewer would approve one plan and AWS would get another. A saved plan file fixes the change, but it holds sensitive values in plain text ([Terraform docs, `terraform plan`](https://developer.hashicorp.com/terraform/cli/commands/plan)), and an artifact of a public repository must not expose it.

The owner approved `PowerUserAccess` plus IAM limited to the names `devop2-<env>-*` for the deployment roles, the `push` trigger on `main`, `id-token: write` on the jobs that assume a role, and the switch `DEV_AUTO_APPLY`.

## Decision

### Permissions boundary

- `bootstrap/` creates the managed policy `devop2-workload-boundary` (`aws_iam_policy.workload_boundary`). A role with a permissions boundary has only the permissions that both its own policies and the boundary allow ([IAM User Guide, permissions boundaries](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_boundaries.html)).
- The boundary allows exactly the 25 actions of `AmazonSSMManagedInstanceCore` (policy version v2, with `Resource "*"` as in that policy; [AWS managed policy reference](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/AmazonSSMManagedInstanceCore.html), read 2026-12-22) and `s3:GetObject` on `<artifacts bucket>/app/*`. It allows no IAM action, so a role under the boundary can never create or change a role. The app role keeps its permissions: Session Manager from the managed policy, and `app/<env>/*` from its inline policy, a part of `app/*`.
- `envs/dev` and `envs/prod` find the boundary by name with `data "aws_iam_policy"`, because its ARN holds the account ID, and pass it to `module "app_iam"` as `permissions_boundary_arn`.

### Deployment roles

- One role per environment, `devop2-ci-apply-dev` and `devop2-ci-apply-prod`, from one `for_each` over `dev` and `prod` in `bootstrap/main.tf`. Sessions last at most 3600 seconds.
- Trust policy: one statement, `sts:AssumeRoleWithWebIdentity` for the GitHub OIDC provider, `StringEquals` on `aud` = `sts.amazonaws.com` and `sub` = exactly `<prefix>:environment:<env>`. A job gets that subject only when it runs in the GitHub environment of the same name ([GitHub OIDC reference](https://docs.github.com/en/actions/reference/security/oidc)). No wildcard, and neither role trusts the subjects of the plan role.
- Managed policy: `PowerUserAccess`, which allows every service except most of IAM, Organizations and Account, and keeps `iam:CreateServiceLinkedRole`, `iam:DeleteServiceLinkedRole` and `iam:ListRoles` (policy version v12, [AWS managed policy reference](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/PowerUserAccess.html), read 2026-12-22). The load balancer and Auto Scaling need the service-linked roles.
- Inline policy `manage-workload-roles`, only on `role/devop2-<env>-*` and `instance-profile/devop2-<env>-*` (action names and condition keys from the [Service Authorization Reference for IAM](https://docs.aws.amazon.com/service-authorization/latest/reference/list_awsidentityandaccessmanagementiam.html), read 2026-12-22; the calls from the provider source v6.75.0, `internal/service/iam/role.go` and `policy_data_source.go`):
  - `iam:CreateRole`, `iam:PutRolePermissionsBoundary`, `iam:PutRolePolicy`, `iam:DeleteRolePolicy`, `iam:DetachRolePolicy` and `iam:UpdateAssumeRolePolicy` only with the condition `iam:PermissionsBoundary` equal to the boundary ARN. For `CreateRole` and `PutRolePermissionsBoundary` the key is the boundary in the request; for the other actions it is the boundary that the role already has. A role without the boundary cannot be created, given permissions or given a new trust policy.
  - `iam:AttachRolePolicy` only with `iam:PolicyARN` = `AmazonSSMManagedInstanceCore` and the same boundary condition.
  - `iam:PassRole` only with `iam:PassedToService` = `ec2.amazonaws.com`.
  - Reads, tags and deletes of roles and instance profiles, the instance profile actions, `iam:GetPolicy`, `iam:GetPolicyVersion` and `iam:ListPolicyTags` on the boundary and `AmazonSSMManagedInstanceCore`, and `iam:ListPolicies`, which has no resource type, for the lookup by name.
  - An explicit `Deny` of `iam:DeleteRolePermissionsBoundary` on every role, and of `iam:CreatePolicyVersion`, `iam:DeletePolicy`, `iam:DeletePolicyVersion` and `iam:SetDefaultPolicyVersion` on the boundary. A `Deny` wins over every `Allow`, also over a policy that someone attaches by hand later.
- The prefix `devop2-<env>-` matches neither `devop2-ci-*` nor `devop2-workload-boundary`, so a deployment role cannot change the CI roles or the boundary, and the dev role cannot touch `devop2-prod-*`.
- Inline policy `terraform-state`: `s3:ListBucket` on the state bucket, `s3:GetObject` and `s3:PutObject` on `<env>/terraform.tfstate`, and `s3:GetObject`, `s3:PutObject` and `s3:DeleteObject` on its `.tflock` object ([Terraform S3 backend](https://developer.hashicorp.com/terraform/language/backend/s3), "S3 Bucket Permissions"). `PowerUserAccess` already allows all of S3, so two `Deny` statements do the real work: reads, writes and deletes (including object versions) on `bootstrap/*` of the state bucket, whose state holds the alert and budget email addresses, and on the state (`<other env>/*`) and the releases (`app/<other env>/*`) of the other environment.
- `aws_iam_role_policy_attachments_exclusive` and `aws_iam_role_policies_exclusive` keep each role at exactly these three policies.

### The pipeline

- `deploy-dev` runs in the GitHub environment `dev`, only while the repository variable `DEV_AUTO_APPLY` is `true`. It saves a plan and deploys that file.
- `plan-prod` runs without an environment, so it gets the subject `<prefix>:ref:refs/heads/main` and the read-only role. It runs after `deploy-dev` has succeeded or was skipped. When `terraform state list` shows an empty prod state, it makes no plan and writes "skipped: prod state is empty" to the job summary, unless the run is a manual run (`workflow_dispatch`) with the boolean input `create_prod`. Otherwise it plans with `-detailed-exitcode -out=tfplan`: exit code 2 sets the job output `has_changes`, 0 means no change, anything else fails the job.
- When there are changes, `plan-prod` packs `tfplan` and `build/` (the release zip that the saved plan refers to) with `tar`, encrypts the archive with `openssl enc -aes-256-cbc -pbkdf2 -salt -pass env:PLAN_ENCRYPTION_KEY`, and uploads only the encrypted file with `actions/upload-artifact`, `retention-days: 1`. The key is the repository secret `PLAN_ENCRYPTION_KEY`, given to the step as an environment variable, never as a command-line argument.
- `deploy-prod` needs `plan-prod`, runs only when `has_changes` is `true`, and runs in the GitHub environment `prod`, which has Required reviewers. After the approval it downloads, decrypts and unpacks the plan, runs `terraform init`, and deploys that file. It makes no new plan. If the state changed after the plan, Terraform refuses the stale plan and the job fails.
- Each environment has one concurrency group (`cd-dev`, `cd-prod`) with `cancel-in-progress: false`. `plan-prod` and `deploy-prod` share `cd-prod`, so a plan never fights a running deployment for the state lock.
- Both GitHub environments allow deployments from `main` only, and every job also checks `github.ref == 'refs/heads/main'`. The only triggers are `push` to `main` and `workflow_dispatch`, which only accounts with write access can start.

## Consequences

- A pipeline change cannot create a role with more rights than the boundary, cannot remove the boundary from a role and cannot change the boundary itself. The worst a compromised deployment role can do in IAM is create, change or delete `devop2-<env>-*` roles that stay inside the boundary.
- `PowerUserAccess` still reaches every non-IAM resource of the account, including the bootstrap resources: the state and artifacts buckets (their settings, not the denied objects), the KMS key and topic of the alerts, and the budget. A reviewed change to `main` is the only way to use the dev role, and prod waits for a reviewer. Tighter limits on the bootstrap buckets are possible later with more `Deny` statements.
- The inline IAM policy lists the calls that the provider makes today. A new IAM resource in an environment, or a new provider version that calls another action, makes the first deployment fail with `AccessDenied`. The fix is a reviewed change of `manage-workload-roles` in `bootstrap/`, never a wider policy such as `IAMFullAccess`. Which actions are really used is to verify on the first deployment (CloudTrail shows `AccessDenied` events).
- The approved plan is exactly what runs in prod. A second merge while a prod deployment waits makes the older plan stale; the owner rejects the older run or lets it fail.
- `openssl enc` adds no integrity check. A wrong key or a damaged file fails at decryption or when Terraform reads a file that is not a valid plan; `actions/download-artifact` v8 also checks the SHA-256 digest of the artifact by default (`digest-mismatch: error` in its `action.yml`). Whether `openssl` on the runner image supports `-pbkdf2` is to verify on the first run.
- The decrypted plan and `build/` exist only on the runner and are never uploaded. The encrypted artifact expires after one day.
- `DEV_AUTO_APPLY` must be set back to `false` at the end of every session. Without it, a merge after the teardown rebuilds dev and bills by the hour.
- While prod is torn down, merges ask for no approval. The first prod deployment, and a rebuild after a teardown, is a manual run of `cd.yml` with `create_prod` checked.
- Checkov reads the boundary as a policy that grants permissions and reports `CKV_AWS_288`, `CKV_AWS_290` and `CKV_AWS_355`, and the GitHub Actions scan reports `CKV_GHA_7` for the input `create_prod`. The skips and their reasons are in ADR 0007.

## Alternatives considered

- **`AdministratorAccess` on the deployment roles.** Nothing would fail for missing permissions, but a workflow change could do anything in the account, including removing every other control. Rejected.
- **No permissions boundary, only the name prefix.** The deployment role could create `devop2-dev-anything` with `AdministratorAccess` attached and assume it through EC2, so the prefix alone does not stop privilege escalation. Rejected.
- **A hand-written policy per service instead of `PowerUserAccess`.** Least privilege for the non-IAM services too, but the list for VPC, EC2, ELB, Auto Scaling, CloudWatch, S3 and SSM is long and breaks with every new resource type. Possible later, after CloudTrail shows the calls that the deployments really make. Not chosen now.
- **One AWS account per environment.** The strongest isolation between dev and prod, but it needs AWS Organizations, a second bootstrap and cross-account access. Not chosen for a one-person learning project.
- **Uploading the plan without encryption.** Artifacts of a public repository can be downloaded by anyone with read access to the run (to verify for this repository's settings), and the plan holds sensitive values in plain text. Rejected.
- **`gpg --symmetric` instead of `openssl enc`.** It adds an integrity check, but its presence on the runner image is not verified, and the download action already checks the artifact digest. Not chosen.
- **HCP Terraform runs with policy checks and approvals.** Plans, approvals and state in one service, but it moves the state out of the S3 backend of ADR 0002 and adds another account. Rejected.
- **The first prod deployment from the engineer's machine.** No input on the workflow, but the first prod deployment would skip the reviewed pipeline path. Rejected in favour of the manual run with `create_prod`.
