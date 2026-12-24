# alb

A public Application Load Balancer for the web tier. Customers reach one stable DNS name; the load balancer has a node in each public subnet and forwards requests only to targets that pass the health check. The Auto Scaling Group of Task 9 registers its instances in the target group. Until then the target group is empty and the load balancer answers HTTP 503.

| Resource | Setting | Why |
|---|---|---|
| `aws_lb.this` | Name `<name_prefix>-alb`; `load_balancer_type = "application"`, `internal = false`; `subnets = var.subnet_ids`; `security_groups = [var.security_group_id]` | Internet-facing, in at least two Availability Zones, with only the load balancer security group of `modules/security` |
| | `drop_invalid_header_fields = true` | Header fields with names that are not letters, digits and hyphens are removed instead of reaching the app. The provider default is `false` |
| | `enable_deletion_protection = var.deletion_protection` | No default: dev sets `false`, so the environment can be torn down at the end of a session; prod sets `true` (Task 11) |
| | `idle_timeout` not set (60 seconds) | The app (Task 7) keeps idle connections open for 65 seconds, longer than the load balancer, so the load balancer never reuses a connection that the app has just closed. That race gives HTTP 502 |
| `aws_lb_target_group.app` | Name `<name_prefix>-app`; HTTP on `app_port`; `target_type = "instance"`; `vpc_id = var.vpc_id` | The Auto Scaling Group registers instance IDs. TLS ends at the load balancer (Task 17); the hop to the app stays inside the VPC |
| | Health check: HTTP, path `/health`, port `traffic-port`, matcher `200`; every `health_check_interval_seconds` (10), timeout `health_check_timeout_seconds` (5), `healthy_threshold` 2, `unhealthy_threshold` 2 | Only instances whose app answers `/health` with 200 get requests. With 2 checks 10 seconds apart, a new instance gets requests about 20 seconds after its app answers, and a failed one stops getting them about 20 seconds after it fails. The provider defaults (30 seconds, 6 seconds, 3 and 3 checks) would take about 90 seconds each way, which slows every deployment of Task 10 |
| | `deregistration_delay = var.deregistration_delay_seconds` (default 30) | During an instance refresh (Task 10) a target being removed gets 30 seconds to finish its requests. The provider default of 300 would hold every old instance for 5 minutes; the app answers in milliseconds |
| `aws_lb_listener.http` | Port 80, protocol HTTP, one default action `forward` to the target group | HTTPS on 443 and the redirect from 80 arrive in Task 17 |

## Usage

```hcl
module "alb" {
  source = "../../modules/alb"

  name_prefix         = "devop2-dev"
  vpc_id              = module.network.vpc_id
  subnet_ids          = module.network.public_subnet_ids
  security_group_id   = module.security.alb_sg_id
  app_port            = 3000
  deletion_protection = false
}
```

Pass the same `app_port` to `modules/security`, so that the security group rules and the target group use the same port.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | | Prefix for the names and `Name` tags, for example `devop2-dev`. At most 28 characters (the names add 4 and AWS allows 32), only letters, digits and hyphens, not starting or ending with a hyphen, and not `internal` or `internal-...` |
| `vpc_id` | `string` | | VPC of the target group; the VPC of the subnets |
| `subnet_ids` | `list(string)` | | Public subnet IDs, one per Availability Zone. At least 2 different subnets |
| `security_group_id` | `string` | | The load balancer security group (`alb_sg_id` of `modules/security`) |
| `app_port` | `number` | `3000` | Port of the target group. A whole number from 1 to 65535 |
| `deletion_protection` | `bool` | | `true` in prod, `false` in dev. No default, and `null` is rejected |
| `deregistration_delay_seconds` | `number` | `30` | Seconds a target being removed keeps its in-flight requests. A whole number from 0 to 3600 |
| `health_check_interval_seconds` | `number` | `10` | Seconds between two health checks of one target. A whole number from 5 to 300 |
| `health_check_timeout_seconds` | `number` | `5` | Seconds after which an unanswered check fails. A whole number from 2 to 120, smaller than the interval |
| `healthy_threshold` | `number` | `2` | Checks in a row that must pass before a target gets requests. A whole number from 2 to 10 |
| `unhealthy_threshold` | `number` | `2` | Checks in a row that must fail before a target stops getting requests. A whole number from 2 to 10 |

The ranges come from the provider documentation of `aws_lb_target_group` (v6.75.0, `health_check` block) and the [CreateTargetGroup API](https://docs.aws.amazon.com/elasticloadbalancing/latest/APIReference/API_CreateTargetGroup.html) (read 2026-12-22). The rule that the timeout is smaller than the interval is the module's own: one check ends before the next one starts.

## Outputs

| Name | Description |
|---|---|
| `alb_dns_name` | Public DNS name of the load balancer |
| `alb_arn` | ARN of the load balancer (contains the account ID) |
| `alb_arn_suffix` | `app/<name>/<id>`, the CloudWatch dimension for the scaling policy (Task 10) and the alarms (Task 12) |
| `alb_zone_id` | Canonical hosted zone ID, for a Route 53 alias record (Task 17) |
| `target_group_arn` | ARN of the target group; the Auto Scaling Group (Task 9) uses it. The output waits for the listener, so the group and the scaling policy are created only after the target group is attached to the load balancer |
| `target_group_arn_suffix` | `targetgroup/<name>/<id>`, the CloudWatch dimension (Tasks 10 and 12). Waits for the listener like `target_group_arn` |
| `deletion_protection` | Whether deletion protection is on, read from the load balancer |
| `subnet_ids` | Subnets of the load balancer, read from the load balancer |
| `security_group_ids` | Security groups of the load balancer, read from the load balancer |
| `app_port` | Port of the target group, read from the target group |
| `vpc_id` | VPC of the target group, read from the target group |

The last five outputs are read from the resources so that root module tests can check the wiring; a test can read only the outputs of a child module.

## Changes that replace the target group

A new `app_port`, `protocol` or `vpc_id` forces a new target group. The name is fixed and must be unique in the Region, so Terraform must remove the old target group before it creates the new one. AWS deletes a target group only when no listener action references it ([DeleteTargetGroup](https://docs.aws.amazon.com/elasticloadbalancing/latest/APIReference/API_DeleteTargetGroup.html), error `ResourceInUse`), and the listener still forwards to the old one. Plan such a change on purpose: for example, rename the target group in the same change, or remove the environment and create it again.

## Cost

`ap-southeast-1`, on-demand (`docs/cost-estimate.md`, checked 2026-12-17): 0.0252 USD per load balancer hour, plus 0.008 USD per LCU-hour, plus 0.005 USD per hour for each public IPv4 address (at least one per Availability Zone). Target groups and listeners have no charge.

## Accepted Checkov exceptions

Recorded in [ADR 0007](../../docs/adr/0007-checkov-exceptions.md):

- `CKV_AWS_2` and `CKV_AWS_103` on `aws_lb_listener.http`, and `CKV2_AWS_20` on `aws_lb.this`: plain HTTP until Task 17.
- `CKV_AWS_91` on `aws_lb.this`: no access logs (second bucket, storage cost).
- `CKV_AWS_150` on `aws_lb.this`: deletion protection is an input; dev turns it off on purpose, prod turns it on.
- `CKV2_AWS_28` on `aws_lb.this`: no AWS WAF (monthly charge).
- `CKV_AWS_378` on `aws_lb_target_group.app`: HTTP from the load balancer to the app, inside the VPC.

## Tests

```powershell
terraform init -backend=false
terraform test
```

The tests use `mock_provider "aws"` and need no AWS credentials. The mock sets ARNs in the AWS format, because the provider checks the ARNs that the listener receives. `tests/alb.tftest.hcl` checks:

- that the load balancer is an internet-facing Application Load Balancer with exactly the subnets passed in, only the load balancer security group, `drop_invalid_header_fields` on and the expected name;
- that the target group uses HTTP, `app_port` and target type `instance` in the VPC passed in, with a 30-second deregistration delay and a health check on `/health` with matcher `200`, a 10-second interval, a 5-second timeout and thresholds of 2 and 2;
- that the listener belongs to the load balancer, uses port 80 and HTTP, and has one default action that forwards to the target group;
- that every output comes from the right resource, including `vpc_id` from the target group;
- that `enable_deletion_protection` follows `deletion_protection`, once with `true` and once with `false`, and that `null` is rejected;
- that a custom `app_port` and deregistration delay reach the target group, and that a 28-character prefix gives names of exactly 32 characters;
- that custom health check values reach the target group, that the ends of the ranges (interval 5 and 300, timeout 2 and 120, thresholds 10) are accepted, and that an interval of 4, 301 or 10.5, a timeout of 1, 121 or equal to the interval, and thresholds of 1 or 11 are rejected;
- that one subnet, two equal subnets, a 29-character prefix, a prefix with `_`, a prefix that starts with a hyphen or with `internal-`, `app_port` 0 or 3000.5, and a deregistration delay of -1 or 3601 are rejected.

`tests/alb_edge_cases.tftest.hcl` (written by QA, `docs/qa/review-task-06.md`, section 5.2) adds edge cases: the ends of the port and delay ranges, a fractional delay, `app_port` equal to the listener port, short and malformed prefixes, and subnet lists of 0, 3 or a repeated entry.
