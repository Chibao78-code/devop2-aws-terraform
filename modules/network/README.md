# network

A VPC across two or more Availability Zones, with one public and one private subnet per AZ. Public subnets reach the internet through an internet gateway. Private subnets reach the internet through NAT gateways, and reach S3 through a gateway endpoint.

| Resource | Setting | Why |
|---|---|---|
| VPC | DNS resolution and DNS hostnames on | Instances resolve AWS service names, and private DNS for interface endpoints needs both settings |
| Internet gateway | Attached to the VPC | Gives the public subnets a route to and from the internet. AWS does not charge for the gateway itself |
| Public subnets | One per AZ, keyed by the AZ name; `map_public_ip_on_launch = false`; tag `Tier = public` | Adding or removing an AZ never renumbers the other subnets. Only resources that request a public address get one |
| Public route table | `0.0.0.0/0` to the internet gateway, associated with every public subnet | This route is what makes a subnet public |
| Private subnets | One per AZ, keyed by the AZ name; `map_public_ip_on_launch = false`; tag `Tier = private` | The app servers run here. Nothing on the internet can open a connection to them |
| Elastic IPs and NAT gateways | One zonal public NAT gateway with its own Elastic IP, in the public subnet of `azs[0]` (`single_nat_gateway = true`), or one per AZ (`false`) | Private subnets can open outbound connections (packages, SSM) without public addresses. The layout trades cost against availability; see [ADR 0003](../../docs/adr/0003-nat-gateway-layout.md) |
| Private route tables | One per AZ, `0.0.0.0/0` to a NAT gateway, associated with the private subnet of that AZ | With one NAT gateway per AZ, each AZ uses the NAT gateway in the same AZ, so one AZ failure does not cut off the others |
| S3 gateway endpoint | Type `Gateway`, service `com.amazonaws.<region>.s3`, attached to every private route table | S3 traffic (release downloads) skips the NAT gateway. A gateway endpoint has no charge; the NAT gateway charges per GB |
| Default security group | Managed by Terraform with no rules | Nothing can use the default group by accident |

The Region in the endpoint service name comes from the `aws_region` data source, so it always matches the provider configuration.

## Usage

```hcl
module "network" {
  source = "../../modules/network"

  name_prefix          = "devop2-dev"
  vpc_cidr             = "10.10.0.0/16"
  azs                  = ["ap-southeast-1a", "ap-southeast-1b"]
  public_subnet_cidrs  = ["10.10.0.0/24", "10.10.1.0/24"]
  private_subnet_cidrs = ["10.10.10.0/24", "10.10.11.0/24"]
  single_nat_gateway   = true # prod: false, one NAT gateway per AZ
}
```

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | | Prefix for the `Name` tag of every resource, for example `devop2-dev` |
| `vpc_cidr` | `string` | | IPv4 CIDR block of the VPC, written with its network address: `10.10.0.0/16`, not `10.10.0.5/16`. IPv6 blocks are rejected |
| `azs` | `list(string)` | | At least two different Availability Zones. The subnet CIDR lists follow this order |
| `public_subnet_cidrs` | `list(string)` | | One IPv4 CIDR block per AZ, in the order of `azs`, written with its network address, from /16 to /28. Each block must be inside `vpc_cidr` and must not overlap another subnet block |
| `private_subnet_cidrs` | `list(string)` | | One IPv4 CIDR block per AZ, in the order of `azs`, written with its network address, from /16 to /28. Each block must be inside `vpc_cidr` and must not overlap another subnet block |
| `single_nat_gateway` | `bool` | `true` | `true`: one NAT gateway, shared by every private subnet. The first AZ in `azs` holds the shared NAT gateway, so changing the first AZ replaces the NAT gateway and its Elastic IP, and the public address of outbound traffic changes. `false`: one NAT gateway per AZ; a new order of `azs` replaces nothing |

The input checks run during `terraform plan`, before anything is created. Without them AWS rejects a subnet outside the VPC, an overlapping subnet or a subnet block smaller than /28 only while the change is being made, when the NAT gateway and its Elastic IP may already exist and bill. The overlap check covers both subnet lists, and Terraform reports it on `private_subnet_cidrs`, also when both overlapping blocks are public. Terraform runs the checks of an input after the checks of every input they refer to, and skips them when one of those fails: when `vpc_cidr` or `public_subnet_cidrs` is wrong, the errors of the inputs that refer to it appear only after the first fix.

## Outputs

| Name | Description |
|---|---|
| `vpc_id` | ID of the VPC |
| `vpc_cidr` | IPv4 CIDR block of the VPC |
| `public_subnet_ids` | IDs of the public subnets, in the order of `azs`. The output waits for the public route to the internet gateway and the route table associations, so an internet-facing load balancer that uses it is created only after the gateway is attached (load balancers with public addresses depend on the VPC-gateway attachment: [CloudFormation `DependsOn` attribute](https://docs.aws.amazon.com/AWSCloudFormation/latest/TemplateReference/aws-attribute-dependson.html), "When a DependsOn attribute is required", read 2026-12-24) |
| `public_subnet_cidr_blocks` | IPv4 CIDR blocks of the public subnets, in the order of `azs`. Root module tests read this output to check which blocks the subnets get |
| `private_subnet_ids` | IDs of the private subnets, in the order of `azs`. The output waits for the private routes, the route table associations and the S3 endpoint, so an Auto Scaling Group that uses it launches instances only when they can reach the internet and S3 |
| `private_subnet_cidr_blocks` | IPv4 CIDR blocks of the private subnets, in the order of `azs`. Root module tests read this output to check which blocks the subnets get |
| `private_route_table_ids` | IDs of the private route tables, one per AZ, in the order of `azs` |
| `nat_gateway_ids` | IDs of the NAT gateways: one (in `azs[0]`) when `single_nat_gateway` is `true`, otherwise one per AZ in the order of `azs` |
| `s3_endpoint_id` | ID of the S3 gateway endpoint |

## Cost

The NAT gateways and their Elastic IPs are billed per hour while they exist, even without traffic, and the NAT gateways also charge per GB processed. Prices are in [`docs/cost-estimate.md`](../../docs/cost-estimate.md). Tear down every environment that uses this module at the end of a working session.

## Accepted Checkov exceptions

Recorded in [ADR 0007](../../docs/adr/0007-checkov-exceptions.md):

- `CKV2_AWS_11`: VPC flow logs
- `CKV2_AWS_19`: Elastic IP attached to an instance. A false positive with one NAT gateway per AZ: each Elastic IP is the `allocation_id` of the NAT gateway with the same AZ key, which the check accepts, but Checkov 3.4.15 links only one of the two

## Tests

```powershell
terraform init -backend=false
terraform test
```

The tests use `mock_provider "aws"` and need no AWS credentials; the mock pins the `aws_region` data source to `ap-southeast-1`.

`tests/network.tftest.hcl` checks:

- the public network: subnets, route to the internet gateway, the locked default security group;
- the private subnets: CIDR blocks, AZs, tags, no public IPs, one route table per AZ, no route to the internet gateway;
- run `single_nat` (the default): one public NAT gateway (`connectivity_type = "public"`) in the public subnet of `ap-southeast-1a`, used by both private route tables;
- run `nat_per_az` (`single_nat_gateway = false`): one public NAT gateway per AZ, and each private route table uses the NAT gateway in its own AZ;
- the S3 endpoint: type `Gateway`, service `com.amazonaws.ap-southeast-1.s3`, attached to both private route tables and not to the public one;
- that every list output follows the order of `azs`; run `cidr_block_outputs_follow_azs_order` lists the AZs in reverse for the two CIDR block outputs;
- that the validations reject a single AZ, duplicate AZs, CIDR lists that do not match the AZ list, CIDR blocks that are not IPv4 or have host bits set (for each of the three CIDR inputs), subnet blocks outside `vpc_cidr`, and overlapping subnet blocks, including a partial overlap (`10.10.2.0/23` and `10.10.3.0/24`) and an overlap between two public blocks;
- that subnet blocks smaller than /28 (`/29`, `/32`) are rejected in both lists, and that `/28` blocks are accepted.

`tests/nat_layout_edge_cases.tftest.hcl` holds the QA edge cases from the Task 4 review (`docs/qa/review-task-04.md`): three AZs with both NAT layouts, AZs listed in another order (with one NAT gateway it moves to the new first AZ; with one per AZ nothing is replaced), a change from one NAT gateway to one per AZ, the endpoint service name in another Region, and an invalid public subnet CIDR block.

`tests/subnet_cidr_edge_cases.tftest.hcl` holds the QA edge cases for the subnet CIDR rules from round 2 of the Task 4 review (section 9): adjacent blocks that do not overlap, partial overlaps in either list and in a third AZ, a subnet block equal to or larger than `vpc_cidr`, the first and last blocks of the VPC range, the prod IP plan, and the order in which Terraform reports input errors.

The dev root has its own tests in `envs/dev/tests/`: `dev.tftest.hcl` checks the dev inputs and, through `public_subnet_cidr_blocks` and `private_subnet_cidr_blocks`, the CIDR blocks that reach this module; `nat_layout_wiring.tftest.hcl` (QA) checks that the root passes `single_nat_gateway` to this module.
