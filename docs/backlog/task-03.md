# Task 03: VPC, public subnets and the dev environment root

Milestone: M2 Core infrastructure

## User story

As a DevOps engineer, I want a VPC with a public subnet in each of two Availability Zones, and a dev environment root that keeps its state in S3, so that the website can later run in two zones and survive the loss of one.

## Business problem

No README problem is solved directly by this task. It builds the base that later tasks need:

- Problem 1: one server or one AZ failure takes the site down. The fix needs a network that spans two Availability Zones. The load balancer in Task 06 needs subnets in at least two zones.
- Problem 6: no safe place to test changes. `envs/dev` is the first environment root. `envs/prod` copies it in Task 11.
- Problem 7: state on a laptop; two people apply at the same time. The dev state goes straight to the S3 backend from Task 02, with locking.

## Scope

- Module `modules/network`:
  - Inputs: `name_prefix`; `vpc_cidr`, validated with `can(cidrhost(...))`; `azs`, a list of strings with at least 2 items; `public_subnet_cidrs`, which must have the same length as `azs` (variable validation or `precondition`).
  - `aws_vpc.this` with `enable_dns_hostnames` and `enable_dns_support` set to true.
  - `aws_internet_gateway.this`.
  - `aws_subnet.public` with `for_each` over a map of AZ to CIDR, built with `zipmap(var.azs, var.public_subnet_cidrs)`.
  - The public subnets have `map_public_ip_on_launch = false` and the tag `Tier = "public"`.
  - `aws_route_table.public` with a `0.0.0.0/0` route to the internet gateway, and one `aws_route_table_association.public` per subnet (`for_each`).
  - `aws_default_security_group.this` with no ingress and no egress rules. This locks down the default security group.
  - Outputs: `vpc_id`, `vpc_cidr` and `public_subnet_ids`. The subnet IDs are listed in the same order as `azs`.
  - Module README: purpose, inputs, outputs, example.
- Root `envs/dev`:
  - `terraform.tf`: `required_version`, the providers, and `backend "s3"` with the Task 02 bucket, `key = "dev/terraform.tfstate"`, `use_lockfile = true` (the first version also set `encrypt = true`; since withdrawn: the backend blocks set no `encrypt`, so the state gets the bucket default SSE-KMS; ADR 0002, "Update 2026-12-24").
  - `providers.tf`: `default_tags` with `Environment = "dev"`.
  - `variables.tf` and `terraform.tfvars`: `azs`, `owner`, `repository_url`, and the dev CIDRs from the IP plan in `docs/conventions.md`.
  - `main.tf` calls `module "network"`. `outputs.tf` exposes its outputs.
  - Lock file with hashes for `windows_amd64` and `linux_amd64`.
- Checkov reports `CKV2_AWS_11` because VPC flow logs are off. Skip it inline with a reason (the cost of the logs; flow logs are left as an extension) and add it to ADR 0007.

## Out of scope

- Private subnets, NAT gateways and the S3 gateway endpoint (Task 04).
- Security groups for the load balancer and the app (Task 05).
- VPC flow logs. They are an extension, recorded in ADR 0007.
- The prod environment (Task 11).

## Acceptance criteria

- [ ] `terraform test` in `modules/network` (mock provider): there are 2 public subnets with the expected CIDRs and Availability Zones.
- [ ] `terraform test` in `modules/network`: the `gateway_id` of the `0.0.0.0/0` route equals the internet gateway ID.
- [ ] `terraform test` in `modules/network`: `map_public_ip_on_launch` is false on every public subnet.
- [ ] `terraform test` in `modules/network`: a single Availability Zone fails validation (`expect_failures`).
- [ ] `terraform test` in `modules/network`: a number of CIDRs that differs from the number of Availability Zones fails validation (`expect_failures`).
- [ ] `terraform test` in `envs/dev` (mock provider): `module.network.vpc_cidr` equals `10.10.0.0/16`.
- [ ] `envs/dev/.terraform.lock.hcl` has hashes for `windows_amd64` and `linux_amd64`.
- [ ] The engineer runs `terraform init`, `terraform plan` and `terraform apply` in `envs/dev`. The state is stored at `dev/terraform.tfstate` in the state bucket.
- [ ] The VPC resource map in the console shows the VPC, one public subnet in each of `ap-southeast-1a` and `ap-southeast-1b`, the public route table and the internet gateway.
- [ ] `terraform output` in `envs/dev` prints the network outputs.
- [ ] `CKV2_AWS_11` is skipped inline with a reason and listed in ADR 0007.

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

- Task 02: the state bucket exists and its name is known, because the backend block needs it.
- The AWS CLI is signed in (`aws login --profile devop2`), and `AWS_PROFILE` is set in the terminal.

## Estimate

2-3 hours

## Cost

- The VPC, subnets, route table and internet gateway have no hourly charge, so the VPC can stay after this task.
- This is the last task in which `envs/dev` has nothing billed per hour. From Task 04 on, applying `envs/dev` creates a NAT gateway.
- See `docs/cost-estimate.md` for prices.
