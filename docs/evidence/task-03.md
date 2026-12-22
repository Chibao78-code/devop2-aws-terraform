# Evidence: Task 3 - VPC, public subnets and the dev root

Mask the 12-digit account ID (for example `1234********`) before committing this file. VPC, subnet and gateway IDs do not contain the account ID.

## Local checks

Run by the agent on 2026-12-18, when the Task 3 code was complete. Run it again before you open the pull request.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
================ Summary ================
PASS  terraform fmt -check -recursive
PASS  terraform init (bootstrap)
PASS  terraform validate (bootstrap)
PASS  terraform test (bootstrap)
PASS  terraform init (modules/network)
PASS  terraform validate (modules/network)
PASS  terraform test (modules/network)
PASS  terraform init (modules/secure-bucket)
PASS  terraform validate (modules/secure-bucket)
PASS  terraform test (modules/secure-bucket)
PASS  terraform init (envs/dev)
PASS  terraform validate (envs/dev)
PASS  terraform test (envs/dev)
PASS  tflint --init
PASS  tflint --recursive
PASS  checkov
SKIP  node --test: no app/package.json yet

All checks passed.
```

## dev plan and apply

```text
> terraform plan -out=tfplan
(paste the "Plan:" line. Expected: Plan: 9 to add, 0 to change, 0 to destroy.)
(9 is the count of the Task 3 code. On the final code of main expect "Plan: 43 to add, 0 to change, 0 to destroy." while the dev state is empty (docs/evidence/task-16.md, "Resource counts"), or "No changes." when dev is already deployed. The final code also creates the NAT gateway, the load balancer and two instances, which are billed per hour: tear dev down at the end of the session, as in docs/runbook.md, "End-of-session checklist".)

> terraform apply tfplan
(paste the "Apply complete!" line)

> terraform output
(paste the output)
```

## Console checks (screenshots or CLI output)

- [ ] VPC `devop2-dev-vpc`: CIDR `10.10.0.0/16`, DNS resolution and DNS hostnames enabled
- [ ] Resource map: two public subnets (`ap-southeast-1a` and `ap-southeast-1b`) and one route table that leads to the internet gateway. On the final code the map also shows the two private subnets and the two private route tables of Task 4
- [ ] Route table `devop2-dev-public`: route `0.0.0.0/0` to `igw-...`
- [ ] Both subnets: auto-assign public IPv4 address is off
- [ ] Default security group of the VPC: no inbound and no outbound rules
- [ ] Tags include `Project = devop2`, `Environment = dev` and `ManagedBy = terraform`
- [ ] The state bucket contains the object `dev/terraform.tfstate`

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] The description contains `Closes #<issue>`
