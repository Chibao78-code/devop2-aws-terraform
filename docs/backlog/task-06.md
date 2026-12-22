# Task 06: Application Load Balancer

Milestone: M3 Application tier

## User story

As a DevOps engineer, I want a public Application Load Balancer in both public subnets, with a target group that checks `/health` on the app port, so that customers reach the site through one stable address that can spread requests over instances in two Availability Zones.

## Business problem

- Problem 1: one server or one AZ failure takes the site down. The load balancer runs in both public subnets and sends requests only to targets that pass the health check. Tasks 09 and 10 add the instances and prove the failover.
- Problem 4: servers exposed to the internet, SSH open, shared access keys. Only the load balancer gets public addresses. The instances of Task 09 stay in the private subnets, and the app security group accepts traffic only from the load balancer security group (Task 05).

## Scope

- Module `modules/alb`:
  - Inputs: `name_prefix`; `vpc_id`; `subnet_ids`, the public subnet IDs, validated to have at least 2 entries; `security_group_id`, the load balancer security group from Task 05; `app_port` (number, default 3000); `deletion_protection` (bool, no default, so every environment sets it); `deregistration_delay_seconds` (number, default 30).
  - `aws_lb.this`:
    - `load_balancer_type = "application"` and `internal = false`.
    - `subnets = var.subnet_ids` and `security_groups = [var.security_group_id]`.
    - `drop_invalid_header_fields = true`. The provider default is `false`.
    - `enable_deletion_protection = var.deletion_protection`. The provider default is `false`.
    - `idle_timeout` keeps the provider default of 60 seconds. The app in Task 07 keeps idle connections open longer (65 seconds), because a target that closes a connection while the load balancer still uses it causes HTTP 502 errors ([ALB troubleshooting](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html), "HTTP 502").
    - Name `<name_prefix>-alb`, for example `devop2-dev-alb`. AWS allows at most 32 characters.
  - `aws_lb_target_group.app`:
    - `protocol = "HTTP"`, `port = var.app_port`, `target_type = "instance"` and `vpc_id = var.vpc_id`.
    - `deregistration_delay = var.deregistration_delay_seconds`. The provider default is 300 seconds, which would hold every old instance for 5 minutes during the instance refresh of Task 10. Assumption: 30 seconds is enough, because the app answers in milliseconds.
    - A `health_check` block with `protocol = "HTTP"`, `path = "/health"`, `port = "traffic-port"` and `matcher = "200"`. Interval, timeout and thresholds keep the provider defaults (30 seconds, 6 seconds, 3 healthy and 3 unhealthy checks). Task 10 can shorten them if the drills need faster detection.
    - Name `<name_prefix>-app`, for example `devop2-dev-app`, at most 32 characters. A change of `port`, `protocol` or `vpc_id` forces a new target group, and with a fixed name the old one must go first; the learning note explains how to plan such a change.
  - `aws_lb_listener.http`: port 80, protocol HTTP, and one default action of type `forward` to the target group.
  - Outputs:
    - `alb_dns_name`, `alb_arn_suffix`, `target_group_arn` and `target_group_arn_suffix`. The scaling policy of Task 10 and the alarms of Task 12 need the ARN suffixes.
    - `deletion_protection`, read from the load balancer resource. A root test can read only module outputs, not the resources inside a module (`docs/qa/review-task-04.md`, R4-01), and the tests of dev (here) and prod (Task 11) check this value.
  - Module README: purpose, inputs, outputs, example.
  - The attribute names above come from the provider documentation of v6.75.0 (pages `lb` and `lb_target_group`). Check `aws_lb_listener` with `terraform providers schema -json` before writing it.
- Root `envs/dev`:
  - `module "alb"` with the VPC ID and `public_subnet_ids` from `module.network`, `alb_sg_id` from `module.security`, `app_port` and `deletion_protection`.
  - One root variable `app_port`, passed to both `modules/security` and `modules/alb`, so that the security group rules and the target group cannot use different ports. If Task 05 did not add it, add it now.
  - New variable `alb_deletion_protection` without a default. `terraform.tfvars` sets `app_port = 3000` and `alb_deletion_protection = false` (`docs/conventions.md`, "Environments and IP plan").
  - Output `alb_dns_name`.
- Checkov: run it and handle every failed check. Fix the code first. A skip needs an inline `# checkov:skip=<ID>: <reason>` and a row in ADR 0007. Expected findings, with IDs to verify in the Checkov output:
  - Plain HTTP instead of HTTPS (expected: `CKV_AWS_2`, `CKV_AWS_103`, `CKV2_AWS_20`): skip until Task 17, which adds HTTPS. The ADR rows say "Remove when: Task 17".
  - Access logs (expected: `CKV_AWS_91`): skip. The logs need a second bucket and grow with every request. Compensating control: the load balancer metrics in CloudWatch, with alarms from Task 12.
  - AWS WAF (expected: `CKV2_AWS_28`): skip. A web ACL has a monthly charge (price to verify on https://aws.amazon.com/waf/pricing/). Compensating controls: only port 80 is open, and invalid header fields are dropped.
  - Deletion protection (expected: `CKV_AWS_150`): dev turns it off on purpose, so that the environment can be torn down at the end of each session; prod turns it on (Task 11). The inline skip sits in the module, so it also covers prod; the prod root test proves the prod value.
  - Any other failed check that cannot be fixed in code needs the reviewer's approval before a skip is added. Example: a check on the HTTP protocol of the target group. TLS between the load balancer and the instances is not planned, even after Task 17.
- Learning note: how a request flows (DNS name, a load balancer node in each AZ, listener, target group, health check); why the load balancer returns 503 while the target group is empty; what deregistration delay and idle timeout do.

## Out of scope

- HTTPS, ACM certificates and the redirect from HTTP to HTTPS (Task 17).
- Instances and their registration in the target group (Task 09). Until then the target group is empty.
- Access logs and AWS WAF. They are recorded as exceptions in ADR 0007.
- The scaling policy on `ALBRequestCountPerTarget` (Task 10) and the alarms (Task 12).
- prod (Task 11), where deletion protection is on.

## Acceptance criteria

- [ ] `terraform test` in `modules/alb` (mock provider): the load balancer is of type `application`, is internet-facing (`internal = false`), uses exactly the subnet IDs passed in, and has only the load balancer security group.
- [ ] `terraform test` in `modules/alb`: `drop_invalid_header_fields` is true.
- [ ] `terraform test` in `modules/alb`: the listener uses port 80 and protocol HTTP, and its only default action forwards to the target group of the module.
- [ ] `terraform test` in `modules/alb`: the target group uses protocol HTTP, port `app_port` (3000 by default) and target type `instance`; its health check uses path `/health` and matcher `200`.
- [ ] `terraform test` in `modules/alb`: `enable_deletion_protection` follows the `deletion_protection` input, in one run with `true` and one run with `false`.
- [ ] `terraform test` in `modules/alb`: a single subnet fails validation (`expect_failures`).
- [ ] `terraform test` in `envs/dev`: the `deletion_protection` output of `module.alb` is `false`.
- [ ] The engineer applies `envs/dev`. `curl.exe -i http://<alb_dns_name>/` returns status 503 while no targets are registered ([ALB troubleshooting](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html), "HTTP 503").
- [ ] In the EC2 console, the load balancer is active and internet-facing in `ap-southeast-1a` and `ap-southeast-1b`, with the load balancer security group, deletion protection off and "Drop invalid header fields" on.
- [ ] Checkov reports no failed check. Every new skip has an inline reason and a row in ADR 0007, and the rows for plain HTTP say "Remove when: Task 17".
- [ ] At the end of the session, the engineer runs `terraform destroy` in `envs/dev`. The EC2 console shows no load balancer and the VPC console no NAT gateway in the Available state.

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

- Tasks 03 and 04: `modules/network` with one public subnet per AZ (`public_subnet_ids`), and the `envs/dev` root.
- Task 05: `modules/security` with its output `alb_sg_id`.
- The engineer's steps (apply, `curl.exe`, console checks, destroy, pull request) come after the code of all tasks is done. They run in task order, on the branch of this task, so that the plan matches the numbers in the learning note.
- Before the apply: the state bucket from Task 02 exists, `envs/dev/backend.hcl` names it, the AWS CLI is signed in, and `AWS_PROFILE` is set in the terminal.

## Estimate

2-3 hours

## Cost

- The load balancer is billed per hour and per load balancer capacity unit (LCU) hour. An internet-facing load balancer also has public IPv4 addresses, at least one per AZ (the number to verify in the console), each billed per hour.
- `envs/dev` still contains the NAT gateway from Task 04.
- Prices from `docs/cost-estimate.md`, section 1 (`ap-southeast-1`, on-demand, checked 2026-12-17): load balancer 0.0252 USD per hour and 0.008 USD per LCU-hour; public IPv4 address 0.005 USD per hour; NAT gateway 0.059 USD per hour and 0.059 USD per GB processed.
- dev while it runs: 0.059 + 0.005 (NAT gateway and its address) + 0.0252 + 2 x 0.005 (load balancer and two addresses) = 0.0992 USD per hour, plus LCU and NAT data charges. A session of 8 hours costs about 0.79 USD.
- Destroy `envs/dev` at the end of the session.
