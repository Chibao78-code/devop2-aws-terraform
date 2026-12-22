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

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
> $env:TF_VAR_budget_email = "<your email>"
> $env:TF_VAR_alert_email = "<your email>"
> terraform init -backend-config=backend.hcl
(paste the "Terraform has been successfully initialized!" line)

> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected numbers: see docs/learning/task-12.md)

> terraform apply tfplan
(paste the "Apply complete!" line)
```

- [ ] KMS console, **Customer managed keys**: alias `alias/devop2-alerts`, key rotation enabled
- [ ] SNS console, **Topics**: `devop2-alerts`, encryption enabled with that key

## Email subscription

Click **Confirm subscription** in the email from AWS Notifications.

```text
> aws sns list-subscriptions --region ap-southeast-1 --query "Subscriptions[?Protocol=='email'].[Protocol,contains(SubscriptionArn, 'PendingConfirmation')]" --output table
(paste the table; the second column must be False)
```

- [ ] The SNS console shows the subscription as Confirmed

## dev plan and apply

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform init -backend-config=backend.hcl
(paste the "Terraform has been successfully initialized!" line)

> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected numbers: see docs/learning/task-12.md)

> terraform apply tfplan
(paste the "Apply complete!" line)
```

```text
> aws cloudwatch describe-alarms --region ap-southeast-1 --alarm-name-prefix devop2-dev- --query "MetricAlarms[].[AlarmName,MetricName,StateValue,length(AlarmActions),length(OKActions)]" --output table
(paste the table)
```

- [ ] Four alarms: `UnHealthyHostCount`, `HTTPCode_Target_5XX_Count`, `HTTPCode_ELB_5XX_Count`, `CPUUtilization`
- [ ] Each alarm has 1 ALARM action and 1 OK action, both on the topic `devop2-alerts` (check in the console, **Actions** tab)
- [ ] After the instances are healthy, every alarm is in the OK state

## Alarm drill: stop the app on one instance

Start a Session Manager session on one instance (EC2 console, **Connect**, **Session Manager**), then:

```text
$ sudo systemctl stop app
$ systemctl status app --no-pager
(paste the "Active:" line)
```

| Event | Time |
|---|---|
| `systemctl stop app` (instance ID: `i-...`) | |
| Target unhealthy in the target group | |
| ALARM email received (`devop2-dev-unhealthy-hosts` or the name in the learning note) | |
| Target healthy again, or replacement healthy | |
| OK email received | |

- [ ] Screenshot of the ALARM email, with the email address and the account ID cut out
- [ ] Screenshot of the OK email, with the same cuts
- [ ] The alarm history in the CloudWatch console shows the change to ALARM and back to OK

## Cost allocation tags

About 24 hours after the first apply that used the tags, run in `bootstrap/` (the variable stays set in this terminal, or set it in `terraform.tfvars` as the learning note says):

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

Sources: `docs/cost-estimate.md`, section 1 (`ap-southeast-1`, on-demand, USD), date checked 2026-12-17; KMS from https://aws.amazon.com/kms/pricing/, date checked 2026-12-21.

| Item | Price (USD) |
|---|---|
| KMS customer managed key, per month | 1.00 |
| CloudWatch alarm, standard resolution, per alarm-month | 0.10 |
| SNS email notifications | to verify |
| Cost allocation tags | to verify |

The key costs 1 USD per month while `bootstrap/` keeps it. The four alarms cost 0.40 USD per month while an environment exists. `envs/dev` costs about 0.128 USD per hour while it runs (Task 9).

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] The description contains `Closes #<issue>`
