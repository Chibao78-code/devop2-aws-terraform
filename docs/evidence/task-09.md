# Evidence: Task 9 - launch template and Auto Scaling Group

Mask the 12-digit account ID (for example `1234********`) before committing this file. Instance IDs, volume IDs, AMI IDs and the DNS name of the load balancer do not contain the account ID. The ARNs of the target group, the group and the instance profile do, and so do the `OwnerId` fields of `aws ec2 describe-instances` when the output is not filtered with `--query`.

## Local checks

Paste the Summary section of the last full run on this branch (no `-Skip*` switches). Run it again before you open the pull request.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
(paste the Summary section)
```

- [ ] The Summary has PASS lines for `terraform test (modules/compute)`, `terraform test (envs/dev)`, `checkov` and `node --test (app)`

## dev plan and apply

`envs/dev/backend.hcl` holds the name of the state bucket, as one line: `bucket = "<state bucket name>"`. Git ignores this file (`.gitignore`).

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform init -backend-config=backend.hcl
(paste the "Terraform has been successfully initialized!" line)

> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected numbers: see docs/learning/task-09.md)

> terraform apply tfplan
(paste the "Apply complete!" line)

> terraform output asg_name
> terraform output app_version
(paste both values)
```

The apply waits until the group has its minimum number of instances, so it can take several minutes.

## Target health

```text
> $tg = aws elbv2 describe-target-groups --region ap-southeast-1 --names devop2-dev-app --query "TargetGroups[0].TargetGroupArn" --output text
> aws elbv2 describe-target-health --region ap-southeast-1 --target-group-arn $tg --query "TargetHealthDescriptions[].[Target.Id,TargetHealth.State]" --output table
(paste the table)
```

- [ ] 2 targets, both `healthy`. A new instance first shows `initial` while it boots and the health checks run.

## Group and instances (console screenshots or CLI output)

EC2 console, **Auto Scaling groups**, `devop2-dev-app`:

- [ ] Desired 2, minimum 2, maximum 4
- [ ] **Instance management**: 2 instances InService and Healthy, one in `ap-southeast-1a` and one in `ap-southeast-1b`
- [ ] **Details**: health check type ELB, launch template `devop2-dev-app` at its latest version, subnets `devop2-dev-private-ap-southeast-1a` and `devop2-dev-private-ap-southeast-1b`
- [ ] **Integrations**: target group `devop2-dev-app`

```text
> aws ec2 describe-instances --region ap-southeast-1 --filters "Name=tag:aws:autoscaling:groupName,Values=devop2-dev-app" "Name=instance-state-name,Values=running" --query "Reservations[].Instances[].[InstanceId,Placement.AvailabilityZone,PublicIpAddress,MetadataOptions.HttpTokens,MetadataOptions.HttpPutResponseHopLimit]" --output table
(paste the table)
```

- [ ] Each instance: no public IPv4 address (the column is `None`), `HttpTokens` is `required`, hop limit 1
- [ ] Each instance: IAM role `devop2-dev-app`, only the app security group, no key pair
- [ ] Each instance and its root volume carry the tags `Project = devop2`, `Environment = dev`, `Owner`, `ManagedBy = terraform` and `Repository`

```text
> aws ec2 describe-volumes --region ap-southeast-1 --filters "Name=tag:Project,Values=devop2" "Name=status,Values=in-use" --query "Volumes[].[VolumeId,VolumeType,Encrypted,Size]" --output table
(paste the table)
```

- [ ] Every volume: type `gp3`, `Encrypted` is `True`

## Responses from both Availability Zones

```text
> $alb = terraform output -raw alb_dns_name
> curl.exe -s "http://$alb/"
(paste the JSON once)

> 1..10 | ForEach-Object { (curl.exe -s "http://$alb/" | ConvertFrom-Json).availabilityZone }
(paste the 10 lines)
```

- [ ] The 10 lines include both `ap-southeast-1a` and `ap-southeast-1b`. The load balancer always balances across zones, and its target groups use round robin by default (provider documentation of `aws_lb` and `aws_lb_target_group`, v6.75.0).
- [ ] The `version` in the JSON equals the `app_version` output

## Session Manager

Install the Session Manager plugin first ([AWS docs](https://docs.aws.amazon.com/systems-manager/latest/userguide/install-plugin-windows.html)). Take an instance ID from the table above.

```text
> aws ssm start-session --region ap-southeast-1 --target <instance-id>
systemctl status app --no-pager
systemctl show app -p User
node-24 --version
curl -s http://localhost:3000/health
sudo systemctl restart app
sudo journalctl -u app --no-pager -n 20
exit
(paste the output)
```

- [ ] The session opens without an SSH key and without port 22
- [ ] `app.service` is active (running), and `User=app`
- [ ] `node-24 --version` prints a 24.x version
- [ ] `/health` returns `{"status":"ok"}`
- [ ] The journal shows the shutdown line of the app, then a new startup line, after the restart

## Destroy at the end of the session

The instances, the load balancer and the NAT gateway are billed per hour (see "Cost note").

```text
> terraform destroy
(paste the "Destroy complete!" line)
```

- [ ] EC2 console, **Instances**: no instance with the tag `Project = devop2` in the Running state
- [ ] EC2 console, **Load balancers**: `devop2-dev-alb` is gone
- [ ] VPC console, **NAT gateways**: no NAT gateway in the Available state
- [ ] VPC console, **Elastic IPs**: no address with the tag `Project = devop2`

## Cost note

Source: `docs/cost-estimate.md`, section 1 (`ap-southeast-1`, on-demand, USD). Date checked: 2026-12-17.

| Item | Price (USD) |
|---|---|
| EC2 t3.micro, Linux, per hour | 0.0132 |
| EBS gp3 storage, per GB-month | 0.096 |
| Application Load Balancer, per hour | 0.0252 |
| Application Load Balancer, per LCU-hour | 0.008 |
| Public IPv4 address, in use, per hour | 0.005 |
| NAT gateway, per hour | 0.059 |
| NAT gateway, per GB processed | 0.059 |

dev with 2 instances and 8 GB root volumes: 0.0992 (NAT gateway, its address, load balancer, two load balancer addresses) + 2 x 0.0132 + 16 x 0.096 / 730 = about 0.128 USD per hour, plus LCU and NAT data charges.

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] The description contains `Closes #<issue>`
