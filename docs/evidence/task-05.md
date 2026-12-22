# Evidence: Task 5 - security groups for the load balancer and the app

Mask the 12-digit account ID (for example `1234********`) before committing this file. Security group IDs (`sg-...`) and security group rule IDs (`sgr-...`) do not contain the account ID. In screenshots, the console can show the account ID in the top bar and in the **Owner** field of each security group.

## Local checks

Paste the Summary section of the last full run on this branch (no `-Skip*` switches). Run it again before you open the pull request.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
(paste the Summary section)
```

- [ ] The Summary has PASS lines for `terraform test (modules/security)`, `terraform test (envs/dev)` and `checkov`

The full run reads `.checkov.yaml`, whose `quiet: true` hides passed checks. Run Checkov once inside the module folder, where that file is not read, to list the skip and its reason:

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\modules\security"
> checkov -d . --framework terraform --check CKV_AWS_260
(paste the "Passed checks, Failed checks, Skipped checks" line and the SKIPPED entry with its suppress comment)
```

- [ ] `Failed checks: 0`
- [ ] `CKV_AWS_260` is SKIPPED, with the same reason as its row in `docs/adr/0007-checkov-exceptions.md`

## dev plan and apply

`envs/dev/backend.hcl` holds the name of the state bucket, as one line: `bucket = "<state bucket name>"`. Git ignores this file (`.gitignore`), so it is created once on each machine and never committed.

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform init -backend-config=backend.hcl
(paste the "Terraform has been successfully initialized!" line)

> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected numbers: see docs/learning/task-05.md)
(Those numbers are for the Task 5 branch. On the final code of main expect "Plan: 43 to add, 0 to change, 0 to destroy." while the dev state is empty (docs/evidence/task-16.md, "Resource counts"), or "No changes." when dev is already deployed.)

> terraform apply tfplan
(paste the "Apply complete!" line)

> terraform output
(paste the output)
```

## Console checks (screenshots or CLI output)

VPC console, **Security groups**, filtered by the VPC `devop2-dev-vpc`. The names follow `devop2-<env>-<component>`: `modules/security/main.tf:12` and `:23` name the groups `<name_prefix>-alb` and `<name_prefix>-app`, and `envs/dev/main.tf:11` sets the prefix to `devop2-dev`. On the final code, `modules/security/main.tf` still defines exactly the four rules below.

- [ ] Load balancer security group (`devop2-dev-alb`), **Inbound rules**: exactly one rule, TCP 80 from `0.0.0.0/0`, with a description
- [ ] Load balancer security group, **Outbound rules**: exactly one rule, TCP 3000 to the app security group (`sg-...`), with a description
- [ ] App security group (`devop2-dev-app`), **Inbound rules**: exactly one rule, TCP 3000 from the load balancer security group (`sg-...`), with a description
- [ ] App security group, **Outbound rules**: exactly one rule, TCP 443 to `0.0.0.0/0`, with a description
- [ ] No rule in either group uses port 22, and no rule allows all ports or all protocols
- [ ] The default security group of the VPC still has no inbound and no outbound rules (Task 3)
- [ ] Tags on both groups include `Project = devop2`, `Environment = dev` and `ManagedBy = terraform`

## Destroy at the end of the session

Security groups have no charge, but `envs/dev` also contains the NAT gateway from Task 4, which is billed per hour (see "Cost note"). On the final code it also contains the load balancer and two instances. Run this in `envs/dev` when the checks are done (`docs/runbook.md`, "End-of-session checklist"):

```text
> terraform destroy
(paste the "Destroy complete!" line; compare the count with docs/evidence/task-16.md, "Resource counts")
```

- [ ] VPC console, **NAT gateways**: no NAT gateway in the Available state
- [ ] VPC console, **Elastic IPs**: no address with the tag `Project = devop2`
- [ ] On the final code: EC2 console, **Load balancers**: `devop2-dev-alb` is gone, and **Instances**: no instance with the tag `Project = devop2` in the Running state

## Cost note

Security groups and their rules have no charge. The NAT gateway and its Elastic IP from Task 4 are billed per hour while `envs/dev` exists, even when no traffic flows.

Source: `docs/cost-estimate.md`, section 1 (`ap-southeast-1`, on-demand, USD). Date checked: 2026-12-17.

| Item | Price (USD) |
|---|---|
| NAT gateway, per hour | 0.059 |
| NAT gateway, per GB processed | 0.059 |
| Public IPv4 address, in use, per hour | 0.005 |

dev costs 0.059 + 0.005 = 0.064 USD per hour while it exists, plus 0.059 USD for each GB that the NAT gateway processes. On the final code, dev also runs the load balancer and two instances: about 0.128 USD per hour (`docs/cost-estimate.md`, section 2).

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] The description contains `Closes #<issue>`
