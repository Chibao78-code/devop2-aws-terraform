# 3. One shared NAT gateway in dev, one NAT gateway per AZ in prod

- Date: 2026-12-21
- Status: Accepted

## Context

The app servers (Task 9) run in private subnets and have no public addresses, so nothing on the internet can open a connection to them. They still need to open outbound HTTPS connections, for example to Systems Manager for Session Manager (`docs/backlog/task-04.md`) and to package repositories. A NAT gateway provides that outbound path. Release downloads from S3 do not need it: they go through an S3 gateway endpoint, which has no charge ([AWS docs](https://docs.aws.amazon.com/vpc/latest/privatelink/gateway-endpoints.html)).

A standard (zonal) NAT gateway lives in one Availability Zone. AWS builds it with redundancy inside that AZ, and recommends one NAT gateway per AZ for a zone-independent design ([AWS docs](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-nat-comparison.html)). If the AZ of a NAT gateway fails, every private subnet that routes to it loses outbound access.

NAT gateways are billed per hour even when idle, and their Elastic IPs are billed as public IPv4 addresses. Prices in `ap-southeast-1` (`docs/cost-estimate.md`, checked 2026-12-17):

| Item | Price (USD) |
|---|---|
| NAT gateway, per hour | 0.059 |
| NAT gateway, per GB processed | 0.059 |
| Public IPv4 address, in use, per hour | 0.005 |

| Layout | Per hour (USD) | 730 hours (USD) |
|---|---|---|
| 1 NAT gateway with 1 Elastic IP | 0.059 + 0.005 = 0.064 | 46.72 |
| 2 NAT gateways with 2 Elastic IPs | 2 x 0.064 = 0.128 | 93.44 |

The project budget is 20 USD per month, and billable environments are torn down at the end of every session (`docs/runbook.md`, "End-of-session checklist"). dev is where changes are tried; it does not serve customers. prod serves customers, and must survive the loss of one AZ (problem 1 in `README.md`).

## Decision

- `modules/network` creates zonal, public NAT gateways. Each one has its own Elastic IP and sits in the public subnet of its AZ. The input `single_nat_gateway` selects the layout:
  - `true`, the module default, used by dev: one NAT gateway in the public subnet of `azs[0]` (`ap-southeast-1a`). The private route tables of both AZs send `0.0.0.0/0` to it.
  - `false`, for prod (Task 11): one NAT gateway per AZ. Each private route table sends `0.0.0.0/0` to the NAT gateway in its own AZ.
- Each AZ has its own private route table in both layouts. Changing the layout only adds or removes NAT gateways and changes routes; the subnets and route tables stay, because they are keyed by AZ.
- An S3 gateway endpoint is attached to every private route table, so S3 traffic never goes through a NAT gateway.
- dev accepts this risk: if `ap-southeast-1a` fails, the private subnets in both AZs lose outbound internet access until the AZ recovers, or until an engineer sets `single_nat_gateway = false` and deploys the change. Requests that reach the instances through the load balancer, and S3 access through the gateway endpoint, do not use the NAT gateway.
- prod pays for one NAT gateway per AZ, so the loss of one AZ does not cut off the private subnets of the other AZ.

## Consequences

- NAT costs 0.064 USD per hour in dev and 0.128 USD per hour in prod, plus 0.059 USD for each GB processed. Both environments are torn down at the end of a session.
- Terraform manages each Elastic IP as its own resource, so a teardown releases it. A NAT gateway deleted by hand leaves its Elastic IP allocated ([AWS docs](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-working-with.html#nat-gateway-deleting)), and AWS charges for an allocated address even when nothing uses it ([AWS docs](https://docs.aws.amazon.com/vpc/latest/userguide/WorkWithEIPs.html#release-eip)).
- With one NAT gateway, traffic from `ap-southeast-1b` crosses to `ap-southeast-1a` before it leaves the VPC. AWS charges for data transfer across AZs, and suggests a NAT gateway in each AZ when that traffic is large ([AWS docs](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-pricing.html)). The cross-AZ price is not in `docs/cost-estimate.md` yet (to verify). dev traffic is small: packages and Session Manager.
- The first AZ in `azs` holds the shared NAT gateway, so changing the first AZ, for example by listing the AZs in another order, replaces the NAT gateway and its Elastic IP, and the public address of outbound traffic changes. With one NAT gateway per AZ, a new order replaces nothing. The QA runs `reordered_azs_single_nat` and `reordered_azs_nat_per_az` in `modules/network/tests/nat_layout_edge_cases.tftest.hcl` show both cases.
- dev and prod use the same module code. The layout is one value in `terraform.tfvars` (problem 6 in `README.md`).
- The module tests cover both layouts (runs `single_nat` and `nat_per_az` in `modules/network/tests/network.tftest.hcl`), so the prod layout is tested before prod exists.

## Alternatives considered

| Option | Why not |
|---|---|
| One NAT gateway per AZ in dev as well | Doubles the NAT cost of an environment that does not serve customers (0.128 instead of 0.064 USD per hour). The per-AZ layout is still tested in the module and used by prod. |
| Regional NAT gateway: one NAT gateway for the whole VPC that expands to the AZs that have workloads ([announced on 19 November 2025](https://aws.amazon.com/about-aws/whats-new/2025/11/aws-nat-gateway-regional-availability/); `availability_mode = "regional"` in the AWS provider) | It needs no public subnet and one route for every AZ. But it can take up to 60 minutes to expand to a new AZ after a resource starts there, and until then that AZ's traffic is processed in another AZ ([AWS docs](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateways-regional.html)). dev and prod are rebuilt often, so each new environment would start with that window. Its pricing has not been checked (to verify on https://aws.amazon.com/vpc/pricing/), and the backlog and tests are written for zonal NAT gateways. Worth a new ADR once the price is known. |
| NAT instance: an EC2 instance that performs NAT | AWS recommends NAT gateways over NAT instances ([AWS docs](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-nat-comparison.html)). A NAT instance needs patching, a script for failover, and its bandwidth depends on the instance type. A t3.micro (0.0132 USD per hour) with a public IPv4 address (0.005 USD per hour) costs less than a NAT gateway, but adds a server to harden and operate, which is the problem this project removes (problem 4 in `README.md`). |
| Interface VPC endpoints instead of NAT (`ssm`, `ssmmessages`, `ec2messages`) | Would remove internet egress entirely. But each interface endpoint is billed per hour in each AZ plus per GB (price to verify on https://aws.amazon.com/privatelink/pricing/), three endpoints in two AZs make six endpoint network interfaces, and the instances could reach only the services that have an endpoint. Interface endpoints are out of scope for Task 4 (`docs/backlog/task-04.md`). Worth comparing again when the outbound needs of the app are known (Task 9). |

## References

- [Compare NAT gateways and NAT instances](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-nat-comparison.html)
- [Pricing for NAT gateways](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-pricing.html)
- [Regional NAT gateways](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateways-regional.html)
- [AWS NAT Gateway now supports regional availability](https://aws.amazon.com/about-aws/whats-new/2025/11/aws-nat-gateway-regional-availability/) (AWS What's New)
- [Gateway endpoints](https://docs.aws.amazon.com/vpc/latest/privatelink/gateway-endpoints.html)
- [Terraform `aws_nat_gateway`, provider v6.75.0](https://raw.githubusercontent.com/hashicorp/terraform-provider-aws/v6.75.0/website/docs/r/nat_gateway.html.markdown)
