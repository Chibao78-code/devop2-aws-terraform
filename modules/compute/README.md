# compute

The app tier: a launch template that describes one hardened app instance, and an Auto Scaling Group that keeps between `min_size` and `max_size` of them in the private subnets and registers them in the target group of the load balancer (`modules/alb`). The group replaces an instance that fails the load balancer health check, so the site keeps running when one instance or one Availability Zone fails.

The instances have no public IP address and no SSH key. Engineers reach them through Session Manager, which the instance role of `modules/app-iam` allows. A target tracking policy adds and removes instances with the request load, and an instance refresh replaces every instance after a new release without dropping a request (see "Scaling and deploys").

| Resource | Setting | Why |
|---|---|---|
| `data.aws_region.current` | | The boot script passes the Region to the AWS CLI explicitly |
| `data.aws_ami.this` | Filter `image-id = var.ami_id` | Gives the root device name and the root snapshot size of the AMI, so the volume mapping replaces the real root volume instead of adding a second one |
| `aws_launch_template.this` | Name `<name_prefix>-app`; `image_id`, `instance_type`, `iam_instance_profile { name }`; no `key_name` | No key pair exists, so nobody can log in over SSH |
| | `network_interfaces`: `device_index = 0`, `associate_public_ip_address = false`, `delete_on_termination = true`, `security_groups = [var.app_sg_id]` | No public IPv4 address, only the app security group. With a `network_interfaces` block AWS takes the groups from the interface, not from `vpc_security_group_ids` |
| | `metadata_options`: `http_endpoint = "enabled"`, `http_tokens = "required"`, `http_put_response_hop_limit = 1` | IMDSv2 only. Every metadata request, including the one for the role credentials, needs a session token, which a server-side request forgery through the app cannot get. Hop limit 1 keeps the token answer inside the instance |
| | `block_device_mappings` for the root device of the AMI: `gp3`, `encrypted = true`, `delete_on_termination = true`, `volume_size = var.root_volume_size_gib` (8) | Encrypted with the AWS managed key `aws/ebs`; the volume goes away with the instance. A precondition stops the plan when the size is smaller than the root snapshot of the AMI |
| | `ebs_optimized = true`, `monitoring { enabled = false }` | Basic monitoring (5-minute metrics) has no charge; detailed monitoring does. The group metrics and the load balancer metrics cover scaling and the alarms of Task 12 |
| | `tag_specifications` for `instance` and `volume`: `var.tags` plus `Name = <name_prefix>-app` | `default_tags` of the provider do not reach what an Auto Scaling Group launches |
| | `user_data = base64encode(templatefile(...))`, `update_default_version = true` | See "Boot sequence". Every change makes a new template version and the default one |
| `aws_autoscaling_group.this` | Name `<name_prefix>-app`; `vpc_zone_identifier = var.private_subnet_ids`; `target_group_arns = [var.target_group_arn]` | The group spreads the instances across the private subnets and registers each one in the target group |
| | `health_check_type = "ELB"`, `health_check_grace_period = var.health_check_grace_period_seconds` (300) | The group replaces an instance that the load balancer reports unhealthy, not only one that fails the EC2 status checks. The grace period covers the boot |
| | `min_size`, `max_size`; no `desired_capacity` | AWS starts the group at `min_size` ([CreateAutoScalingGroup](https://docs.aws.amazon.com/autoscaling/ec2/APIReference/API_CreateAutoScalingGroup.html)), and the scaling policy changes the desired capacity without a difference in the plan. A precondition requires `max_size >= 2 * min_size`, the room that the instance refresh needs |
| | `default_instance_warmup = var.instance_warmup_seconds` (240) | One warmup for scaling and for the instance refresh, as AWS recommends ([default instance warmup](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-default-instance-warmup.html), read 2026-12-22) |
| | `launch_template { id, version = aws_launch_template.this.latest_version }` | A version number, not `$Latest`: a new template version changes the group, which starts the instance refresh. With `$Latest` the provider starts no refresh |
| | `instance_refresh`: `strategy = "Rolling"`, `min_healthy_percentage = var.refresh_min_healthy_percentage` (100), `max_healthy_percentage = var.refresh_max_healthy_percentage` (200), `instance_warmup = var.instance_warmup_seconds`, `skip_matching = false` | Launch before terminate. See "Scaling and deploys" |
| | `enabled_metrics`: the 7 `Group*` metrics, `metrics_granularity = "1Minute"` | Group metrics at one-minute granularity have no charge but must be turned on ([Amazon EC2 Auto Scaling, CloudWatch metrics](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-metrics.html), read 2026-12-22) |
| | `tag` blocks with `var.tags` and `Name`, `propagate_at_launch = false` | `default_tags` do not reach the group either. The instances get their tags once, from the launch template |
| `aws_autoscaling_policy.this` | Name `<name_prefix>-app-requests-per-target`; `policy_type = "TargetTrackingScaling"`; predefined metric `ALBRequestCountPerTarget` with `resource_label = "<alb_arn_suffix>/<target_group_arn_suffix>"`; `target_value = var.requests_per_target`; `disable_scale_in = false`; no `estimated_instance_warmup` | The group follows the requests per instance per minute. The policy has no warmup of its own, so the default instance warmup of the group applies |

## Scaling and deploys

**Scaling.** AWS creates two CloudWatch alarms for the target tracking policy and manages them itself. When the requests per instance per minute stay above `requests_per_target`, the group raises its desired capacity, up to `max_size`; when they stay below, it lowers it, down to `min_size`. Scale in is more gradual than scale out ([target tracking](https://docs.aws.amazon.com/autoscaling/ec2/userguide/as-scaling-target-tracking.html), read 2026-12-22). A new instance counts in the metric only after `instance_warmup_seconds`.

**Deploys.** A change in `app/` gives a new version and a new artifact key (`modules/release`), so the user data changes and AWS creates a new launch template version. The group uses `latest_version`, so its `launch_template` changes, and a change of `launch_template` always starts an instance refresh; no `triggers` are needed. Terraform does not wait for the refresh to finish ([provider documentation, `aws_autoscaling_group`, `instance_refresh`](https://registry.terraform.io/providers/hashicorp/aws/6.75.0/docs/resources/autoscaling_group), v6.75.0, read 2026-12-22).

With a minimum healthy percentage of 100, the group launches new instances before it terminates old ones; the maximum of 200 lets it launch a new instance for every old one at once. The difference between the two may be at most 100 ([How an instance refresh works](https://docs.aws.amazon.com/autoscaling/ec2/userguide/instance-refresh-overview.html), read 2026-12-22). The environment roots keep these defaults. The inputs `refresh_min_healthy_percentage` (0 to 100) and `refresh_max_healthy_percentage` (100 to 200) exist so that the limits are validated and tested; a precondition on the group rejects a gap above 100 in the plan, before AWS would reject it during the deployment. With 2 instances:

1. The group launches 2 new instances (4 in total). They boot, register in the target group and pass the health check.
2. The group waits `instance_warmup_seconds` after each new instance is `InService`.
3. The group terminates the 2 old instances. Each one leaves the target group first: the load balancer sends it no new request, and open requests may finish during the deregistration delay of the target group (30 seconds, `modules/alb`) ([instance lifecycle, "Scale in"](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-lifecycle.html), read 2026-12-22). Then systemd sends SIGTERM, and the app closes idle connections and exits after its open requests.

`skip_matching` stays `false`: skip matching compares the launch template and instance types, not the code that user data downloads (same AWS page, "Limitations").

The precondition `max_size >= 2 * min_size` keeps room for step 1 at the normal size. When the group has scaled out above `max_size / 2` at the time of a deploy, 200% of the desired capacity is above `max_size`; whether the refresh then replaces fewer instances at a time or exceeds `max_size` is not documented on the pages above (to verify in drill 3 of the runbook).

A boot that takes longer than the warmup is the main risk: the refresh would stop the old instances while the new ones still answer `initial` or fail. The default of 240 seconds is an assumption (to verify: measure the time from `InService` to a healthy target in the drills, and adjust).

## Boot sequence

cloud-init runs the user data (`templates/user_data.sh.tftpl`) once, as root, at the first boot of each instance. The script is bash with `set -euo pipefail`, so it stops at the first error. Each step is logged to `/var/log/cloud-init-output.log` and to the journal (`journalctl -t devop2-user-data`).

1. `dnf install -y nodejs24 unzip`. The package `nodejs24` provides `/usr/bin/node-24` ([AL2023, Node.js](https://docs.aws.amazon.com/linux/al2023/ug/nodejs.html)). `unzip` is installed explicitly, without assuming it is on the AMI.
2. Create the system user and group `app`, without a home directory or a login shell.
3. Download `s3://<artifacts_bucket_name>/<artifact_key>` with `aws s3 cp --region <region>`. The AWS CLI v2 (`awscli-2`) is in the package list of the standard AL2023 AMI ([Comparing packages installed on AL2023 images](https://docs.aws.amazon.com/linux/al2023/ug/image-comparison.html), read 2026-12-22). It uses the instance role credentials, and the request goes through the S3 gateway endpoint of `modules/network`. The download runs as the condition of an `until` loop: up to 5 attempts, 10 seconds apart. Each failed attempt writes `release download attempt N of 5 failed` to the journal, and after the fifth the script logs `release download failed 5 times, giving up` and ends with `exit 1`, so the boot fails. The AWS CLI retries only transient and throttling errors itself ([AWS CLI retries](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-retries.html)); the loop also covers an `AccessDenied` while a new instance profile propagates, and a short S3 outage, which would otherwise cost a whole boot cycle. A command in the condition of `until` neither stops the script under `set -e` nor runs the `ERR` trap, so the loop decides when to give up.
4. Unpack the zip into `/opt/app/<app_version>`, owned by root and readable by everyone, and point the symlink `/opt/app/current` at it.
5. Write `/etc/systemd/system/app.service`: `User=app`, `Group=app`, `ExecStart=/usr/bin/node-24 /opt/app/current/server.js`, `Environment=PORT=<app_port>`, `Environment=APP_VERSION=<app_version>`, `Restart=always`, `TimeoutStopSec=30` (the app stops within 10 seconds and exits at the latest after 15), the sandbox options `NoNewPrivileges=yes`, `ProtectSystem=strict`, `ProtectHome=yes`, `PrivateTmp=yes` ([systemd.exec](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html), read 2026-12-22), and app output to the journal (`journalctl -u app`).
6. `systemctl daemon-reload` and `systemctl enable --now app`.

If a step fails, the app never starts, the instance fails the load balancer health check after the grace period, and the group replaces it. A step that always fails (for example a missing key, which S3 reports as `403 Access Denied` because the role has no `s3:ListBucket`) makes the group replace instances again and again, each after 5 download attempts; check `journalctl -t devop2-user-data` on a failing instance through Session Manager.

Every value that goes into the script is validated in `variables.tf`: the bucket is an S3 bucket name, the key holds only letters, digits, `.`, `_`, `-` and `/` and ends in `.zip`, the version holds only letters, digits, `.`, `_` and `-`, and the port is a whole number from 1024 to 65535 (the app does not run as root). No value can break out of the quotes of the script or add a line to the unit file.

User data runs only at the first boot. A new release means a new key, a new script, a new launch template version, and new instances through the instance refresh.

## Usage

```hcl
data "aws_ssm_parameter" "ami" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

module "compute" {
  source = "../../modules/compute"

  name_prefix           = "devop2-dev"
  ami_id                = data.aws_ssm_parameter.ami.insecure_value
  instance_type         = "t3.micro"
  instance_profile_name = module.app_iam.instance_profile_name
  app_sg_id             = module.security.app_sg_id
  private_subnet_ids    = module.network.private_subnet_ids
  target_group_arn      = module.alb.target_group_arn
  min_size              = 2
  max_size              = 4
  alb_arn_suffix          = module.alb.alb_arn_suffix
  target_group_arn_suffix = module.alb.target_group_arn_suffix
  requests_per_target     = 60
  artifacts_bucket_name = module.release.artifact_bucket
  artifact_key          = module.release.artifact_key
  app_version           = module.release.artifact_version
  app_port              = 3000
  tags                  = local.tags
}
```

`t3` instances are x86_64, so they need the x86_64 AMI. An Arm instance type such as `t4g.micro` needs the `arm64` parameter instead; the module does not check that the two match.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | | Prefix of the names, for example `devop2-dev`. 1 to 60 letters, digits and hyphens, not starting or ending with a hyphen |
| `ami_id` | `string` | | AMI ID (`ami-` and 8 or 17 hex characters) |
| `instance_type` | `string` | | `<family>.<size>` in lower case, for example `t3.micro` |
| `instance_profile_name` | `string` | | Instance profile name (not an ARN), from `modules/app-iam` |
| `app_sg_id` | `string` | | The app security group, from `modules/security`; the only group of the instances |
| `private_subnet_ids` | `list(string)` | | At least 2 different private subnets, one per Availability Zone |
| `target_group_arn` | `string` | | Target group ARN, from `modules/alb` |
| `min_size` | `number` | | Whole number, at least 2: one instance per Availability Zone |
| `max_size` | `number` | | Whole number, at least `min_size`, and at least `2 * min_size` (precondition on the group) |
| `alb_arn_suffix` | `string` | | ARN suffix of the load balancer, `app/<name>/<id>`, from `modules/alb`; a full ARN is rejected |
| `target_group_arn_suffix` | `string` | | ARN suffix of the target group, `targetgroup/<name>/<id>`, from `modules/alb`; a full ARN is rejected |
| `requests_per_target` | `number` | | Scaling target in requests per instance per minute, a whole number of at least 1 |
| `instance_warmup_seconds` | `number` | `240` | Default instance warmup of the group and warmup of the instance refresh, a whole number from 30 to 900 |
| `refresh_min_healthy_percentage` | `number` | `100` | Share of the desired capacity that an instance refresh keeps in service, a whole number from 0 to 100 |
| `refresh_max_healthy_percentage` | `number` | `200` | Share of the desired capacity that the group may reach during a refresh, a whole number from 100 to 200, at most 100 above the minimum (precondition); `max_size` must be at least this share of `min_size` |
| `health_check_grace_period_seconds` | `number` | `300` | Whole number from 60 to 1800 |
| `root_volume_size_gib` | `number` | `8` | Whole number from 8 to 64, and at least the root snapshot of the AMI |
| `artifacts_bucket_name` | `string` | | S3 bucket name of the release |
| `artifact_key` | `string` | | S3 key of the release zip |
| `app_version` | `string` | | Release version, 1 to 64 letters, digits, `.`, `_`, `-` |
| `app_port` | `number` | `3000` | Port of the app, from 1024 to 65535 |
| `tags` | `map(string)` | `{}` | Tags for the instances, the volumes and the group |

## Outputs

| Name | Description |
|---|---|
| `asg_name` | Name of the group, `<name_prefix>-app` |
| `launch_template_id` | ID of the launch template |
| `launch_template_latest_version` | Latest version number of the template, used by the group |
| `instance_type` | Instance type, read from the template |
| `min_size`, `max_size` | Sizes, read from the group |
| `requests_per_target` | Scaling target, read from the policy |
| `scaling_resource_label` | Resource label of the scaling metric, read from the policy |
| `scaling_policy_name` | Name of the policy, `<name_prefix>-app-requests-per-target` |
| `subnet_ids` | Subnets of the group, read from the group |
| `target_group_arns` | Target groups of the group, read from the group (contain the account ID) |
| `security_group_ids` | Security groups of the instances, read from the template |
| `instance_profile_name` | Instance profile, read from the template |
| `image_id` | AMI, read from the template |
| `instance_tags` | Tags of new instances, read from the template |
| `user_data_script` | The decoded boot script; it holds no secret |

The outputs after `max_size` are read from the resources so that root module tests can check the wiring; a test can read only the outputs of a child module.

## Cost

`ap-southeast-1`, on-demand (`docs/cost-estimate.md`, checked 2026-12-17): t3.micro 0.0132 USD per hour per instance; EBS gp3 0.096 USD per GB-month, so an 8 GiB root volume is about 0.001 USD per hour. Launch templates, Auto Scaling Groups and group metrics have no charge. Each instance that the scaling policy adds costs the same as the first two; an instance refresh runs up to twice the desired capacity for a few minutes. Whether CloudWatch bills the two alarms that AWS creates for the target tracking policy is to verify on the CloudWatch pricing page. The instances have no public IPv4 address, so they add no address charge. Package downloads by `dnf` leave through the NAT gateway (0.059 USD per GB processed) unless the AL2023 repositories are reached through the S3 gateway endpoint (to verify; the standard AMI ships the package `amazon-linux-repo-s3`).

## Accepted Checkov exceptions

None. `CKV_AWS_153` (tags on the group) passes because the group carries the project tags. `CKV_AWS_126` (detailed monitoring) applies to `aws_instance` only: `checkov -d modules/compute -c CKV_AWS_126` with Checkov 3.4.15 evaluates no resource (2026-12-22), so the launch template needs no skip for `monitoring { enabled = false }`. If a later Checkov version starts to evaluate launch templates, the skip reason is the cost of detailed monitoring above.

## Tests

```powershell
terraform init -backend=false
terraform test
```

The tests use `mock_provider "aws"` and need no AWS credentials. The mock gives the Region `ap-southeast-1`, an AMI with root device `/dev/xvda` and an 8 GiB snapshot, and a launch template ID in the AWS format, because the provider checks the ID that the group receives. `tests/compute.tftest.hcl` checks:

- the template name, AMI, instance type, instance profile, no key pair, EBS-optimized, basic monitoring and `update_default_version`;
- IMDSv2 required with a hop limit of 1;
- one network interface without a public IP address and with only the app security group, and no `vpc_security_group_ids`;
- one volume mapping on the root device of the AMI: gp3, encrypted, deleted with the instance, 8 GiB by default; another device name from the AMI; a precondition failure when the AMI snapshot is larger than the volume;
- `tag_specifications` for `instance` and `volume` with every tag passed in and the `Name` tag; the same tags on the group, not propagated;
- the decoded user data: bash, `set -euo pipefail`, LF only, `dnf install -y nodejs24 unzip`, the download of `s3://<bucket>/<key>` with the Region as the condition of an `until` loop (one download command only, `max_attempts=5`, the logged failure of each attempt, `sleep 10`, and `exit 1` after the last attempt), the unit file lines (`ExecStart`, `User=app`, `Restart=always`, port, version, `TimeoutStopSec=30`, sandbox options), `/opt/app/<version>` and the `current` symlink, `systemctl enable --now app`; and that bucket, key, version and port follow the inputs;
- the group: name, exactly the subnets and the target group passed in, ELB health check with a 300-second grace period, `min_size` and `max_size`, the template ID and its `latest_version` (not `$Latest`), the 7 group metrics;
- every output, read from the right resource;
- custom sizes, grace period and volume size;
- that one subnet, two equal subnets, `min_size` above `max_size`, `min_size` 0 or 1, a fractional `max_size`, an instance type without a size or in capital letters, a parameter name instead of an AMI ID, a grace period of 59 or 1801 seconds, port 80, a key with shell characters or without `.zip`, a version with a space or starting with `.`, a bucket name with `*`, a 4 GiB volume and a prefix with `_` are rejected;
- the scaling policy: type `TargetTrackingScaling`, one predefined metric `ALBRequestCountPerTarget`, `resource_label` = `<alb_arn_suffix>/<target_group_arn_suffix>`, `target_value` from the input, scale in allowed, no warmup of its own; other suffixes and 500 follow the inputs;
- the instance refresh: one block, `Rolling`, 100% and 200% (at most 100 apart), `skip_matching` not `true`, no extra triggers, warmup 240 seconds by default on the refresh and on the group, and both follow `instance_warmup_seconds`;
- that another `artifact_key` gives another boot script, the change that makes a new launch template version;
- that `max_size = 3` with `min_size = 2` fails the precondition and `6` with `3` passes; that a scaling target of 0 or 60.5, a full ARN instead of a suffix, swapped suffixes and a warmup of 29 or 901 seconds are rejected.

`tests/refresh_percentages.tftest.hcl` checks the refresh percentages: 100 and 200 by default; 0 and 100 accepted; a minimum of 110 or -10, a maximum of 210 or 90, and 90 with 200 (a gap of 110, precondition) rejected.

By reading `main.tf`: the group sets no `desired_capacity`, and the launch template sets no `key_name` (the test also checks `key_name == null`).
