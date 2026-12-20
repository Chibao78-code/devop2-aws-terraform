# network

A VPC across two or more Availability Zones, with one public subnet per AZ that reaches the internet through an internet gateway.

| Resource | Setting | Why |
|---|---|---|
| VPC | DNS resolution and DNS hostnames on | Instances resolve AWS service names, and private DNS for interface endpoints needs both settings |
| Internet gateway | Attached to the VPC | Gives the public subnets a route to and from the internet. AWS does not charge for the gateway itself |
| Public subnets | One per AZ, keyed by the AZ name; `map_public_ip_on_launch = false`; tag `Tier = public` | Adding or removing an AZ never renumbers the other subnets. Only resources that request a public address get one |
| Public route table | `0.0.0.0/0` to the internet gateway, associated with every public subnet | This route is what makes a subnet public |
| Default security group | Managed by Terraform with no rules | Nothing can use the default group by accident |

## Usage

```hcl
module "network" {
  source = "../../modules/network"

  name_prefix         = "devop2-dev"
  vpc_cidr            = "10.10.0.0/16"
  azs                 = ["ap-southeast-1a", "ap-southeast-1b"]
  public_subnet_cidrs = ["10.10.0.0/24", "10.10.1.0/24"]
}
```

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | | Prefix for the `Name` tag of every resource, for example `devop2-dev` |
| `vpc_cidr` | `string` | | IPv4 CIDR block of the VPC. Must be a valid CIDR block |
| `azs` | `list(string)` | | At least two different Availability Zones. The subnet CIDR lists follow this order |
| `public_subnet_cidrs` | `list(string)` | | One valid IPv4 CIDR block per AZ, in the order of `azs` |

## Outputs

| Name | Description |
|---|---|
| `vpc_id` | ID of the VPC |
| `vpc_cidr` | IPv4 CIDR block of the VPC |
| `public_subnet_ids` | IDs of the public subnets, in the order of `azs` |

## Accepted Checkov exceptions

Recorded in [ADR 0007](../../docs/adr/0007-checkov-exceptions.md):

- `CKV2_AWS_11`: VPC flow logs

## Tests

```powershell
terraform init -backend=false
terraform test
```

The tests use `mock_provider "aws"` and need no AWS credentials. Besides the resource settings, they check that the validations reject a single AZ, duplicate AZs, a CIDR list that does not match the AZ list, and an invalid VPC CIDR.
