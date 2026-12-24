# Evidence: Task 12 - monitoring, alerts and cost allocation tags

Mask the 12-digit account ID (for example `1234********`) before committing this file. Alarm names and the topic name do not contain the account ID. The ARNs of the topic, the subscription, the key and the alarms do, and so do the email bodies from AWS Notifications. Never paste the value of `TF_VAR_budget_email` or `TF_VAR_alert_email`, and cut the email address out of every screenshot. Times in this file use one time zone; write it next to the first time.

## Local checks

Paste the Summary section of the last full run on this branch (no `-Skip*` switches). Run it again before you open the pull request.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
(paste the Summary section)
```

- [ ] The Summary has PASS lines for `terraform test (bootstrap)`, `terraform test (modules/monitoring)`, `terraform test (envs/dev)`, `terraform test (envs/prod)` and `checkov`

## Bootstrap plan and apply

The emails are set for this terminal only and are never written to a file.

On the final code of `main`, the first deployment of `bootstrap/` (step 4 of the owner's checklist in `docs/evidence/task-16.md`) creates the key, the topic and the subscription of this task, together with every other bootstrap resource. That first run uses local state and moves it to S3 afterwards (`docs/runbook.md`, "Bootstrap and state migration (Task 2)"); paste its lines here. The commands below are those of a later run, after the state move.

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
> $env:TF_VAR_budget_email = "<your email>"
> $env:TF_VAR_alert_email = "<your email>"
> terraform init -backend-config=backend.hcl
(paste the "Terraform has been successfully initialized!" line)

> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected on the final code of main: "Plan: 43 to add, 0 to change, 0 to destroy." for the first deployment, the mock count in docs/evidence/task-16.md, "Resource counts"; "No changes." for a later run. docs/learning/task-12.md gives the numbers of the Task 12 branch.)

> terraform apply tfplan
(paste the "Apply complete!" line)
```

- [ ] KMS console, **Customer managed keys**: alias `alias/devop2-alerts`, key rotation enabled
- [ ] SNS console, **Topics**: `devop2-alerts`, encryption enabled with that key

## Email subscription

Choose the way before you click anything in the email from AWS Notifications (`docs/runbook.md`, "Confirm the email subscription"):

- the link: click **Confirm subscription** in the email; or
- safer, the AWS CLI: copy the link without opening it and confirm with `aws sns confirm-subscription` and `--authenticate-on-unsubscribe true`, as in the runbook, "Optional: confirm so that unsubscribing needs AWS credentials". Then only the topic owner and the subscription owner can unsubscribe the address, with AWS credentials, so a click on the unsubscribe link of an alarm email (by a person or a mail scanner) does not end the alerts.

Confirmed by (link or AWS CLI): ___

```text
> aws sns list-subscriptions --region ap-southeast-1 --query "Subscriptions[?Protocol=='email'].[Protocol,contains(SubscriptionArn, 'PendingConfirmation')]" --output table
(paste the table; the second column must be False)
```

With the AWS CLI way, also run these read-only commands. `$topic` and `$sub` hold the account ID: do not paste them.

```text
> $topic = aws sns list-topics --query "Topics[?ends_with(TopicArn, ':devop2-alerts')].TopicArn | [0]" --output text --region ap-southeast-1
> $sub = aws sns list-subscriptions-by-topic --topic-arn $topic --query "Subscriptions[?Protocol=='email'].SubscriptionArn | [0]" --output text --region ap-southeast-1
> aws sns get-subscription-attributes --subscription-arn $sub --query "Attributes.ConfirmationWasAuthenticated" --output text --region ap-southeast-1
(paste the output; expected with the AWS CLI way: true)
```

- [ ] The SNS console shows the subscription as Confirmed
- [ ] With the AWS CLI way: `ConfirmationWasAuthenticated` is `true`

## dev plan and apply

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform init -backend-config=backend.hcl
(paste the "Terraform has been successfully initialized!" line)

> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected on the final code of main: "Plan: 43 to add, 0 to change, 0 to destroy." while the dev state is empty, or "No changes." when dev already runs in this session. 43 is the mock count in docs/evidence/task-16.md, "Resource counts". docs/learning/task-12.md gives the numbers of the Task 12 branch.)

> terraform apply tfplan
(paste the "Apply complete!" line)
```

```text
> aws cloudwatch describe-alarms --region ap-southeast-1 --alarm-name-prefix devop2-dev- --query "MetricAlarms[].[AlarmName,MetricName,StateValue,length(AlarmActions),length(OKActions)]" --output table
(paste the table)
```

- [ ] Four alarms: `HealthyHostCount`, `HTTPCode_Target_5XX_Count`, `HTTPCode_ELB_5XX_Count`, `CPUUtilization`
- [ ] Each alarm has 1 ALARM action and 1 OK action, both on the topic `devop2-alerts` (check in the console, **Actions** tab)
- [ ] After the instances are healthy, every alarm is in the OK state

## OK emails after the deployment

Every deployment that creates the alarms sends up to four OK emails, one per alarm that leaves `INSUFFICIENT_DATA`: the two 5XX alarms within a few minutes, `devop2-dev-low-healthy-hosts` when the first instances pass the health check, and the CPU alarm after about 10 minutes. They report no incident. Record them here, so they are not mistaken for the emails of the drill. Tell them apart by the previous state in the email (`OldStateValue` in the notification): `INSUFFICIENT_DATA` after a deployment, `ALARM` at the end of an incident. Which line of the plain-text email shows the previous state is to verify on the first email.

A deployment that creates the alarms together with the first instances, as a plan from an empty dev state does, can also send one ALARM email of `devop2-dev-low-healthy-hosts`: the instances register in the target group while they still boot, so fewer than 2 targets are healthy for a few minutes. Its OK email then follows when the instances pass the health check, with the previous state `ALARM`. This pair belongs to the deployment, not to an incident (`modules/monitoring/README.md`, "Alarms"; `docs/runbook.md`, "Alert topic and alarms (Task 12)").

| Alarm | ALARM or OK | Time of the email | Previous state in the email |
|---|---|---|---|
| `devop2-dev-low-healthy-hosts` | ALARM, if one arrives | | |
| `devop2-dev-low-healthy-hosts` | OK | | |
| `devop2-dev-target-5xx` | OK | | |
| `devop2-dev-elb-5xx` | OK | | |
| `devop2-dev-cpu-high` | OK | | |

- [ ] Each OK row shows the previous state `INSUFFICIENT_DATA`, or says "not received". Exception: the OK row of `devop2-dev-low-healthy-hosts` shows `ALARM` when its ALARM row has an email
- [ ] State of `devop2-dev-low-healthy-hosts` after 15 minutes without requests to the load balancer (the `describe-alarms` command in "dev plan and apply"): ___. `OK` means that the load balancer publishes `HealthyHostCount` without traffic; `INSUFFICIENT_DATA` means that it does not, and the alarm then sends no email on an idle environment (to verify). If it is `INSUFFICIENT_DATA`, tell the tech lead before the drill below, which starts only when the alarm is `OK`

## Alarm drill: stop the app on one instance

Follow `docs/learning/task-12.md`, step 3, and `docs/runbook.md`, "Alarm drill: stop the app on one instance". Start only when `devop2-dev-low-healthy-hosts` is `OK` and the emails of the deployment (above) have arrived.

### 1. Suspend the replacement of unhealthy instances

This command changes AWS; run it yourself. While `ReplaceUnhealthy` is suspended, the group marks the drill instance unhealthy but does not replace it. Stopping the app on one instance then leaves 1 healthy target, below the minimum of 2 (`asg_min_size` in `envs/dev/terraform.tfvars`), so `devop2-dev-low-healthy-hosts` fires after 2 periods of 60 seconds and stays in ALARM until you start the app again.

```text
> aws autoscaling suspend-processes --auto-scaling-group-name devop2-dev-app --scaling-processes ReplaceUnhealthy --region ap-southeast-1
> aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names devop2-dev-app --query "AutoScalingGroups[0].SuspendedProcesses[].ProcessName" --output text --region ap-southeast-1
(paste the output. Expected: ReplaceUnhealthy)
```

### 2. Stop the app

Start the request loop of the learning note (step 3, item 2) in a second window. Then start a Session Manager session on one instance (EC2 console, **Connect**, **Session Manager**):

```text
$ sudo systemctl stop app
$ systemctl status app --no-pager
(paste the "Active:" line. Expected: inactive (dead))
```

If no ALARM email arrives within 5 minutes, paste the alarm **History** (screenshot) and this read-only output, with the account ID masked, and send both to the team before you try again:

```text
> aws autoscaling describe-scaling-activities --auto-scaling-group-name devop2-dev-app --region ap-southeast-1 --max-items 5
(paste only if no ALARM email arrived within 5 minutes)
```

### 3. Start the app again

After the ALARM email, in the same Session Manager session:

```text
$ sudo systemctl start app
$ systemctl status app --no-pager
(paste the "Active:" line. Expected: active (running))
```

### 4. Resume the replacement

Right after the OK email of the drill. This command changes AWS; run it yourself. Never leave the process suspended: a really failed instance would not be replaced.

```text
> aws autoscaling resume-processes --auto-scaling-group-name devop2-dev-app --scaling-processes ReplaceUnhealthy --region ap-southeast-1
> aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names devop2-dev-app --query "AutoScalingGroups[0].SuspendedProcesses[].ProcessName" --output text --region ap-southeast-1
(paste the output. Expected: nothing)
```

After the resume, the group may replace the drill instance, because it marked it unhealthy while the process was suspended. It terminates that instance before it launches the new one, so 1 target is healthy until the new instance has booted. A second ALARM email and its OK email of `devop2-dev-low-healthy-hosts` can follow while the group replaces the drill instance; record them in the table below. That is expected. Stop the request loop with Ctrl+C.

### Times

| Event | Time |
|---|---|
| `ReplaceUnhealthy` suspended | |
| `systemctl stop app` (instance ID: `i-...`) | |
| Target unhealthy in the target group | |
| ALARM email of `devop2-dev-low-healthy-hosts` received | |
| `systemctl start app` | |
| Target healthy again | |
| OK email of the drill received (previous state `ALARM`) | |
| `ReplaceUnhealthy` resumed | |
| Drill instance replaced after the resume, if it happened (new instance ID: `i-...`) | |
| Second ALARM email during the replacement, if any | |
| Second OK email after the replacement is healthy, if any | |

- [ ] Screenshot of the ALARM email, with the email address and the account ID cut out
- [ ] Screenshot of the OK email of the drill, showing the previous state `ALARM`, with the same cuts
- [ ] The alarm history in the CloudWatch console shows the change to ALARM, back to OK, and `Successfully executed action arn:aws:sns:...` (account ID masked)
- [ ] After the resume, the `describe-auto-scaling-groups` command prints nothing: no process is left suspended

## Cost allocation tags

About 24 hours after the first apply that used the tags, run in `bootstrap/` (pass `-var="activate_cost_allocation_tags=true"`; do not set it in `terraform.tfvars`, because `terraform test` reads that file and the check `checks` then fails). Or activate the tags in the Billing console and leave this block empty:

```text
> terraform plan -var="activate_cost_allocation_tags=true" -out=tfplan
(paste the "Plan:" line. Expected: 2 to add.)

> terraform apply tfplan
(paste the "Apply complete!" line)
```

- [ ] Billing console, **Cost allocation tags**: `Project` and `Environment` are Active
- [ ] Cost Explorer, **Group by** tag `Environment`: screenshot (it may show data only for days after the activation)

## ADR

- [ ] `docs/adr/0008-*.md` exists, with Status Accepted, the customer managed key decision and the alternatives

## Destroy at the end of the session

Destroy `envs/dev` only; `bootstrap/` stays, with the key and the topic.

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform destroy
(paste the "Destroy complete!" line)
```

- [ ] CloudWatch console: no alarm whose name starts with `devop2-dev-`
- [ ] EC2 console, **Load balancers**: `devop2-dev-alb` is gone
- [ ] VPC console, **NAT gateways**: no NAT gateway in the Available state
- [ ] SNS console: the topic `devop2-alerts` and its subscription still exist

## Cost note

Source: `docs/cost-estimate.md`, section 1 (`ap-southeast-1`, on-demand, USD), which names the source of each price: the AWS price list files, date checked 2026-12-17, and https://aws.amazon.com/kms/pricing/ for the KMS rows, date checked 2026-12-22.

| Item | Price (USD) |
|---|---|
| KMS customer managed key, per month | 1.00 |
| CloudWatch alarm, standard resolution, per alarm-month | 0.10 |
| SNS email notifications | to verify |
| Cost allocation tags | to verify |

The key costs 1 USD per month in its first year while `bootstrap/` keeps it; the automatic key rotation adds 1 USD per month at each of the first two rotations, so 2 USD in the second year and 3 USD from the third (`docs/cost-estimate.md`, sections 1 and 3). The four alarms cost 0.40 USD per month while an environment exists. `envs/dev` costs about 0.128 USD per hour while it runs (Task 9).

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] The description contains `Closes #<issue>`
