# 5. GitHub Actions gets AWS credentials through OIDC

- Date: 2026-12-22
- Status: Accepted

## Context

From Task 13 every pull request into `main` shows the Terraform plans of dev and prod. A plan reads the state from S3 and refreshes every resource, so the CI job needs AWS credentials. Later tasks need more: deployments from CI (Task 14) and a scheduled drift check (Task 15).

The repository is public. A long-lived access key stored as a GitHub secret does not expire, must be rotated by hand, and works from anywhere once it leaks, for example through a log line, a compromised third-party action or a stolen GitHub session.

GitHub Actions can give each job a signed OpenID Connect (OIDC) token from the issuer `https://token.actions.githubusercontent.com`. AWS STS exchanges it for temporary credentials of an IAM role (`AssumeRoleWithWebIdentity`) when the trust policy of the role accepts the claims of the token ([GitHub docs, OIDC in AWS](https://docs.github.com/en/actions/security-for-github-actions/security-hardening-your-deployments/configuring-openid-connect-in-amazon-web-services); [GitHub OIDC reference](https://docs.github.com/en/actions/reference/security/oidc), read 2026-12-22). Two claims matter:

- `aud`, the audience. `aws-actions/configure-aws-credentials` asks for `sts.amazonaws.com` by default.
- `sub`, the subject. It names the repository and the trigger: `<repo>:pull_request` for a pull request, `<repo>:ref:refs/heads/<branch>` for a job on a branch, `<repo>:environment:<name>` for a job in a GitHub environment. A job that names an environment always gets the environment form.

Repositories created after 2026-07-15 use the immutable subject format, `repo:<owner>@<owner ID>/<repository>@<repository ID>`. The previous format holds names only, so a deleted and recreated owner or repository name could produce the same subject for someone else. This repository was created on 2026-12-17, so its tokens carry the IDs.

## Decision

- `bootstrap/` creates `aws_iam_openid_connect_provider.github` for `https://token.actions.githubusercontent.com` with the single client ID `sts.amazonaws.com`. It sets no `thumbprint_list`: the argument is optional in provider 6.75.0, and for GitHub AWS validates the certificate with its own trusted root certificate authorities and ignores thumbprints (provider documentation of `aws_iam_openid_connect_provider`, v6.75.0). `terraform validate` passes without it.
- The subject prefix is the input `github_oidc_subject_prefix`, set in `bootstrap/terraform.tfvars` to `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476`. The owner ID and the repository ID come from the public GitHub API (`https://api.github.com/repos/Chibao78-code/devop2-aws-terraform`, `owner.id` and `id`, read 2026-12-22); they contain no AWS account ID. A validation rule accepts only `repo:<owner>@<digits>/<repository>@<digits>`, so a wildcard, the previous format or a claim after the repository fails the plan.
- The role `devop2-ci-plan`:
  - Trust policy: one statement that allows `sts:AssumeRoleWithWebIdentity` to the OIDC provider, with one `StringEquals` condition: `token.actions.githubusercontent.com:aud` is `sts.amazonaws.com`, and `token.actions.githubusercontent.com:sub` is one of exactly two values:
    - `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:pull_request`, the plan job of a pull request;
    - `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:ref:refs/heads/main`, jobs on `main` without a GitHub environment: the prod plan of Task 14 and the drift check of Task 15.
  - No `StringLike` and no wildcard. A token from another repository, another branch, a tag or a GitHub environment has a different `sub` and is refused.
  - Permissions: the AWS managed policy `ReadOnlyAccess`, and two inline policies:
    - `terraform-state-lock`: `s3:ListBucket` on the state bucket, `s3:GetObject` on `dev/terraform.tfstate` and `prod/terraform.tfstate`, and `s3:GetObject`, `s3:PutObject` and `s3:DeleteObject` on the two `.tflock` objects. A plan takes the state lock, which writes and deletes the lock object (ADR 0002), and it never writes the state.
    - `deny-bootstrap-state`: an explicit `Deny` of `s3:GetObject`, `s3:GetObjectVersion`, `s3:PutObject`, `s3:DeleteObject` and `s3:DeleteObjectVersion` on `bootstrap/*` in the state bucket. `ReadOnlyAccess` allows `s3:Get*` on every object, and the bootstrap state holds the alert and budget email addresses in plain text; a `Deny` wins over every `Allow`. CI never plans `bootstrap/`.
  - `aws_iam_role_policy_attachments_exclusive` and `aws_iam_role_policies_exclusive` keep the role at exactly these three policies.
  - Sessions last at most 3600 seconds.
- `.github/workflows/ci.yml` gets a job `plan` after `checks`, with a matrix of dev and prod. Only this job has `id-token: write`. It runs only when the repository variables `TF_STATE_BUCKET` and `AWS_PLAN_ROLE_ARN` are set, the pull request comes from this repository and the run was not triggered by Dependabot (`github.actor` is the account that triggered the run, not the author of the pull request). It masks the account ID in the log, writes the plan to the job summary with every account ID replaced (12 digits in a row, or with a hyphen after the 4th and 8th digit as the AWS console shows it, `1234-5678-9012`), and uploads no plan file.
- The deployment roles of Task 14 trust `<prefix>:environment:dev` and `<prefix>:environment:prod`, never the two subjects above.

## Consequences

- GitHub stores no AWS secret. The role ARN is a repository variable; it holds the account ID, which is not a secret but is kept out of the public files.
- CI credentials expire after one hour at most. CloudTrail records each `AssumeRoleWithWebIdentity` call; which event fields show the claims of the token is to verify in the first event.
- `ReadOnlyAccess` reads almost everything in the account, including the dev and prod state objects and the objects of the artifacts bucket. Only the bootstrap state is denied (`deny-bootstrap-state`). The dev and prod states must not hold secrets that the plan role should not see.
- A plan runs the Terraform code of the pull request with this role. Anyone who can push a branch to this repository can therefore read the account through a pull request. Only the owner has write access, and pull requests from forks are skipped, so this is accepted.
- Every workflow that runs on `main` without a GitHub environment gets the plan role, not only the planned ones. New workflows reach `main` only through a reviewed pull request, so this is accepted.
- The plan role can create and delete the lock objects. A plan job that is killed while it holds the lock (for example by the `cancel-in-progress` setting when a new commit arrives) can leave a stale `.tflock` object; Terraform normally releases the lock when it is interrupted, but if a lock stays, the owner removes it as described in `docs/runbook.md`, "Verify state locking".
- If the repository is renamed, transferred or created again, the subject prefix changes. The owner updates `github_oidc_subject_prefix` and deploys `bootstrap/` again; until then the role refuses every token.
- `plan` is not a required check of the ruleset. Before the variables exist it is skipped, and a skipped required check would block every pull request.
- Whether `ReadOnlyAccess` covers every read of the dev and prod plans (S3 state with SSE-KMS and the key `aws/s3`, the SSM parameter, the SNS topic) is proven only by the first real run.

## Alternatives considered

- **An IAM user with an access key in GitHub secrets.** Simple and works with every tool, but the key lives until someone rotates it, and anyone who gets it can use it from anywhere. Rejected.
- **A self-hosted runner with an instance role.** No key in GitHub, but a machine to run, patch and pay for. GitHub advises against self-hosted runners for public repositories, because anyone can open a pull request and run code on the runner ([GitHub docs, Secure use reference](https://docs.github.com/en/actions/reference/security/secure-use), "Hardening for self-hosted runners", read 2026-12-22). Rejected.
- **A `StringLike` condition with a wildcard subject**, for example `<prefix>:*` or `repo:Chibao78-code/*`. One trust policy for every future workflow, but every branch, tag and environment of the repository, and with the previous format every repository of the owner, would get the role. Rejected: the trust policy lists exact subjects, and a new use adds a subject on purpose.
- **HCP Terraform runs.** Plans would run in HashiCorp's service with its own credentials and state. Rejected: it moves the state out of the S3 backend of ADR 0002 and adds another account to manage.
