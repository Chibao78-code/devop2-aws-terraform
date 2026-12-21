# Evidence: Task 4 - private subnets, NAT gateway and S3 gateway endpoint

Mask the 12-digit account ID (for example `1234********`) before committing this file. VPC, subnet, route table, NAT gateway, Elastic IP allocation, prefix list and endpoint IDs do not contain the account ID. In screenshots, the console can show the account ID in the top bar and in the Owner fields of VPC resources.

## Local checks

Paste the Summary section of the last full run on this branch (no `-Skip*` switches). Run it again before you open the pull request.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
(paste the Summary section)
```

## dev plan and apply

```text
> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected numbers: see docs/learning/task-04.md, step "Bước 1. Plan và apply")

> terraform apply tfplan
(paste the "Apply complete!" line)

> terraform output
(paste the output)
```

## Console checks (screenshots or CLI output)

- [ ] Two private subnets: `10.10.10.0/24` in `ap-southeast-1a` and `10.10.11.0/24` in `ap-southeast-1b`, both with the tag `Tier = private`
- [ ] Both private subnets: auto-assign public IPv4 address is off
- [ ] One NAT gateway in the Available state, connectivity type Public, in the public subnet `10.10.0.0/24` (`ap-southeast-1a`), with an Elastic IP address
- [ ] Two private route tables, one per private subnet (tab **Subnet associations**)
- [ ] Each private route table, tab **Routes**: `0.0.0.0/0` to `nat-...` (the same NAT gateway in both tables) and the S3 prefix list `pl-...` to `vpce-...`
- [ ] No private route table has a route to the internet gateway (`igw-...`)
- [ ] S3 gateway endpoint: service name `com.amazonaws.ap-southeast-1.s3`, endpoint type Gateway, attached to both private route tables and to no other route table
- [ ] Tags include `Project = devop2`, `Environment = dev` and `ManagedBy = terraform` on the private subnets, the private route tables, the NAT gateway, the Elastic IP and the S3 endpoint

## Destroy right after the check

The NAT gateway and its Elastic IP are billed per hour (see "Cost note"). Run this in `envs/dev` as soon as the console checks are done (`docs/runbook.md`, "End-of-session checklist").

```text
> terraform destroy
(paste the "Destroy complete!" line)
```

- [ ] VPC console, **NAT gateways**: no NAT gateway in the Available state. A deleted NAT gateway stays in the list for about an hour, which is expected ([AWS docs](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-working-with.html#nat-gateway-deleting)).
- [ ] VPC console, **Elastic IPs**: the NAT gateway's Elastic IP is released, and no address with the tag `Project = devop2` remains. Deleting a NAT gateway does not release its Elastic IP ([AWS docs](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-working-with.html#nat-gateway-deleting)), and an allocated Elastic IP is charged even when it is not associated ([AWS docs](https://docs.aws.amazon.com/vpc/latest/userguide/WorkWithEIPs.html#release-eip)).

## Cost note

The NAT gateway and its Elastic IP, which is a public IPv4 address, are billed per hour while they exist, even when no traffic flows. The S3 gateway endpoint has no charge ([AWS docs](https://docs.aws.amazon.com/vpc/latest/privatelink/gateway-endpoints.html)), and S3 traffic from the private subnets goes through it instead of the NAT gateway.

Source: `docs/cost-estimate.md`, section 1 (`ap-southeast-1`, on-demand, USD, taken from the price data behind https://aws.amazon.com/vpc/pricing/). Date checked: 2026-12-17.

| Item | Price (USD) |
|---|---|
| NAT gateway, per hour | 0.059 |
| NAT gateway, per GB processed | 0.059 |
| Public IPv4 address, in use, per hour | 0.005 |

dev has one NAT gateway with one Elastic IP: 0.059 + 0.005 = 0.064 USD per hour, plus 0.059 USD for each GB that the NAT gateway processes.

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] The description contains `Closes #<issue>`
