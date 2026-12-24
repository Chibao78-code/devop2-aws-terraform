# Evidence: Task 10 - scaling, self-healing and zero-downtime deploys

Mask the 12-digit account ID (for example `1234********`) before committing this file. Instance IDs, the DNS name of the load balancer, the k6 summary and the `ResourceLabel` of the scaling policy do not contain the account ID. The ARNs of the group, the scaling policy and the target group do. Times in this file use one time zone; write it next to the first time.

## Local checks

Paste the Summary section of the last full run on this branch (no `-Skip*` switches). Run it again before you open the pull request.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
(paste the Summary section)
```

- [ ] The Summary has PASS lines for `terraform test (modules/compute)`, `terraform test (envs/dev)`, `checkov` and `node --test (app)`

## Quota check

An instance refresh with 200% maximum healthy can double the number of instances for a short time.

```text
> aws service-quotas get-service-quota --region ap-southeast-1 --service-code ec2 --quota-code L-1216C47A --query "Quota.Value"
(paste the value)
```

- [ ] The value is at least 16 vCPUs (up to 8 t3.micro instances; t3.micro vCPU count to verify). If it is lower, request an increase before the drills (Task 1).

## dev plan and apply

`envs/dev/backend.hcl` holds the name of the state bucket, as one line: `bucket = "<state bucket name>"`. Git ignores this file (`.gitignore`).

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform init -backend-config=backend.hcl
(paste the "Terraform has been successfully initialized!" line)

> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected numbers: see docs/learning/task-10.md)
(Those numbers are for the Task 10 branch. On the final code of main expect "Plan: 43 to add, 0 to change, 0 to destroy." while the dev state is empty (docs/evidence/task-16.md, "Resource counts"), or "No changes." when dev is already deployed.)

> terraform apply tfplan
(paste the "Apply complete!" line)
```

```text
> aws autoscaling describe-policies --region ap-southeast-1 --auto-scaling-group-name devop2-dev-app --query "ScalingPolicies[].[PolicyName,PolicyType,TargetTrackingConfiguration.PredefinedMetricSpecification.PredefinedMetricType,TargetTrackingConfiguration.TargetValue]" --output table
(paste the table)
```

- [ ] One policy: `TargetTrackingScaling`, `ALBRequestCountPerTarget`, target 60
- [ ] The target group shows 2 healthy targets before the drills start (`docs/evidence/task-09.md`, "Target health")

## Drill 1: instance failure

Follow `docs/runbook.md`, "Incident drills (Task 10)", drill 1. Times in this section are UTC, as in the runbook.

The drill has two methods. Both are valid, and they expect different numbers of failed requests. Use one of them, or run both one after the other: wait for 2 healthy targets again before the second, and fill in the block of each method you used.

| Method | What it simulates | Expected failed requests |
|---|---|---|
| A. CLI (Auto Scaling API) | A planned removal: the group deregisters the instance and waits for the deregistration delay (30 seconds) before it stops it | 0 or very few |
| B. EC2 console | A crash: the load balancer keeps sending requests until 2 health checks fail (about 20 seconds) | A few |

Every AWS CLI command in `docs/runbook.md`, "Incident drills (Task 10)", and in this file passes `--region ap-southeast-1`, so the commands work even when the `devop2` profile has no Region.

On the final code, the four CloudWatch alarms of Task 12 also watch dev (`envs/dev/main.tf:136`, module `monitoring`), and each one emails on ALARM and on OK. Their thresholds are the defaults in `modules/monitoring/variables.tf`, except the minimum of healthy targets, which is `asg_min_size` (2 in `envs/dev/terraform.tfvars`). `devop2-dev-low-healthy-hosts` fires when fewer than 2 targets are healthy in 2 periods of 60 seconds in a row. Drill 1 is expected to send its ALARM email and then its OK email, because one instance serves alone for a few minutes until the replacement is healthy. Drills 2 and 3 keep at least 2 healthy targets: the scale out, the scale in and the instance refresh (100% minimum healthy) add or remove instances next to healthy ones, so no ALARM email of that alarm is expected. A drill can also cross the threshold of `devop2-dev-elb-5xx` (5 or more load balancer 5XX answers in one 60-second period); whether one does is to verify. Write every alarm email in the timeline of the postmortem.

### Request loop and instance choice

Terminal 1, in `envs/dev`: one request per second with a UTC timestamp, logged to `envs/dev/build/` (ignored by Git). If you run both methods, stop the loop after the first one and use another log file name for the second, for example `drill1-console.log`.

```text
> $dns = terraform output -raw alb_dns_name
> $log = "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev\build\drill1.log"
> while ($true) { $c = curl.exe -s -o NUL -m 5 -w "%{http_code}" "http://$dns/"; "$((Get-Date).ToUniversalTime().ToString('HH:mm:ss')) $c" | Tee-Object -FilePath $log -Append; Start-Sleep -Seconds 1 }
```

Terminal 2: pick one instance ID.

```text
> aws autoscaling describe-auto-scaling-groups --region ap-southeast-1 --auto-scaling-group-names devop2-dev-app --query "AutoScalingGroups[0].Instances[].[InstanceId,AvailabilityZone,HealthStatus]" --output table
(paste the table)
```

Read-only commands to watch the targets during either method. `$tg` holds the account ID: do not paste it.

```text
> $tg = aws elbv2 describe-target-groups --region ap-southeast-1 --names devop2-dev-app --query "TargetGroups[0].TargetGroupArn" --output text
> aws elbv2 describe-target-health --region ap-southeast-1 --target-group-arn $tg --query "TargetHealthDescriptions[].[Target.Id,TargetHealth.State,TargetHealth.Reason]" --output table
(paste the table at the moment the target leaves, and again when 2 targets are healthy)
```

### Method A: CLI

- [ ] I used this method

Changes AWS; run it yourself. `--no-should-decrement-desired-capacity` keeps the desired capacity at 2, so the group launches a replacement ([AWS CLI reference](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/terminate-instance-in-auto-scaling-group.html)).

```text
> aws autoscaling terminate-instance-in-auto-scaling-group --region ap-southeast-1 --instance-id <instance-id> --no-should-decrement-desired-capacity
(paste the output)
```

| Event | Time (UTC) |
|---|---|
| Termination request sent (ID: `i-...`) | |
| Target `draining` | |
| Instance stopped (state `shutting-down` or `terminated`) | |
| The group starts a replacement (`Launching a new EC2 instance`) | |
| Replacement `healthy` in the target group | |

```text
> (Select-String -Path $log -Pattern " 200$" -NotMatch).Count
(paste the count)
```

- [ ] The target went `draining` before the instance stopped. The AWS documentation states this for scale-in events and does not name this API call, so record what you saw: yes / no
- [ ] Failed requests (lines other than 200): ___ (expected 0 or very few)

### Method B: EC2 console

- [ ] I used this method

Changes AWS; do it yourself. EC2 console, **Instances**, select the instance, **Instance state**, **Terminate (delete) instance**.

```text
(write the instance ID and the UTC time of the click)
```

| Event | Time (UTC) |
|---|---|
| **Terminate (delete) instance** clicked (ID: `i-...`) | |
| Target `unhealthy` or `draining` | |
| The group starts a replacement (`Launching a new EC2 instance`) | |
| Replacement `healthy` in the target group | |

```text
> (Select-String -Path $log -Pattern " 200$" -NotMatch).Count
(paste the count)
```

- [ ] Failed requests (lines other than 200): ___ (expected a few)

### Results for both methods

Stop the loop with Ctrl+C, then record the activity of the group:

```text
> aws autoscaling describe-scaling-activities --region ap-southeast-1 --auto-scaling-group-name devop2-dev-app --max-items 10 --query "Activities[].[StartTime,StatusCode,Description]" --output table
(paste the table)
```

```text
(paste the lines of the request log around the failure)
```

- [ ] The site kept answering during the drill: the failed requests of each method used are recorded above
- [ ] The group launched a replacement without any manual step
- [ ] The target group returned to 2 healthy targets
- [ ] The postmortem below names the method used

## Drill 2: scale out and in

Run the "scale" profile of `scripts/loadtest.js`. The names of the environment variables are in `docs/learning/task-10.md`.

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
> $alb = terraform -chdir=envs/dev output -raw alb_dns_name
> k6 run -e BASE_URL="http://$alb" .\scripts\loadtest.js
(paste the k6 summary: http_reqs, http_req_failed, http_req_duration)
```

During and after the run:

```text
> aws autoscaling describe-auto-scaling-groups --region ap-southeast-1 --auto-scaling-group-names devop2-dev-app --query "AutoScalingGroups[0].[DesiredCapacity,length(Instances)]" --output text
(paste the value at the peak and after the scale-in)
```

- [ ] The desired capacity rose above 2 during the run (peak: ___)
- [ ] The activity history shows instances launched by the scaling policy, then terminated after the run
- [ ] The desired capacity returned to 2. Target tracking scales in more gradually than it scales out, so this takes longer than the scale-out ([AWS docs](https://docs.aws.amazon.com/autoscaling/ec2/userguide/as-scaling-target-tracking.html)). Time from the end of the run to 2 instances: ___
- [ ] Screenshot of the CloudWatch metric `RequestCountPerTarget` for the target group during the run

## Drill 3: deploy under load

Make the harmless change in `app/` that `docs/learning/task-10.md` gives. Start the "deploy" profile in a second terminal, then plan and apply in `envs/dev`:

```text
> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected numbers: see docs/learning/task-10.md)
(On the final code of main the same drill numbers are expected: only module "compute" uses the outputs of module "release" (envs/dev/main.tf:118-120), so a change in app/ replaces the artifact object and changes the launch template and the group, and nothing else. Derived from the code, not measured.)

> terraform apply tfplan
(paste the "Apply complete!" line)
```

Follow the refresh until its status is `Successful`:

```text
> aws autoscaling describe-instance-refreshes --region ap-southeast-1 --auto-scaling-group-name devop2-dev-app --query "InstanceRefreshes[].[InstanceRefreshId,Status,PercentageComplete,Preferences.MinHealthyPercentage,Preferences.MaxHealthyPercentage]" --output table
(paste the table)
```

```text
(paste the k6 summary of the deploy run: http_reqs, http_req_failed and the threshold result)
```

- [ ] The instance refresh shows 100% minimum and 200% maximum healthy, and ends as `Successful`
- [ ] k6 reports `http_req_failed` of 0.00%, and the threshold passed
- [ ] After the refresh, 10 requests to `http://<alb_dns_name>/` all report the new `version`, equal to the `app_version` output
- [ ] The change in `app/` is reverted, so the branch matches Git again

## Postmortem: instance failure drill

Use the template in `docs/runbook.md`, "Incident drills (Task 10)". Blameless: describe what the system did, not who did what.

### Summary

### Impact

### Timeline

### Detection

### Root cause

### Resolution and recovery

### What went well

### What went wrong

### Action items

| Action | Owner | Due date |
|---|---|---|
| | | |

## Destroy at the end of the session

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform destroy
(paste the "Destroy complete!" line; compare the count with docs/evidence/task-16.md, "Resource counts")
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

dev costs about 0.128 USD per hour with 2 instances and about 0.156 USD per hour with 4 instances, plus LCU and NAT data charges. A drill session of 2 hours costs about 0.3 USD. Check the real cost of the session in Cost Explorer the next day.

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] The description contains `Closes #<issue>`
