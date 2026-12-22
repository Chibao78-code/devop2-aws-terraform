# Evidence: Task 11 - prod environment from the same modules

Mask the 12-digit account ID (for example `1234********`) before committing this file. VPC, subnet, NAT gateway and instance IDs and the DNS name of the load balancer do not contain the account ID. The ARNs of the load balancer, the target group and the group do.

## Local checks

Paste the Summary section of the last full run on this branch (no `-Skip*` switches). Run it again before you open the pull request.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
(paste the Summary section)
```

- [ ] The Summary has PASS lines for `terraform init (envs/prod)`, `terraform validate (envs/prod)` and `terraform test (envs/prod)`
- [ ] The Summary has a PASS line for the step that compares `envs/dev` and `envs/prod`
- [ ] `terraform test (envs/dev)` still passes

## Compare step fails on a difference

Run by the tech lead. Change one comment in `envs/prod/main.tf`, run the script, then revert the change.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1 -SkipTflint -SkipCheckov
(paste the FAIL line of the compare step and the file name it printed)
```

- [ ] The step failed and named `main.tf`
- [ ] After the revert, `git status` shows no change in `envs/prod`

## prod plan and apply

`envs/prod/backend.hcl` holds the name of the state bucket, as one line: `bucket = "<state bucket name>"`. Git ignores this file (`.gitignore`).

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\prod"
> terraform init -backend-config=backend.hcl
(paste the "Terraform has been successfully initialized!" line)

> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected numbers: see docs/learning/task-11.md)
(Those numbers are for the Task 11 branch. On the final code of main expect "Plan: 45 to add, 0 to change, 0 to destroy." while the prod state is empty (docs/evidence/task-16.md, "Resource counts"), or "No changes." when prod is already deployed, for example by the CD run of Task 14.)

> terraform apply tfplan
(paste the "Apply complete!" line)

> terraform output
(paste the output)
```

- [ ] The state bucket contains the object `prod/terraform.tfstate`

## Console checks (screenshots or CLI output)

- [ ] VPC `devop2-prod-vpc`: CIDR `10.20.0.0/16`
- [ ] Subnets: public `10.20.0.0/24` and `10.20.1.0/24`, private `10.20.10.0/24` and `10.20.11.0/24`, one of each in `ap-southeast-1a` and `ap-southeast-1b`
- [ ] NAT gateways: 2 in the Available state, one in each public subnet
- [ ] Each private route table sends `0.0.0.0/0` to the NAT gateway in its own AZ
- [ ] EC2: 2 instances of type `t3.small` in the private subnets, without public IPv4 addresses
- [ ] Load balancer `devop2-prod-alb`: active, internet-facing, deletion protection on
- [ ] Tags include `Environment = prod`

CLI alternative for the NAT gateways and the instance types:

```text
> aws ec2 describe-nat-gateways --region ap-southeast-1 --filter "Name=tag:Environment,Values=prod" "Name=state,Values=available" --query "NatGateways[].[NatGatewayId,SubnetId]" --output table
(paste the table)

> aws ec2 describe-instances --region ap-southeast-1 --filters "Name=tag:Environment,Values=prod" "Name=instance-state-name,Values=running" --query "Reservations[].Instances[].[InstanceId,InstanceType,Placement.AvailabilityZone,PublicIpAddress]" --output table
(paste the table; the last column must be empty)
```

```text
> $alb = terraform output -raw alb_dns_name
> 1..10 | ForEach-Object { curl.exe -s "http://$alb/" }
(paste the lines)
```

- [ ] Every response has status 200, and the `availabilityZone` values include both AZs

## Tear down prod

Follow `docs/runbook.md`, "Tear down prod (Task 11)".

```text
> terraform plan -var="alb_deletion_protection=false" -out=tfplan
(paste the "Plan:" line. Expected: Plan: 0 to add, 1 to change, 0 to destroy.)

> terraform apply tfplan
(paste the "Apply complete!" line)
```

- [ ] EC2 console: deletion protection of `devop2-prod-alb` is off

```text
> terraform destroy -var="alb_deletion_protection=false"
(paste the "Destroy complete!" line; compare the count with docs/evidence/task-16.md, "Resource counts")
```

- [ ] EC2 console, **Instances**: no instance with the tag `Environment = prod` in the Running state
- [ ] EC2 console, **Load balancers**: `devop2-prod-alb` is gone
- [ ] VPC console, **NAT gateways**: no NAT gateway of prod in the Available state
- [ ] VPC console, **Elastic IPs**: no address with the tag `Environment = prod`
- [ ] `git status` shows no change in `envs/prod/terraform.tfvars`, which still sets `alb_deletion_protection = true`

## Cost note

Source: `docs/cost-estimate.md`, section 1 (`ap-southeast-1`, on-demand, USD). Date checked: 2026-12-17.

| Item | Price (USD) |
|---|---|
| NAT gateway, per hour | 0.059 |
| NAT gateway, per GB processed | 0.059 |
| Public IPv4 address, in use, per hour | 0.005 |
| Application Load Balancer, per hour | 0.0252 |
| Application Load Balancer, per LCU-hour | 0.008 |
| EC2 t3.small, Linux, per hour | 0.0264 |
| EBS gp3 storage, per GB-month | 0.096 |

prod costs about 0.218 USD per hour while it runs, plus LCU and NAT data charges. Session start: ___ End of teardown: ___ Check the real cost of the session in Cost Explorer the next day.

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] The description contains `Closes #<issue>`
