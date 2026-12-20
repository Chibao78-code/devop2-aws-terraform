# Task 05: Security groups for the load balancer and the app

Milestone: M2 Core infrastructure

## User story

As a DevOps engineer, I want security groups that let the internet reach only the load balancer and let only the load balancer reach the app, so that the servers are never directly exposed and SSH is never open.

## Business problem

- Problem 4: servers exposed to the internet, SSH open, shared access keys. This task covers two parts of the fix. The app security group accepts traffic only from the load balancer's security group, and no rule opens port 22.

## Scope

- Module `modules/security`:
  - Inputs: `name_prefix`, `vpc_id` and `app_port` (number, default 3000).
  - `aws_security_group.alb` and `aws_security_group.app`, each with a `description` and no inline rules.
  - Each rule is a separate resource:
    - `aws_vpc_security_group_ingress_rule.alb_http`: TCP 80 from `0.0.0.0/0`.
    - `aws_vpc_security_group_egress_rule.alb_to_app`: TCP `app_port` to the app security group (`referenced_security_group_id`).
    - `aws_vpc_security_group_ingress_rule.app_from_alb`: TCP `app_port` from the load balancer security group (`referenced_security_group_id`).
    - `aws_vpc_security_group_egress_rule.app_https`: TCP 443 to `0.0.0.0/0`, for SSM, S3 and package downloads with `dnf`.
  - Outputs: `alb_sg_id` and `app_sg_id`.
  - Module README: purpose, inputs, outputs, example.
- Wire the module into `envs/dev`.
- Checkov reports `CKV_AWS_260` because port 80 is open to the internet. This is intended until HTTPS arrives in Task 17. Skip it inline with that reason and add it to ADR 0007.
- The learning note explains two points:
  - Security groups are stateful, so return traffic needs no rule.
  - A rule added by hand in the console is not detected as drift. Each rule is a separate resource, and Terraform does not know about a rule it did not create.

## Out of scope

- HTTPS on port 443 (Task 17).
- SSH access of any kind. Engineers use SSM Session Manager (Tasks 08 and 09).
- Detecting rules that someone adds by hand. Task 15 reports drift only for resources that Terraform manages.

## Acceptance criteria

- [ ] `terraform test` in `modules/security`: the only ingress rule of the app security group references the load balancer security group (`referenced_security_group_id`) and uses `app_port`.
- [ ] `terraform test` in `modules/security`: no rule has `from_port` or `to_port` equal to 22.
- [ ] `terraform test` in `modules/security`: the only ingress rule of the load balancer security group opens port 80.
- [ ] The engineer applies `envs/dev` and checks the inbound rules of both security groups in the console.
- [ ] Checkov reports no failed check. `CKV_AWS_260` is skipped inline with a reason and listed in ADR 0007.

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

- Task 03: the VPC ID from `modules/network`, and the `envs/dev` root.
- Task 04 is done. Tasks run in order, so `envs/dev` already contains the NAT gateway.

## Estimate

1-2 hours

## Cost

- Security groups have no charge.
- Applying `envs/dev` also creates the NAT gateway from Task 04, which is billed per hour. Destroy `envs/dev` at the end of the session.
- See `docs/cost-estimate.md` for prices.
