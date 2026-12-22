# security

Two security groups for the web tier: the internet reaches only the load balancer, and only the load balancer reaches the app. No rule opens port 22; engineers reach the instances through SSM Session Manager (Tasks 08 and 09).

| Resource | Setting | Why |
|---|---|---|
| `aws_security_group.alb` | Name `<name_prefix>-alb`, own description, no inline rules | The load balancer (Task 6) uses this group |
| `aws_security_group.app` | Name `<name_prefix>-app`, own description, no inline rules | The app instances (Task 9) use this group |
| `aws_vpc_security_group_ingress_rule.alb_http` | TCP 80 from `0.0.0.0/0` | Customers reach the site over HTTP. HTTPS on 443 arrives in Task 17 |
| `aws_vpc_security_group_egress_rule.alb_to_app` | TCP `app_port` to the app security group | The load balancer can forward requests and run health checks against the app, and reach nothing else |
| `aws_vpc_security_group_ingress_rule.app_from_alb` | TCP `app_port` from the load balancer security group | Only the load balancer can open a connection to the app. The rule names a group, not a CIDR block, so it keeps working when load balancer nodes change address |
| `aws_vpc_security_group_egress_rule.app_https` | TCP 443 to `0.0.0.0/0` | The instances reach SSM, S3 (through the gateway endpoint) and the `dnf` package repositories over HTTPS |

Every rule is a separate resource with its own description, as the AWS provider recommends for `aws_vpc_security_group_ingress_rule` and `aws_vpc_security_group_egress_rule`. Do not add inline `ingress` or `egress` blocks to the groups: the provider documentation warns that mixing both styles causes rule conflicts. When Terraform creates a group in a VPC, it removes the allow-all egress rule that AWS adds, so each group allows only the rules above.

Security groups are stateful: the response to an allowed connection is always allowed back, so no rule is needed for return traffic.

## Usage

```hcl
module "security" {
  source = "../../modules/security"

  name_prefix = "devop2-dev"
  vpc_id      = module.network.vpc_id
  app_port    = 3000
}
```

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | | Prefix for the name and `Name` tag of each security group, for example `devop2-dev` |
| `vpc_id` | `string` | | ID of the VPC that holds both groups |
| `app_port` | `number` | `3000` | TCP port that the app listens on. A whole number from 1 to 65535, and not 22 |

## Outputs

| Name | Description |
|---|---|
| `alb_sg_id` | ID of the load balancer security group |
| `app_sg_id` | ID of the app security group. The output waits for the two rules of the group, so a launch template that uses it starts instances only when the load balancer can reach them and they can reach HTTPS |
| `app_port` | Port that the app security group accepts from the load balancer, read from the rule. Root module tests read it to check which port reaches the module |
| `vpc_id` | VPC of the security groups, read from the load balancer group. Root module tests read it to check that the groups land in the VPC of the environment |

## Cost

Security groups and their rules have no charge.

## Accepted Checkov exceptions

Recorded in [ADR 0007](../../docs/adr/0007-checkov-exceptions.md):

- `CKV_AWS_260` on `alb_http`: port 80 is open to the internet until Task 17.
- `CKV2_AWS_5` on both groups. `alb`: the load balancer of `modules/alb` uses the group, but the ID reaches it from the output of this module into the input of the alb module, and Checkov does not follow an ID from one module's output into another module's input, so it still reports the group. `app`: the launch template of `modules/compute` (Task 9) uses the group and gets the ID the same way; with the skip removed, Checkov 3.4.15 still reports the group.

## Limits

A rule that someone adds by hand in the console is a separate object that Terraform did not create and does not track, so `terraform plan` does not report it as drift. Review the inbound and outbound rules in the console after each change, and keep every rule in this module.

## Tests

```powershell
terraform init -backend=false
terraform test
```

The tests use `mock_provider "aws"` and need no AWS credentials. `tests/security.tftest.hcl` checks:

- the names, Name tags, descriptions and VPC of both groups, and that they have no inline rules;
- that the only ingress rule of the app group references the load balancer group and uses `app_port`;
- that the only ingress rule of the load balancer group is TCP 80 from `0.0.0.0/0`;
- that the load balancer group sends traffic only to the app group, on `app_port`, and that the app group sends only TCP 443;
- that no rule opens port 22 or a port range that contains it, that no rule allows all traffic (`ip_protocol = "-1"`), and that every rule has a description;
- that a custom `app_port` changes both rules between the groups and nothing else;
- that `app_port` rejects 0, 65536, 3000.5 and 22, and accepts 1 and 65535.
