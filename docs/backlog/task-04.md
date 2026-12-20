# Task 04: Private subnets, NAT gateway and S3 gateway endpoint

Milestone: M2 Core infrastructure

## User story

As a DevOps engineer, I want private subnets that reach the internet through a NAT gateway and reach S3 through a gateway endpoint, so that the app servers can download packages and releases without being reachable from the internet.

## Business problem

- Problem 4: servers exposed to the internet, SSH open, shared access keys. The app servers will run in these private subnets. Nothing on the internet can open a connection to them.
- Problem 10: the bill grows without explanation. dev shares one NAT gateway between both zones. S3 traffic uses the free gateway endpoint instead of the NAT gateway.
- Problem 1: one server or one AZ failure takes the site down. prod gets one NAT gateway per zone, so outbound access survives the loss of one zone.

## Scope

- New inputs in `modules/network`:
  - `private_subnet_cidrs`, which must have the same length as `azs`.
  - `single_nat_gateway` (bool, default true).
- `aws_subnet.private` with `for_each` per AZ and the tag `Tier = "private"`.
- `local.nat_azs`: only `var.azs[0]` when `single_nat_gateway` is true, otherwise all AZs.
- `aws_eip.nat` with `for_each = toset(local.nat_azs)` and `domain = "vpc"`.
- `aws_nat_gateway.this` with `for_each`, placed in `aws_subnet.public[az]`, with `depends_on = [aws_internet_gateway.this]`.
- One `aws_route_table.private` per AZ, with one association per private subnet:
  - With one NAT gateway per AZ, the `0.0.0.0/0` route goes to the NAT gateway in the same AZ.
  - With a single NAT gateway, every private route table uses the NAT gateway in `var.azs[0]`.
- `aws_vpc_endpoint.s3`:
  - `vpc_endpoint_type = "Gateway"`.
  - `service_name = "com.amazonaws.<region>.s3"`. The region comes from `data.aws_region.current.region` or from an input variable, so that the tests need no AWS access.
  - `route_table_ids` are the private route tables.
- Outputs: `private_subnet_ids` (in AZ order), `nat_gateway_ids` and `private_route_table_ids`.
- `envs/dev`: `single_nat_gateway = true`, and the private CIDRs from the IP plan in `docs/conventions.md`.
- ADR 0003: dev uses one NAT gateway to save cost, and accepts that the private subnets lose outbound access if `ap-southeast-1a` fails. prod uses one NAT gateway per AZ for high availability.

## Out of scope

- The prod environment (Task 11). Here the per-AZ layout is only tested inside the module.
- Interface VPC endpoints. SSM traffic goes through the NAT gateway.
- Security groups (Task 05) and instances (Task 09).

## Acceptance criteria

- [ ] `terraform test` run `single_nat` in `modules/network`: there is exactly 1 NAT gateway, and both private route tables point to it.
- [ ] `terraform test` run `nat_per_az` (`single_nat_gateway = false`): there are 2 NAT gateways, and each private route table points to the NAT gateway in its own AZ.
- [ ] `terraform test` in `modules/network`: the S3 endpoint is attached to both private route tables.
- [ ] `terraform test` in `modules/network`: there are 2 private subnets with the expected CIDRs.
- [ ] The engineer applies `envs/dev`. In the console, each private route table has `0.0.0.0/0` to `nat-...` and the S3 prefix list `pl-...` to `vpce-...`.
- [ ] Right after this check, the engineer runs `terraform destroy` in `envs/dev`. The VPC console shows no NAT gateway in the Available state.
- [ ] ADR 0003 is in `docs/adr/`.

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

- Task 03: `modules/network` with public subnets, and the `envs/dev` root.
- The AWS CLI is signed in, and `AWS_PROFILE` is set in the terminal.

## Estimate

2-3 hours

## Cost

- The NAT gateway is billed per hour, plus a charge for each GB of data it processes.
- The NAT gateway's Elastic IP is a public IPv4 address, which is billed per hour.
- The S3 gateway endpoint has no charge.
- Destroy `envs/dev` right after the console check.
- See `docs/cost-estimate.md` for prices.
