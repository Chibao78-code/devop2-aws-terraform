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

Follow `docs/runbook.md`, "Incident drills (Task 10)". In a second terminal, send one request per second and keep the output:

```text
> $alb = terraform output -raw alb_dns_name
> 1..300 | ForEach-Object { "{0:HH:mm:ss} {1}" -f (Get-Date), (curl.exe -s -o NUL -w "%{http_code}" "http://$alb/"); Start-Sleep -Seconds 1 }
(paste the lines around the failure)
```

Terminate one instance in the EC2 console (**Instance state**, **Terminate instance**), then record the activity of the group:

```text
> aws autoscaling describe-scaling-activities --region ap-southeast-1 --auto-scaling-group-name devop2-dev-app --max-items 5 --query "Activities[].[StartTime,StatusCode,Description]" --output table
(paste the table)
```

| Event | Time |
|---|---|
| Instance terminated (ID: `i-...`) | |
| Target marked unhealthy or draining | |
| The group starts a replacement | |
| Replacement healthy in the target group | |

- [ ] The site kept answering during the drill. Failed requests (status other than 200): ___
- [ ] The group launched a replacement without any manual step
- [ ] The target group returned to 2 healthy targets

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

dev costs about 0.128 USD per hour with 2 instances and about 0.156 USD per hour with 4 instances, plus LCU and NAT data charges. A drill session of 2 hours costs about 0.3 USD. Check the real cost of the session in Cost Explorer the next day.

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] The description contains `Closes #<issue>`
