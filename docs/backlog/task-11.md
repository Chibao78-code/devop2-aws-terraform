# Task 11: prod environment from the same modules

Milestone: M4 Environments and operations

## User story

As a DevOps engineer, I want `envs/prod` to be built from the same modules and the same root files as `envs/dev`, with different inputs only, so that every change is tried in dev first and prod cannot drift into logic of its own.

## Business problem

- Problem 6: no safe place to test changes. dev and prod come from the same code. A change reaches prod only after it has run in dev, and a quality gate fails when the root files of the two environments differ.
- Problem 1: one server or one AZ failure takes the site down. prod uses one NAT gateway per AZ (ADR 0003), so the loss of one AZ does not cut the other AZ off from the internet.

## Scope

- Root `envs/prod`:
  - A copy of every top-level `.tf` file of `envs/dev`, byte for byte, except `terraform.tf`. At the time of this task these are at least `main.tf`, `variables.tf`, `outputs.tf`, `providers.tf` and `terraform.tf`, plus any file that Tasks 06-10 added (the list comes from `envs/dev` on this branch, not from this backlog).
  - `terraform.tf`: the same as dev, except the backend key `prod/terraform.tfstate` (dev uses `dev/terraform.tfstate`). The backend stays a partial configuration without `bucket`: the bucket name comes from `envs/prod/backend.hcl`, which Git ignores (`docs/runbook.md`, "Backend configuration file").
  - The root files must not contain the word `dev` as a value. Every name comes from `var.environment` and `local.name_prefix`, and every path from `path.module` (for example the `build/` folder of the release module, Task 07). If a dev file has a hard-coded `dev`, fix it in dev first, then copy.
  - `terraform.tfvars` with the prod values from `docs/conventions.md`, "Environments and IP plan":
    - `environment = "prod"`, `region = "ap-southeast-1"`, the same `owner`, `repository_url` and `azs` as dev.
    - `vpc_cidr = "10.20.0.0/16"`, public subnets `10.20.0.0/24` and `10.20.1.0/24`, private subnets `10.20.10.0/24` and `10.20.11.0/24`.
    - `single_nat_gateway = false` (one NAT gateway per AZ).
    - `app_port = 3000` and `alb_deletion_protection = true`.
    - Instance type `t3.small`, group minimum 2 and maximum 6, scaling target 500 requests per instance per minute. The variable names are the ones that Tasks 09 and 10 added to `envs/dev/variables.tf`.
  - `.terraform.lock.hcl` with hashes for `windows_amd64` and `linux_amd64`: `terraform providers lock -platform=windows_amd64 -platform=linux_amd64` in `envs/prod`. It locks the same provider versions as dev (`hashicorp/aws` 6.75.0 and the `hashicorp/archive` version of dev).
  - `tests/prod.tftest.hcl`, mock provider and `override_data` for the data sources of the root (the SSM parameter with the artifacts bucket name and the AMI parameter). It reads module outputs only, because a root test cannot read resources inside a module (`docs/qa/review-task-04.md`, R4-01):
    - `module.network.vpc_cidr` is `10.20.0.0/16`; `public_subnet_cidr_blocks` and `private_subnet_cidr_blocks` are the prod blocks.
    - `module.network.nat_gateway_ids` has 2 entries.
    - `module.alb.deletion_protection` is `true` (output added in Task 06).
    - `module.compute.instance_type` is `t3.small`, `module.compute.min_size` and `module.compute.max_size` are 2 and 6, and `module.compute.requests_per_target` is 500. `modules/compute` has these four outputs, read from the resources (the launch template, the group and the scaling policy), as Task 06 did for `deletion_protection`. If an output is missing on this branch, the dev adds it in this task. The same outputs let the dev test check `t3.micro`, 2, 4 and 60.
    - The group is named `devop2-prod-app`, and `artifact_key` starts with `app/prod/app-`.
  - `scripts/check.ps1` already finds every folder under `envs/` and runs `init`, `validate` and `test` in it (`scripts/check.ps1`, function `Get-TerraformDirectory`), so `envs/prod` needs no change for those steps.
- `scripts/check.ps1`, new step "compare envs (dev, prod)". The tech lead owns `scripts/check.ps1` and writes this step; the dev does not edit it:
  - Runs when both `envs/dev` and `envs/prod` exist.
  - Fails when the two folders do not have the same set of top-level `.tf` file names.
  - Fails when any of those files differs, except `terraform.tf`, which may differ only in the line with the backend `key`.
  - `terraform.tfvars`, `.terraform.lock.hcl`, `backend.hcl` and `tests/` are not compared.
  - The step prints the names of the files that differ, uses only ASCII, and runs on Windows PowerShell 5.1 and `pwsh` 7 (Windows PowerShell 5.1 reads a file without a byte order mark in the ANSI code page).
- `docs/runbook.md`, section "Tear down prod (Task 11)":
  1. Sign in, `Set-Location` to `envs/prod`, `terraform init -backend-config=backend.hcl`.
  2. Turn off deletion protection without editing a file: `terraform plan -var="alb_deletion_protection=false" -out=tfplan`. The plan must show exactly one change, in place, on the load balancer (`Plan: 0 to add, 1 to change, 0 to destroy`). Then run the saved plan.
  3. Check in the EC2 console that deletion protection of `devop2-prod-alb` is off.
  4. Run the teardown with the same `-var="alb_deletion_protection=false"`, so that the configuration matches what AWS has.
  5. Check that no load balancer, NAT gateway, Elastic IP or instance with `Environment = prod` is left.
  - The runbook explains why: AWS refuses to delete a load balancer with deletion protection on, so a teardown without step 2 fails on the load balancer after it has removed other resources.
  - `terraform.tfvars` keeps `alb_deletion_protection = true`, so the next apply turns protection on again.
- Learning note: why one set of root files and two `terraform.tfvars`; what the compare step proves and what it does not (it does not compare the inputs); why prod has 2 NAT gateways; deletion protection and the teardown order; how `-var` overrides `terraform.tfvars`.

## Out of scope

- Terraform workspaces or Terragrunt as an alternative to two folders. The learning note may mention them.
- CI plan and CD for prod (Tasks 13 and 14).
- Alarms for prod (Task 12 adds them to both roots through the same files).
- A separate AWS account for prod. Both environments use the same account.
- Running prod for long. prod is applied for a short time to collect evidence, then removed.

## Acceptance criteria

- [ ] `envs/prod` has no logic that `envs/dev` does not have: the "compare envs (dev, prod)" step of `scripts/check.ps1` passes, so every top-level `.tf` file is identical in both folders, and `terraform.tf` differs only in the backend key.
- [ ] The compare step fails when a root file differs. The tech lead shows it once by changing a comment in `envs/prod/main.tf`, running `scripts/check.ps1` (expected: FAIL with the file name), and reverting the change.
- [ ] `terraform test` in `envs/prod` (mock provider): `module.network.vpc_cidr` is `10.20.0.0/16`, and the public and private subnet blocks are the prod blocks.
- [ ] `terraform test` in `envs/prod`: `module.network.nat_gateway_ids` has 2 entries.
- [ ] `terraform test` in `envs/prod`: the outputs `instance_type`, `min_size`, `max_size` and `requests_per_target` of `module.compute` are `t3.small`, 2, 6 and 500.
- [ ] `terraform test` in `envs/prod`: `module.alb.deletion_protection` is `true`.
- [ ] `terraform test` in `envs/prod`: the group is named `devop2-prod-app`, and `artifact_key` starts with `app/prod/app-`.
- [ ] `terraform test` in `envs/dev` still passes with the same root files, and checks `t3.micro`, 2, 4 and 60 through the same compute outputs.
- [ ] `envs/prod/.terraform.lock.hcl` has hashes for `windows_amd64` and `linux_amd64`, and the same provider versions as `envs/dev/.terraform.lock.hcl`.
- [ ] By reading the root files: no value contains `dev`; names come from `var.environment` and paths from `path.module`.
- [ ] `docs/runbook.md` has the section "Tear down prod (Task 11)" with the steps above.
- [ ] The engineer runs `terraform plan` in `envs/prod` and saves the "Plan:" line as evidence of a prod plan built from the same code.
- [ ] The engineer applies prod for a short session. The VPC console shows `10.20.0.0/16`, 2 NAT gateways (one per public subnet), and each private route table sends `0.0.0.0/0` to the NAT gateway of its own AZ. The EC2 console shows 2 instances of type `t3.small` and the load balancer `devop2-prod-alb` with deletion protection on.
- [ ] The engineer tears prod down with the runbook: the plan that turns protection off shows `0 to add, 1 to change, 0 to destroy`, the teardown completes, and no resource with `Environment = prod` is left.
- [ ] Checkov reports no failed check. prod adds no new skip; the skip of `CKV_AWS_150` in `modules/alb` (Task 06) covers both roots.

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

- Tasks 03-10: every module and the full `envs/dev` root, including the outputs `vpc_cidr`, `nat_gateway_ids` and `deletion_protection`.
- Task 07: the SSM parameter `/devop2/artifacts-bucket-name` in bootstrap. The prod plan reads it, so the prod plan fails until bootstrap has the Task 07 code applied.
- The tech lead adds the compare step to `scripts/check.ps1` on this branch.
- The engineer does every AWS and GitHub step (prod plan, short apply, console checks, teardown, pull request) at the end of the project, in task order, on the branch of this task, so the numbers in the learning note match the code of this branch. `envs/prod/backend.hcl` holds the state bucket name, like `envs/dev/backend.hcl` (`docs/runbook.md`, "Backend configuration file").
- The vCPU quota `L-1216C47A` allows 2 t3.small instances, and up to 12 during an instance refresh with a maximum of 6 (t3.small vCPU count to verify).
- The AWS CLI is signed in, and `AWS_PROFILE` is set in the terminal.

## Estimate

2-3 hours

## Cost

- Prices from `docs/cost-estimate.md`, section 1 (`ap-southeast-1`, on-demand, checked 2026-12-17): NAT gateway 0.059 USD per hour; public IPv4 address 0.005 USD per hour; load balancer 0.0252 USD per hour; t3.small 0.0264 USD per hour; EBS gp3 0.096 USD per GB-month.
- prod while it runs: 2 x 0.059 + 2 x 0.005 (NAT gateways and their addresses) + 0.0252 + 2 x 0.005 (load balancer and two addresses) + 2 x 0.0264 (instances) + about 0.002 (2 x 8 GB of gp3, root volume size assumed) = about 0.218 USD per hour, plus LCU and NAT data charges, which this estimate leaves out. This is almost twice dev (about 0.128 USD per hour, Task 09).
- A prod session of 1 hour costs about 0.22 USD. Tear prod down with the runbook as soon as the evidence is saved.
