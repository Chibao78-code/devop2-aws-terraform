# Task 08: IAM role for the app instances

Milestone: M3 Application tier

## User story

As a DevOps engineer, I want the app instances to use an IAM role that allows only Session Manager and reading the release artifacts of their own environment, so that no access key is stored on a server and a compromised instance cannot read other releases or change other resources.

## Business problem

- Problem 4: servers exposed to the internet, SSH open, shared access keys. The instances get temporary credentials from their role through an instance profile, so no access key is stored on them. `AmazonSSMManagedInstanceCore` lets engineers use Session Manager instead of SSH. The inline policy allows only `s3:GetObject` on `app/<env>/*`, so a dev instance cannot read prod releases.

## Scope

- Module `modules/app-iam`:
  - Inputs: `name_prefix`; `environment` (`dev` or `prod`, validated); `artifacts_bucket_name`; `permissions_boundary_arn` (string, default `null`).
  - `aws_iam_role.this`:
    - Name `<name_prefix>-app`, for example `devop2-dev-app`.
    - Trust policy written with `jsonencode()`: one statement that allows `sts:AssumeRole` for the service principal `ec2.amazonaws.com`, and nothing else.
    - `permissions_boundary = var.permissions_boundary_arn`. With `null`, the role has no boundary. Task 14 creates the boundary policy and makes the CI apply role require it on every role that role creates. Until then the roots do not set this input.
  - `aws_iam_role_policy_attachment.ssm`: the AWS managed policy `arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore` (ARN to verify in the [AWS managed policy reference](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/AmazonSSMManagedInstanceCore.html)).
  - `aws_iam_role_policy.artifacts` (inline), written with `jsonencode()`: one statement that allows only `s3:GetObject` on `arn:aws:s3:::<artifacts_bucket_name>/app/<environment>/*`. No `s3:ListBucket`, because the instance knows the exact key from its user data. Without `s3:ListBucket`, S3 answers a request for a missing key with 403 instead of 404 (to verify in the S3 `GetObject` API reference); the learning note mentions this for troubleshooting in Task 09.
  - `aws_iam_instance_profile.this`: name `<name_prefix>-app`, with the role.
  - Outputs: `role_name`, `role_arn`, `instance_profile_name` and `instance_profile_arn`.
  - Module README: purpose, inputs, outputs, example.
- Root `envs/dev`: `module "app_iam"` with `name_prefix`, `environment` and the bucket name from the SSM parameter of Task 07 (`insecure_value`). Outputs `app_role_name` and `app_instance_profile_name`.
- Learning note: role, trust policy and permissions policy; instance profile; how an instance gets temporary credentials through the instance metadata service; least privilege; how to read the result of the policy simulator.

## Out of scope

- Instances that use the instance profile (Task 09). The download of a real artifact is tested there.
- KMS permissions. The artifacts bucket uses the AWS managed key `aws/s3`, and downloading an SSE-KMS object needs `kms:Decrypt` on the key ([S3 docs](https://docs.aws.amazon.com/AmazonS3/latest/userguide/UsingKMSEncryption.html)). Whether the key policy of `aws/s3` covers the role without an IAM statement is checked for real in Task 09.
- The permissions boundary and the CI roles (Tasks 13 and 14).
- A policy on the S3 gateway endpoint. The endpoint keeps the default policy (finding R4-06 in `docs/qa/review-task-04.md`); the role policy is the control.
- SSH keys. The launch template of Task 09 sets no key pair.

## Acceptance criteria

- [ ] `terraform test` in `modules/app-iam` (mock provider): the trust policy has exactly one statement, with effect Allow, action `sts:AssumeRole` and the principal `{"Service": "ec2.amazonaws.com"}`, and no other principal.
- [ ] `terraform test` in `modules/app-iam`: exactly one managed policy is attached to the role, with the ARN `arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore`.
- [ ] `terraform test` in `modules/app-iam`: the inline policy has exactly one statement, with effect Allow, the single action `s3:GetObject` and the single resource `arn:aws:s3:::<bucket>/app/dev/*` for `environment = "dev"`. A second run with `prod` gives `app/prod/*`.
- [ ] `terraform test` in `modules/app-iam`: without the input, the role has no permissions boundary; with an ARN, the boundary equals that ARN.
- [ ] `terraform test` in `modules/app-iam`: the role and the instance profile are named `devop2-dev-app` for `name_prefix = "devop2-dev"`, and the instance profile uses the role.
- [ ] `terraform test` in `modules/app-iam`: an environment other than `dev` or `prod` fails validation (`expect_failures`).
- [ ] `terraform test` in `envs/dev`: with the bucket name from `override_data`, the outputs `app_role_name` and `app_instance_profile_name` are `devop2-dev-app`.
- [ ] The engineer applies `envs/dev`. `aws iam simulate-principal-policy` for the role and `s3:GetObject` gives `allowed` for an object under `app/dev/` and `implicitDeny` for an object under `app/prod/`. The simulator returns one decision per action across all resources, the most restrictive one, and the decision for each resource is in `ResourceSpecificResults` ([AWS CLI reference](https://docs.aws.amazon.com/cli/latest/reference/iam/simulate-principal-policy.html)).
- [ ] The same simulation gives `implicitDeny` for `s3:PutObject` on an object under `app/dev/`.
- [ ] The IAM console shows the role with the trusted entity `ec2.amazonaws.com`, the managed policy, the inline policy and no permissions boundary.
- [ ] Checkov reports no failed check.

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

- Task 07: the SSM parameter that holds the artifacts bucket name, and the key layout `app/<env>/app-<version>.zip`.
- Task 06 is done. Tasks run in order, so `envs/dev` already contains the NAT gateway and the load balancer.
- `bootstrap/` has been applied with the Task 07 code, so the parameter exists before the dev plan reads it.
- The engineer's steps (apply, console check, policy simulation, destroy, pull request) come after the code of all tasks, in task order, on the branch of this task. The simulation is a read-only command, so the agent may run it as well once the AWS CLI is signed in.

## Estimate

1-2 hours

## Cost

- IAM roles, policies and instance profiles, and the policy simulator, have no charge (to verify in the IAM documentation).
- Applying `envs/dev` also creates the NAT gateway and the load balancer: 0.0992 USD per hour (see Task 06; prices from `docs/cost-estimate.md`, section 1, checked 2026-12-17). Destroy `envs/dev` at the end of the session.
