# Task 09: Launch template and Auto Scaling Group

Milestone: M3 Application tier

## User story

As a DevOps engineer, I want an Auto Scaling Group that launches app instances from a hardened launch template into the private subnets of both Availability Zones and registers them with the load balancer, so that the site runs on at least two instances in two zones, without public addresses or SSH.

## Business problem

- Problem 1: one server or one AZ failure takes the site down. The group keeps at least two instances, one in each private subnet, behind the load balancer, and replaces an instance that fails the ELB health check. Task 10 proves the replacement.
- Problem 4: servers exposed to the internet, SSH open, shared access keys. The instances have no public IP address, require IMDSv2 with a hop limit of 1, use encrypted gp3 volumes, run the app as an unprivileged system user, and are reached through Session Manager instead of SSH.

## Scope

- Root `envs/dev`:
  - AMI: `data "aws_ssm_parameter"` for the public parameter `/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64` ([AL2023 docs](https://docs.aws.amazon.com/linux/al2023/ug/ec2.html)). Its `insecure_value` goes to the module as `ami_id`. A newer AMI shows up in the plan as a change of `image_id` and rolls out through the instance refresh of Task 10, as ADR 0004 (Task 07) records. Tests replace the parameter with `override_data`.
  - `local.tags` with `Project`, `Environment`, `Owner`, `ManagedBy` and `Repository`. `providers.tf` uses it for `default_tags`, and the compute module gets the same map for `tag_specifications`, because `default_tags` do not reach the instances and volumes that an Auto Scaling Group launches (`docs/conventions.md`, "Tags").
  - New variables for the instance type and the minimum and maximum size of the group. `terraform.tfvars` sets `t3.micro`, 2 and 4 (`docs/conventions.md`, "Environments and IP plan").
  - `module "compute"` with the private subnet IDs (Task 04), the app security group (Task 05), the target group ARN (Task 06), the artifacts bucket name, the artifact key and the version (Task 07), the instance profile name (Task 08), `app_port` and `local.tags`.
  - Output `asg_name`.
- Module `modules/compute`:
  - Inputs (`modules/compute/variables.tf`): `name_prefix`, `ami_id`, `instance_type`, `instance_profile_name`, `app_sg_id`, `private_subnet_ids` (at least 2 different subnets, validated), `target_group_arn`, `min_size`, `max_size`, `health_check_grace_period_seconds` (default 300), `root_volume_size_gib` (default 8), `artifacts_bucket_name`, `artifact_key`, `app_version`, `app_port` (default 3000) and `tags`.
  - `aws_launch_template.this`, named `<name_prefix>-app`:
    - `image_id = var.ami_id`, `instance_type`, and `iam_instance_profile` with the instance profile name.
    - No public IP address: a `network_interfaces` block with `associate_public_ip_address = false` and `security_groups = [var.app_sg_id]`. With a `network_interfaces` block, the security groups go there and not into `vpc_security_group_ids` (`modules/compute/main.tf`).
    - `metadata_options` with `http_endpoint = "enabled"`, `http_tokens = "required"` and `http_put_response_hop_limit = 1`. The provider defaults are `"optional"` and 1.
    - `block_device_mappings` for the root volume, with `ebs` set to `volume_size = var.root_volume_size_gib`, `volume_type = "gp3"`, `encrypted = true` and `delete_on_termination = true`. The device name comes from `data "aws_ami"` for `ami_id`, and a precondition rejects a `root_volume_size_gib` smaller than the root snapshot of the AMI. The cost estimate assumes 8 GB.
    - `ebs_optimized = true`, and `monitoring` with `enabled = false`: basic monitoring only.
    - `tag_specifications` for the resource types `instance` and `volume`, with `var.tags` and `Name = "<name_prefix>-app"`.
    - No `key_name`, so no SSH key exists.
    - `user_data`: the base64 of a script rendered with `templatefile()` from a template file in the module. Its line endings are LF (`.gitattributes`); a script with CRLF fails on Linux.
  - The user data script, written for `bash`, stops at the first error:
    1. Install Node.js 24 with `dnf install -y nodejs24`. The package provides the executable `/usr/bin/node-24` ([AL2023 docs](https://docs.aws.amazon.com/linux/al2023/ug/nodejs.html)).
    2. Create a system user `app` that cannot log in.
    3. Download `s3://<artifacts_bucket_name>/<artifact_key>` with the AWS CLI and an explicit `--region`. The request goes through the S3 gateway endpoint (Task 04) and uses the instance role (Task 08). Whether the AWS CLI is on the standard AL2023 AMI: to verify.
    4. Unzip it into `/opt/app/<app_version>`, owned by root and readable by `app`, and point the symlink `/opt/app/current` to that folder, so each release has its own folder. Which unzip tool is on the AMI: to verify.
    5. Write the systemd unit `app.service`: `User=app`, `WorkingDirectory=/opt/app/current`, `ExecStart=/usr/bin/node-24 /opt/app/current/server.js`, `Environment=PORT=<app_port>` and `Environment=APP_VERSION=<app_version>`, `Restart=always`, and sandbox options (assumption: `NoNewPrivileges=yes`, `ProtectSystem=strict`, `ProtectHome=yes`, `PrivateTmp=yes`; names to verify in the `systemd.exec` manual). `TimeoutStopSec` is longer than the shutdown deadline of the app (Task 07).
    6. `systemctl daemon-reload` and `systemctl enable --now app`.
    - If a step fails, the app does not start, the instance fails the ELB health check, and the group replaces it.
  - `aws_autoscaling_group.this`, named `<name_prefix>-app`:
    - `vpc_zone_identifier = var.subnet_ids` (the private subnets) and `target_group_arns = [var.target_group_arn]`.
    - `health_check_type = "ELB"` and `health_check_grace_period = var.health_check_grace_period_seconds`. The provider requires the grace period with ELB health checks. Assumption: 300 seconds; the learning note records the boot time measured on the first apply.
    - `min_size` and `max_size` from the inputs, and no `desired_capacity`. AWS then starts the group at its minimum size ([CreateAutoScalingGroup](https://docs.aws.amazon.com/autoscaling/ec2/APIReference/API_CreateAutoScalingGroup.html)), and the scaling of Task 10 can change the desired capacity without Terraform reporting a difference.
    - `launch_template` with the template ID and `version = aws_launch_template.this.latest_version`. With `"$Latest"`, a change to the template would not start an instance refresh (provider documentation of `aws_autoscaling_group`, v6.75.0), which Task 10 needs.
  - Outputs: `asg_name`, `launch_template_id` and `launch_template_latest_version`.
  - Module README: purpose, inputs, outputs, example, and the boot sequence of an instance.
- Checkov: the expected checks on IMDSv2, the hop limit and public IP addresses pass. Handle every failed check as in Task 06. If Checkov reports detailed monitoring (ID to verify), the skip reason is cost: detailed monitoring has a charge, while basic monitoring has none (prices to verify on https://aws.amazon.com/cloudwatch/pricing/).
- Learning note: launch template versions; how the group, the target group and the health checks work together; the grace period; user data runs once, as root, at the first boot; IMDSv2 and the hop limit; `tag_specifications` and `default_tags`; how Session Manager reaches an instance without an open port.

## Out of scope

- The scaling policy and the instance refresh settings (Task 10).
- prod values (Task 11).
- Interface VPC endpoints for Systems Manager. SSM traffic goes through the NAT gateway (ADR 0003).
- SSH, key pairs and bastion hosts.
- A custom AMI (listed as an alternative in ADR 0004).
- The CloudWatch agent and app logs in CloudWatch. Task 12 uses metrics only.

## Acceptance criteria

- [ ] `terraform test` in `modules/compute` (mock provider): the launch template sets `http_endpoint = "enabled"`, `http_tokens = "required"` and `http_put_response_hop_limit = 1`.
- [ ] `terraform test` in `modules/compute`: the launch template sets `associate_public_ip_address = false`, and the instances get only the app security group.
- [ ] `terraform test` in `modules/compute`: the root volume mapping has `volume_type = "gp3"` and `encrypted = true`.
- [ ] `terraform test` in `modules/compute`: the group uses exactly the subnet IDs passed in, has exactly the target group ARN passed in, uses `health_check_type = "ELB"`, and takes `min_size` and `max_size` from the inputs.
- [ ] `terraform test` in `modules/compute`: the launch template version in the group equals the `latest_version` of the template, not `$Latest`.
- [ ] `terraform test` in `modules/compute`: the decoded user data installs `nodejs24`, downloads `s3://<bucket>/<key>` built from the inputs, unpacks the release into `/opt/app/<app_version>` with the symlink `/opt/app/current`, runs `/usr/bin/node-24 /opt/app/current/server.js` as `User=app` with `Restart=always` and the version from the input, and enables the `app` service.
- [ ] `terraform test` in `modules/compute`: `tag_specifications` for `instance` and `volume` carry every tag passed in.
- [ ] `terraform test` in `modules/compute`: a single subnet in `private_subnet_ids` fails validation (`expect_failures`).
- [ ] By reading `modules/compute/main.tf`: the group sets no `desired_capacity`, and the launch template sets no `key_name`.
- [ ] `terraform test` in `envs/dev`: with the AMI and the bucket name from `override_data`, the group is named `devop2-dev-app`.
- [ ] The engineer applies `envs/dev`. The group has 2 instances in service, one in each private subnet, and the target group shows 2 healthy targets.
- [ ] Each instance has no public IPv4 address, IMDSv2 is required with a hop limit of 1, and its root volume is gp3 and encrypted.
- [ ] Through Session Manager, `systemctl status app` shows the service active and running as the user `app`, `node-24 --version` prints a 24.x version, and `curl -s http://localhost:3000/health` returns `{"status":"ok"}`. This also shows that the role of Task 08 could download the SSE-KMS artifact with `s3:GetObject` only.
- [ ] On one instance, `sudo systemctl restart app` writes the shutdown log line of Task 07 to the journal, followed by a new startup line.
- [ ] Ten requests to `http://<alb_dns_name>/` return `availabilityZone` values that include both `ap-southeast-1a` and `ap-southeast-1b`, and the `version` equals the `app_version` output.
- [ ] Checkov reports no failed check. Every new skip has an inline reason and a row in ADR 0007.
- [ ] At the end of the session, the engineer runs `terraform destroy` in `envs/dev`, and no instance with the tag `Project = devop2` is left running.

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

- Task 04: the private subnets, the NAT gateway (for `dnf` and Session Manager) and the S3 gateway endpoint (for the artifact).
- Task 05: the app security group, which accepts the app port from the load balancer and allows HTTPS out.
- Task 06: the target group and its `/health` check.
- Task 07: the artifact key, the version, the parameter with the bucket name, and ADR 0004.
- Task 08: the instance profile.
- The engineer's steps come after the code of all tasks, in task order, on the branch of this task. `bootstrap/` has been applied with the Task 07 code.
- The Session Manager plugin for the AWS CLI is installed on the engineer's machine. The installer needs administrator rights ([AWS docs](https://docs.aws.amazon.com/systems-manager/latest/userguide/install-plugin-windows.html)).
- The vCPU quota `L-1216C47A` (Task 01) allows the instances: 2 t3.micro instances now, up to 8 during Task 10 (t3.micro vCPU count to verify).
- The AWS CLI is signed in, and `AWS_PROFILE` is set in the terminal.

## Estimate

3-4 hours

## Cost

- Prices from `docs/cost-estimate.md`, section 1 (`ap-southeast-1`, on-demand, checked 2026-12-17): t3.micro 0.0132 USD per hour; EBS gp3 0.096 USD per GB-month; NAT gateway 0.059 USD per hour and per GB processed; load balancer 0.0252 USD per hour; public IPv4 address 0.005 USD per hour.
- Two instances with 8 GB root volumes add 2 x 0.0132 = 0.0264 USD per hour, plus 16 GB x 0.096 / 730 = about 0.002 USD per hour for storage.
- dev while it runs: 0.0992 (Task 06) + 0.0264 + 0.002 = about 0.128 USD per hour, plus LCU and NAT data charges. A session of 8 hours costs about 1.02 USD.
- Package downloads by `dnf` go through the NAT gateway and are charged per GB, unless the AL2023 repositories are reached through the S3 gateway endpoint (to verify). The artifact download uses the gateway endpoint, which has no charge.
- The instances have no public IPv4 address, so they add no address charge.
- Destroy `envs/dev` at the end of the session.
