# Runbook

Operational procedures for this repository. A section marked "(Task NN)" is written when that task is done.

## Sign in to AWS from the command line

The project uses temporary credentials from `aws login` (AWS CLI 2.32.0 or later). No long-lived access keys are created.

```powershell
aws login --profile devop2        # opens the browser; sign in as devop2-admin
$env:AWS_PROFILE = "devop2"       # applies to the current terminal
aws sts get-caller-identity       # the Arn must end with user/devop2-admin, never root
```

The CLI refreshes the session for up to 12 hours. After that, run `aws login --profile devop2` again.

If Terraform reports that it cannot find valid credentials, export the session to environment variables for the current terminal, then run Terraform again:

```powershell
aws configure export-credentials --profile devop2 --format powershell | Invoke-Expression
```

## Troubleshooting: provider download fails

If `terraform init` or `tflint --init` stops with `wsarecv: An established connection was aborted by the software in your host machine`, force the Go HTTP client to use HTTP/1.1 for the current terminal and run the command again:

```powershell
$env:GODEBUG = "http2client=0"
```

On the development machine, HTTP/2 downloads of the 180 MB AWS provider were aborted mid-transfer, and HTTP/1.1 downloads completed. Antivirus HTTPS scanning is a common cause.

## Order of operations

1. `bootstrap/`: state bucket, artifacts bucket, budget, alert topic, CI roles. Applied by hand and rarely changed.
2. `envs/dev`
3. `envs/prod`

Tear down in reverse order: `prod`, then `dev`. Keep `bootstrap/`, which costs a few cents per month.

## Bootstrap and state migration (Task 2)

The state bucket cannot hold its own state before it exists, so the first apply of `bootstrap/` uses local state.

1. Sign in (see above). Check that `repository_url` in `bootstrap/terraform.tfvars` is the URL of this repository.
2. Set the alert emails for this terminal only. They are never written to a file:

   ```powershell
   $env:TF_VAR_budget_email = "you@example.com"
   $env:TF_VAR_alert_email = "you@example.com"
   ```

   `TF_VAR_alert_email` receives the CloudWatch alarm notifications (Task 12). It may be the same address as the budget email.

3. Apply with local state:

   ```powershell
   Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
   terraform init
   terraform plan -out=tfplan
   terraform apply tfplan
   terraform output -raw state_bucket_name
   ```

   The plan creates the budget `devop2-bootstrap-monthly-budget` (naming rule `devop2-<env>-<component>`). If the Budgets console also shows an older budget named `devop2-monthly-cost`, it was created from another machine and is not in this state; ask the tech lead before you remove it.

4. Create `bootstrap/backend.hcl` with the name printed in step 3 (see "Backend configuration file" below), then uncomment the `backend "s3"` block in `bootstrap/terraform.tf`. The block has no `bucket` line; the bucket name comes from `backend.hcl`.
5. Move the state into the bucket. Answer `yes` when Terraform asks to copy the existing state:

   ```powershell
   terraform init -migrate-state -backend-config=backend.hcl
   terraform state list
   aws s3 ls s3://<state-bucket-name>/bootstrap/
   ```

6. When `terraform state list` shows the resources and the bucket contains `bootstrap/terraform.tfstate`, delete the local copies `terraform.tfstate` and `terraform.tfstate.backup` in `bootstrap/`. They are ignored by Git, but they still contain the full state.
7. Create `envs/dev/backend.hcl` (and later `envs/prod/backend.hcl`) with the same bucket name. No `.tf` file changes.

## Backend configuration file (Task 2)

The `backend "s3"` blocks in `bootstrap/terraform.tf` and `envs/*/terraform.tf` set `key`, `region`, `use_lockfile` and `encrypt`, but not `bucket`. A backend block cannot read variables, and the bucket name differs between accounts, so it is passed at `terraform init` time instead. Terraform calls this a partial backend configuration.

Create a file named `backend.hcl` in each root folder that uses the S3 backend (`bootstrap/` after the migration, `envs/dev`, `envs/prod`). It has one line:

```hcl
bucket = "devop2-tfstate-a1b2c3"
```

Use the real name from `terraform output -raw state_bucket_name` in `bootstrap/`. To write the file from PowerShell:

```powershell
$bucket = terraform "-chdir=C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap" output -raw state_bucket_name
Set-Content -Path "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev\backend.hcl" -Value "bucket = `"$bucket`"" -Encoding ascii
```

Then initialize the root with that file:

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform init -backend-config=backend.hcl
```

- `backend.hcl` is listed in `.gitignore`, so it is never committed. The bucket name holds no account ID, but keeping it out of the code means every branch works for every account without an edit.
- Terraform stores the merged backend settings in `.terraform/`, so later `plan` and `apply` runs in the same folder need no extra flag. Run `init` with `-backend-config=backend.hcl` again after deleting `.terraform/` or on a new machine.
- CI passes the same value on the command line. The workflow reads the bucket name from the repository variable `TF_STATE_BUCKET` into an environment variable of the step, `TF_STATE_BUCKET: ${{ vars.TF_STATE_BUCKET }}` under `env:`, and the script uses only the shell variable: `terraform init -backend-config="bucket=${TF_STATE_BUCKET}"` (Task 13). A `${{ }}` expression is never written into the script itself, so a value with shell syntax in it stays one argument; see "CI plans for pull requests (Task 13)".
- `scripts/check.ps1` runs `terraform init -backend=false`, so it needs no `backend.hcl`.

## CI plans for pull requests (Task 13)

The job `plan` of `.github/workflows/ci.yml` plans dev and prod for every pull request from this repository and writes each plan to the job summary. It gets AWS credentials of the read-only role `devop2-ci-plan` through the OIDC token of the job (ADR 0005). It is skipped until both repository variables below exist.

Set the variables once, after `bootstrap/` is deployed. In GitHub: **Settings**, **Secrets and variables**, **Actions**, tab **Variables**, **New repository variable**:

| Name | Value |
|---|---|
| `TF_STATE_BUCKET` | `terraform output -raw state_bucket_name` in `bootstrap/` |
| `AWS_PLAN_ROLE_ARN` | `terraform output -raw ci_plan_role_arn` in `bootstrap/` |

Both are variables, not secrets: neither is a credential. The role ARN contains the account ID, so copy it straight from the terminal into the form, and never into a file. Both outputs of `bootstrap/` that hold an ARN are marked sensitive; `-raw` prints them anyway.

If the job fails:

- `Not authorized to perform sts:AssumeRoleWithWebIdentity`: the `sub` of the token matches neither subject of the trust policy. Compare the trust policy (IAM console, role `devop2-ci-plan`, **Trust relationships**) with `github_oidc_subject_prefix` in `bootstrap/terraform.tfvars`; the owner ID and repository ID change when the repository is renamed, transferred or created again.
- `Error acquiring the state lock` after 60 seconds: another run holds the lock of that environment, or a cancelled run left it. Wait for the other run, or remove a stale lock as described in "Verify state locking".
- `AccessDenied` during the plan: the read is not covered by `ReadOnlyAccess`. Note the action from the error and tell the tech lead; do not widen the role by hand, because the exclusive policy resources remove any policy that is not in the code.

## CD deployments (Task 14)

`.github/workflows/cd.yml` runs after every push to `main` (a merged pull request) and by hand (**Actions**, **CD**, **Run workflow**). Its three jobs and their roles are described in ADR 0006:

| Job | Role | GitHub environment | Runs when |
|---|---|---|---|
| `deploy-dev` | `devop2-ci-apply-dev` | `dev` | `DEV_AUTO_APPLY` is `true` |
| `plan-prod` | `devop2-ci-plan` (read-only) | none | after `deploy-dev` succeeded or was skipped, never after a failed `deploy-dev`; after a push it makes no plan while the prod state is empty, a manual run always plans |
| `deploy-prod` | `devop2-ci-apply-prod` | `prod` (Required reviewers) | `plan-prod` succeeded and found changes, also while `deploy-dev` is skipped; it then waits for a reviewer |

Every job is skipped until its repository variables exist, and on any branch other than `main`.

### One-time setup

After `bootstrap/` is deployed with the Task 14 roles:

1. **Settings**, **Environments**, **New environment** `dev`. Under **Deployment branches and tags**, choose **Selected branches and tags** and add the rule `main`. No reviewer.
2. **New environment** `prod`. Under **Required reviewers**, add yourself. Leave **Prevent self-review** unchecked, or nobody can approve, because you work alone. Add the deployment branch rule `main` as for `dev`.
3. **Settings**, **Secrets and variables**, **Actions**, tab **Variables**:

   | Name | Value |
   |---|---|
   | `AWS_APPLY_DEV_ROLE_ARN` | `terraform output -raw ci_apply_dev_role_arn` in `bootstrap/` |
   | `AWS_APPLY_PROD_ROLE_ARN` | `terraform output -raw ci_apply_prod_role_arn` in `bootstrap/` |
   | `DEV_AUTO_APPLY` | `false` until you start a session |

   `TF_STATE_BUCKET` and `AWS_PLAN_ROLE_ARN` exist since Task 13. Copy each ARN straight from the terminal into the form, never into a file.
4. Tab **Secrets**, **New repository secret** `PLAN_ENCRYPTION_KEY`: a random value, generated in PowerShell and copied to the clipboard without being shown or saved:

   ```powershell
   $bytes = New-Object byte[] 32
   $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
   $rng.GetBytes($bytes)
   $rng.Dispose()
   [Convert]::ToBase64String($bytes) | Set-Clipboard
   ```

   Paste it into the secret form, then clear the clipboard with `Set-Clipboard -Value " "`. GitHub never shows the value again. To change the key, create a new value the same way and save it over the old one; plans uploaded with the old key fail to decrypt, so run the workflow again.

### Turn dev deployments on and off

- Start of a session: set `DEV_AUTO_APPLY` to `true`. The next merge to `main` deploys dev.
- End of a session: set `DEV_AUTO_APPLY` to `false` first, then tear dev down as in the "End-of-session checklist". With the variable still `true`, the next merge rebuilds dev and it bills by the hour.

### Approve or reject a prod deployment

When `plan-prod` finds changes, the run page shows `deploy-prod` as **Waiting** with **Review deployments**.

1. Open the job summary of `plan-prod`: the `Plan:` line and the full plan, with the account ID masked. Read it as you would read a pull request.
2. **Review deployments**, check `prod`, then **Approve and deploy**, or **Reject**. Rejecting changes nothing in AWS. Approve within one day: the encrypted plan expires after one day, and a later approval fails at the download. Then run the workflow again for a new plan.
3. After the approval, the log of `deploy-prod` shows the download, the decryption, `terraform init` and the deployment of the saved `tfplan`, with no new plan. Its summary shows the `Apply complete!` line; the numbers must equal the `Plan:` line of `plan-prod`.

If several merges arrive while a deployment waits, approve only the newest run and reject the older ones: an older plan is stale once a newer one has been deployed. Whether the `plan-prod` of a newer run waits for an older `deploy-prod` that waits for review (both are in the concurrency group `cd-prod`), or replaces it, is to verify on the first case with two merges; note what GitHub does and correct this advice.

### Build prod for the first time, or again after a teardown

While the prod state is empty, a push to `main` makes `plan-prod` write "skipped: prod state is empty", and nothing waits for a review. To build prod: **Actions**, **CD**, **Run workflow**, branch `main`, **Run workflow**. The manual run has no inputs; starting it is the request to plan prod, even from an empty state. `plan-prod` then plans a full create of prod, and `deploy-prod` waits for your approval as above. Tear prod down by hand with "Tear down prod (Task 11)"; CI never destroys an environment.

### If a job fails

- `Not authorized to perform sts:AssumeRoleWithWebIdentity` in `deploy-dev` or `deploy-prod`: the job did not run in the GitHub environment of the same name, or the environment does not allow the branch. Check the environment name in the job and the deployment branch rule.
- `AccessDenied` for an `iam:` action during a deployment: the action is missing from the inline policy `manage-workload-roles` (ADR 0006). Note the action and tell the tech lead; the fix is a change in `bootstrap/`, never a wider policy by hand.
- `AccessDenied` with `explicit deny` on a bootstrap resource (the state or artifacts bucket settings, the alert key or topic, `/devop2/artifacts-bucket-name`, the budget, a `devop2-ci-*` role or the OIDC provider) or on an account setting (the S3 Block Public Access of the account, the cost allocation tags): the inline policy `protect-bootstrap` blocked it on purpose. An environment must not change bootstrap resources or account settings; move the change into `bootstrap/` and deploy it by hand.
- `plan-prod` and `deploy-prod` skipped after a red `deploy-dev`: intended. A change must work in dev before prod is planned. Fix dev, merge the fix, and the next run plans prod. The same happens when the concurrency group `cd-dev` cancels a `deploy-dev` that waits, because a newer run started: the older run shows `deploy-dev` **Cancelled** and skips `plan-prod` and `deploy-prod`. The newer run holds the later commit and plans prod itself. To plan prod for a run that was skipped this way, start the workflow by hand (**Actions**, **CD**, **Run workflow** on `main`).
- `Saved plan is stale` (or similar) in `deploy-prod`: the prod state changed after `plan-prod`. Run the workflow again to get a new plan, and review that one.
- `bad decrypt` in `deploy-prod`: `PLAN_ENCRYPTION_KEY` changed between the two jobs, or the artifact is damaged. Run the workflow again.
- `The repository secret PLAN_ENCRYPTION_KEY is not set` in `plan-prod`: create the secret (step 4 above).
- `Error acquiring the state lock`: another run or a local Terraform holds the lock; see "Verify state locking". A `deploy-dev` that starts during a drift run of dev can fail with "Error acquiring the state lock": the drift plan holds the lock for the whole plan, and `deploy-dev` waits only 60 seconds (`-lock-timeout=60s`). Run the CD workflow again (**Actions**, **CD**, **Run workflow** on `main`) after the drift run has ended.

## Verify state locking (Task 2)

1. Terminal 1, in `bootstrap/`: `terraform apply`. Leave it waiting at the "Enter a value" prompt; Terraform holds the lock while it waits.
2. Terminal 2, in `bootstrap/`: `terraform plan`. It fails with `Error acquiring the state lock` and shows the lock ID and who holds it.
3. The bucket now contains `bootstrap/terraform.tfstate.tflock`.
4. Answer `no` in terminal 1. Terraform releases the lock and deletes the `.tflock` object.

If a crashed run leaves a stale lock, confirm that no Terraform process is still running, then the person who owns the run removes it with `terraform force-unlock <LOCK_ID>`.

## End-of-session checklist

NAT gateways and load balancers are billed per hour, even when idle. At the end of every working session, destroy each environment you applied:

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform destroy
```

Check the Billing console the next day.

After the destroy, the EC2 console (**Load balancers**) shows no `devop2-<env>-alb`, **Instances** shows no running instance with the tag `Project = devop2` (Task 9), and the VPC console shows no NAT gateway in the Available state and no Elastic IP with the tag `Project = devop2`. A load balancer with deletion protection on (prod, Task 11) cannot be deleted; see "Tear down prod (Task 11)".

## Local quality checks

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
powershell -ExecutionPolicy Bypass -File .\scripts\check.ps1
```

Use `-SkipCheckov` or `-SkipTflint` for a faster run while iterating. Run the full script before opening a pull request.

## Connect to an app instance with Session Manager (Task 9)

The app instances have no public IP address, no SSH key and no inbound rule for SSH. The SSM Agent, preinstalled on Amazon Linux 2023 ([Systems Manager User Guide](https://docs.aws.amazon.com/systems-manager/latest/userguide/ami-preinstalled-agent.html)), opens an outbound HTTPS connection to Systems Manager through the NAT gateway, with the instance role (`AmazonSSMManagedInstanceCore`). A session rides on that connection, so no port is opened on the instance.

One-time setup on Windows: install the Session Manager plugin for the AWS CLI. The installer needs administrator rights ([install the plugin on Windows](https://docs.aws.amazon.com/systems-manager/latest/userguide/install-plugin-windows.html), checked 2026-12-22):

1. Download and run `https://s3.amazonaws.com/session-manager-downloads/plugin/latest/windows/SessionManagerPluginSetup.exe`. Leave the install location empty.
2. Open a new PowerShell window and run `session-manager-plugin`. It prints `The Session Manager plugin is installed successfully. Use the AWS CLI to start a session.` If the command is not found, add `C:\Program Files\Amazon\SessionManagerPlugin\bin\` to `PATH`.

Start a session (sign in first, see the top of this runbook):

```powershell
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names devop2-dev-app --query "AutoScalingGroups[0].Instances[].[InstanceId,AvailabilityZone,HealthStatus]" --output table
aws ssm start-session --target <instance-id> --region ap-southeast-1
```

Useful commands inside the session (the shell runs as `ssm-user`, which can use `sudo`):

| Command | Shows |
|---|---|
| `sudo systemctl status app --no-pager` | Whether the app service runs, and its command line |
| `sudo journalctl -t devop2-user-data --no-pager` | Each step of the boot script: install, download, unpack, service start, or `failed at line N` |
| `sudo journalctl -u app --no-pager` | App log lines (JSON): `started`, `stopped` |
| `curl -s http://localhost:3000/health` | `{"status":"ok"}` when the app answers |
| `sudo systemctl restart app` | A clean stop (`"event":"stopped"`) and a new start |

Type `exit` to end the session. If `start-session` reports that the target is not connected, the agent has not registered yet (wait a few minutes after launch), or the instance cannot reach Systems Manager over HTTPS 443 (check the NAT gateway route and the app security group egress rule).

A boot script that fails always fails the same way, so the group replaces instances again and again. Open a session on a new instance quickly and read `journalctl -t devop2-user-data`. A `403 Access Denied` on the download usually means a wrong key, because the role has no `s3:ListBucket` (`modules/app-iam/README.md`).

## Incident drills (Task 10)

Three drills prove that the site survives an instance failure, scales with the load and takes a deploy without a failed request. Run them in one session on `envs/dev`, after the deployment of Task 10 (`docs/learning/task-10.md`, step 1), and tear the environment down at the end. Plan about 2 hours. Every command below is read-only, except the ones marked **changes AWS**: run those yourself.

### Before the drills

```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
$dns = terraform output -raw alb_dns_name
$asg = terraform output -raw asg_name
k6 version
aws service-quotas get-service-quota --service-code ec2 --quota-code L-1216C47A --query "Quota.Value" --region ap-southeast-1
aws ec2 describe-instance-types --instance-types t3.micro --query "InstanceTypes[0].VCpuInfo.DefaultVCpus" --region ap-southeast-1
```

Every AWS CLI command in this section passes `--region ap-southeast-1`, so it works even when the `devop2` profile has no Region.

- The quota `L-1216C47A` (running On-Demand Standard instances, counted in vCPUs) must cover twice `max_size`: an instance refresh may run 200% of the desired capacity. dev: up to 8 instances of t3.micro, so 8 times the vCPU count of the second command. Below that, ask for an increase first (Task 01) and skip drill 3 until it is granted.
- Both targets of the target group are `healthy` (`docs/learning/task-09.md`, step 2).

Useful read-only commands during every drill:

```powershell
# Instances of the group, their zone, lifecycle state and health
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names $asg --query "AutoScalingGroups[0].{Desired:DesiredCapacity,Min:MinSize,Max:MaxSize,Instances:Instances[].[InstanceId,AvailabilityZone,LifecycleState,HealthStatus]}" --output json --region ap-southeast-1
# What the group did and why (newest first)
aws autoscaling describe-scaling-activities --auto-scaling-group-name $asg --max-items 10 --query "Activities[].[StartTime,StatusCode,Description]" --output table --region ap-southeast-1
# Health of the targets in the load balancer
$tg = aws elbv2 describe-target-groups --names devop2-dev-app --query "TargetGroups[0].TargetGroupArn" --output text --region ap-southeast-1
aws elbv2 describe-target-health --target-group-arn $tg --query "TargetHealthDescriptions[].[Target.Id,TargetHealth.State,TargetHealth.Reason]" --output table --region ap-southeast-1
```

`$tg` holds the account ID: do not paste it.

### Drill 1: an instance fails

Goal: the site keeps answering from the other instance, and the group replaces the lost one by itself.

1. Terminal 1, one request per second with a timestamp. The log goes to `envs/dev/build/`, which Git ignores:

   ```powershell
   $log = "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev\build\drill1.log"
   while ($true) { $c = curl.exe -s -o NUL -m 5 -w "%{http_code}" "http://$dns/"; "$((Get-Date).ToUniversalTime().ToString('HH:mm:ss')) $c" | Tee-Object -FilePath $log -Append; Start-Sleep -Seconds 1 }
   ```

2. Terminal 2: pick one instance ID from the first command above and write down the UTC time. Then inject the fault with one of two methods. Both are valid drills; record which one you used, because they test different paths and have different expected results (see "Expected").

   - **Method A, AWS CLI** (**changes AWS**):

     ```powershell
     aws autoscaling terminate-instance-in-auto-scaling-group --instance-id <instance-id> --no-should-decrement-desired-capacity --region ap-southeast-1
     ```

     `--no-should-decrement-desired-capacity` keeps the desired capacity at 2, so the group launches a replacement ([AWS CLI reference](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/terminate-instance-in-auto-scaling-group.html), read 2026-12-22). This is a planned removal through the Auto Scaling API.

   - **Method B, EC2 console** (**changes AWS**): **Instances**, select the instance, **Instance state**, **Terminate (delete) instance**. The group sees the instance go away and launches a replacement with the same desired capacity. This is a crash from the point of view of the group and the load balancer.

3. Watch with the read-only commands. Record, in UTC: the termination request; the target `draining`; the activity `Launching a new EC2 instance`; the new target `initial`, then `healthy`; 2 healthy targets again.
4. Stop the loop with Ctrl+C. Count the lines that are not `200`:

   ```powershell
   (Select-String -Path $log -Pattern " 200$" -NotMatch).Count
   ```

Expected with method A: 0 or very few failed requests. Through the Auto Scaling API the group deregisters the instance first and waits for the deregistration delay (30 seconds) before it stops it ([instance lifecycle](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-lifecycle.html); the page states this for scale-in, so record in the evidence whether the target went `draining` before the instance stopped), so requests move to the other instance.

Expected with method B: a few failed requests are possible. The load balancer keeps sending requests to the instance until 2 health checks fail (about 20 seconds with the settings of `modules/alb`). Record the number either way.

With both methods, for about 5 minutes one instance serves everything, then the replacement becomes healthy in the same zone as the lost one.

Write the postmortem of this drill with the template below.

### Drill 2: scale out and in

Goal: the target tracking policy raises the desired capacity above 2 under load, and lowers it back to 2 after the load.

1. Terminal 1:

   ```powershell
   Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
   k6 run -e BASE_URL=http://$dns -e PROFILE=scale scripts/loadtest.js
   ```

   The profile ramps up to 5 requests per second (300 per minute) in 1 minute, holds it for 12 minutes and ramps down in 1 minute. With 2 instances that is 150 requests per instance per minute, above the target of 60, so the policy asks for about 5 instances and gets the maximum of 4.

2. Terminal 2, every few minutes: the read-only commands above, and the policy with its alarms:

   ```powershell
   aws autoscaling describe-policies --auto-scaling-group-name $asg --query "ScalingPolicies[].[PolicyName,PolicyType,TargetTrackingConfiguration.TargetValue,Alarms[].AlarmName]" --output json --region ap-southeast-1
   aws cloudwatch describe-alarms --alarm-name-prefix "TargetTracking-$asg" --query "MetricAlarms[].[AlarmName,StateValue]" --output table --region ap-southeast-1
   ```

   The CloudWatch console shows the metric: **Metrics**, `ApplicationELB`, **Per AppELB, per TG Metrics**, `RequestCountPerTarget` for `devop2-dev-app`, statistic Sum, period 1 minute.

3. After k6 ends, keep watching. Scale in is slower than scale out ([target tracking](https://docs.aws.amazon.com/autoscaling/ec2/userguide/as-scaling-target-tracking.html)); the exact delay is to verify, count about 15 minutes.

Expected: the activity history shows launches that raise the capacity (for example from 2 to 4) during the run, and terminations back to 2 after it; the k6 summary shows `http_req_failed` below 1%. The prefix `TargetTracking-<group name>` of the alarms that AWS creates is to verify; if the second command prints nothing, take the names from the first.

### Drill 3: deploy under load

Goal: k6 counts 0 failed requests while the instance refresh replaces every instance, and every instance then runs the new version.

1. Make a harmless change in `app/`: in `app/package.json`, add ` Drill 3.` at the end of the `description` value. Any change to a file outside `app/test/` gives a new version.
2. Terminal 2, in `envs/dev`:

   ```powershell
   terraform plan -out=tfplan
   ```

   Expected: `Plan: 1 to add, 2 to change, 1 to destroy.` A new release object (`module.release.aws_s3_object.app`, new key, created before the old one is removed), new user data in the launch template, and a new template version in the group (to verify on the first run). Stop if anything else changes.

3. Terminal 1, from the repository root:

   ```powershell
   k6 run -e BASE_URL=http://$dns -e PROFILE=deploy -e DURATION=20m scripts/loadtest.js
   ```

4. Terminal 2, once k6 runs, **changes AWS**:

   ```powershell
   terraform apply tfplan
   ```

   Terraform does not wait for the refresh. Follow it until `Status` is `Successful`:

   ```powershell
   aws autoscaling describe-instance-refreshes --auto-scaling-group-name $asg --max-records 1 --query "InstanceRefreshes[0].[Status,StatusReason,PercentageComplete,InstancesToUpdate]" --output table --region ap-southeast-1
   ```

   ([AWS CLI reference](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/describe-instance-refreshes.html), read 2026-12-22.) Expected sequence: 2 new instances launch (4 in total), they become healthy targets, the refresh waits the warmup (240 seconds), then the 2 old targets go `draining` and the old instances terminate.

5. When the refresh is `Successful`, stop k6 with Ctrl+C if it still runs, or let it finish. Then:

   ```powershell
   1..10 | ForEach-Object { curl.exe -s "http://$dns/"; "" }
   terraform output app_version
   ```

Expected: the k6 summary shows `http_req_failed` at `0.00%`, both thresholds with a check mark, and exit code 0 (`$LASTEXITCODE`); every response shows the new `version`, equal to `terraform output app_version`.

If k6 reports failed requests, record when they happened compared with the refresh steps. The usual causes are a warmup shorter than the boot (new instances still `initial` when the old ones drain) and a missing graceful shutdown.

6. Undo the change: `git restore app/package.json`. The next deployment returns to the old version, through another instance refresh.

### Postmortem template

Blameless: describe what the system and the process did, not who made a mistake. Times in UTC.

```markdown
## Postmortem: <title>

- **Date:** YYYY-MM-DD
- **Author:** <name>
- **Status:** draft | final

### Summary
Two or three sentences: what happened, how long, what the users saw.

### Impact
- Duration: HH:MM:SS to HH:MM:SS UTC (N minutes)
- Failed requests: N of M (x.xx%), from <k6 summary or loop log>
- Capacity: N of 2 instances healthy during N minutes

### Timeline (UTC)
| Time | Event |
|---|---|
| HH:MM:SS | Fault injected / first symptom |
| HH:MM:SS | Detected by <who or what> |
| HH:MM:SS | Replacement launched |
| HH:MM:SS | Service fully recovered |

### Detection
How the failure became visible (health check, k6, alarm in Task 12) and how long it took.

### Root cause
For a drill: the injected fault. For a real incident: the cause, found by asking why until a fixable cause appears.

### Resolution and recovery
What restored the service, by itself or by hand.

### What went well
### What went wrong
### Action items
| Action | Owner | Due date |
|---|---|---|
| | | |
```

Save the postmortem of drill 1 in `docs/evidence/task-10.md`.

## Tear down prod (Task 11)

prod sets `alb_deletion_protection = true` in `envs/prod/terraform.tfvars`. AWS refuses to delete a load balancer while deletion protection is on, so a plain teardown of prod removes the other resources it can and then fails on `devop2-prod-alb`, which leaves a half-deleted environment that still bills for the load balancer. Turn the protection off first, through Terraform, then tear down.

`-var="alb_deletion_protection=false"` overrides the value in `terraform.tfvars` for that one command only: a `-var` on the command line comes after `terraform.tfvars` in the order in which Terraform reads variable values, and the last value wins ([Terraform, variable definition precedence](https://developer.hashicorp.com/terraform/language/values/variables#variable-definition-precedence)). No file changes, and the next deployment of prod turns protection on again.

1. Sign in (see the top of this runbook), then initialize prod with its backend file (`envs/prod/backend.hcl`, see "Backend configuration file"):

   ```powershell
   $env:AWS_PROFILE = "devop2"
   Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\prod"
   terraform init -backend-config=backend.hcl
   ```

2. Plan the change that turns deletion protection off, then run the saved plan (**changes AWS**):

   ```powershell
   terraform plan -var="alb_deletion_protection=false" -out=tfplan
   terraform apply tfplan
   ```

   Expected plan: `Plan: 0 to add, 1 to change, 0 to destroy.`, one in-place update of `module.alb.aws_lb.this` with `enable_deletion_protection = true -> false`. Stop if anything else changes. A newer Amazon Linux AMI since the deployment, for example, also changes the launch template and starts an instance refresh; tear down right after the evidence is saved to avoid that.

3. Check that the protection is off: EC2 console, **Load balancers**, `devop2-prod-alb`, tab **Attributes**, "Deletion protection" is off. Or, read-only:

   ```powershell
   $lb = aws elbv2 describe-load-balancers --names devop2-prod-alb --query "LoadBalancers[0].LoadBalancerArn" --output text --region ap-southeast-1
   aws elbv2 describe-load-balancer-attributes --load-balancer-arn $lb --query "Attributes[?Key=='deletion_protection.enabled'].Value" --output text --region ap-southeast-1
   ```

   Expected: `false`. `$lb` holds the account ID: do not paste it.

4. Tear prod down with the same override, so that the configuration matches what AWS has now (**changes AWS**):

   ```powershell
   terraform destroy -var="alb_deletion_protection=false"
   ```

   A destroy plan only deletes, so it would not turn the protection back on even without the override; the override keeps the configuration equal to what AWS has now, so the plan shows no difference on the load balancer before it deletes it. Expected: `Plan: 0 to add, 0 to change, 45 to destroy.` and, after `yes`, `Destroy complete! Resources: 45 destroyed.` (45 is the number of resources of a full prod deployment since Task 12: the 41 of Task 11 plus the 4 CloudWatch alarms).

5. Check that nothing of prod is left. Every command is read-only and must print nothing, except the first one, which must fail with `LoadBalancerNotFound`:

   ```powershell
   aws elbv2 describe-load-balancers --names devop2-prod-alb --region ap-southeast-1
   aws ec2 describe-nat-gateways --filter "Name=tag:Environment,Values=prod" "Name=state,Values=pending,available,deleting" --query "NatGateways[].[NatGatewayId,State]" --output text --region ap-southeast-1
   aws ec2 describe-addresses --filters "Name=tag:Environment,Values=prod" --query "Addresses[].[AllocationId,PublicIp]" --output text --region ap-southeast-1
   aws ec2 describe-instances --filters "Name=tag:Environment,Values=prod" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query "Reservations[].Instances[].InstanceId" --output text --region ap-southeast-1
   ```

   A deleted NAT gateway stays visible in the `deleted` state for a while; the state filter leaves it out. Or check in the consoles: **Load balancers** (EC2) shows no `devop2-prod-alb`; **NAT gateways** and **Elastic IPs** (VPC) show none with `Environment = prod` except NAT gateways in the `Deleted` state; **Instances** (EC2) shows none running with `Environment = prod`.

`terraform.tfvars` keeps `alb_deletion_protection = true`, so the next deployment of prod turns the protection on again.

## Alert topic and alarms (Task 12)

`bootstrap/` holds the SNS topic `devop2-alerts`, its KMS key `alias/devop2-alerts` and the email subscription; each environment adds four CloudWatch alarms, `devop2-<env>-unhealthy-hosts`, `-target-5xx`, `-elb-5xx` and `-cpu-high` (`modules/monitoring/README.md` says what each one means). Every alarm emails on ALARM and on OK. The environment plans read the topic by name, so they fail with a "not found" error until `bootstrap/` has created it.

### Confirm the email subscription

After the first deployment of `bootstrap/` with `TF_VAR_alert_email` set, AWS Notifications sends an email with the subject "AWS Notification - Subscription Confirmation". Click **Confirm subscription**. Terraform cannot do it. Check, read-only:

```powershell
aws sns list-subscriptions --region ap-southeast-1 --query "Subscriptions[?Protocol=='email'].[Protocol,contains(SubscriptionArn, 'PendingConfirmation')]" --output table
```

The second column must be `False`. While it is `True`, no alarm email arrives. After a change of `TF_VAR_alert_email`, the new address must confirm again (whether the plan replaces the subscription or updates it in place: to verify in the plan).

### Check the alarms of an environment

```powershell
aws cloudwatch describe-alarms --region ap-southeast-1 --alarm-name-prefix devop2-dev- --query "MetricAlarms[].[AlarmName,MetricName,StateValue,length(AlarmActions),length(OKActions)]" --output table
```

Four rows, each with 1 ALARM action and 1 OK action. After the instances are healthy every alarm is `OK`. Before any traffic, `INSUFFICIENT_DATA` is normal for the CPU alarm during its first 10 minutes. The CloudWatch console, alarm, tab **History**, shows `Successfully executed action arn:aws:sns:...` after a state change; an error there that mentions the encryption key means the key policy does not allow CloudWatch (ADR 0008).

Every deployment that creates the alarms sends up to four OK emails, one per alarm that leaves `INSUFFICIENT_DATA`: OK actions run on a change into OK from any other state ([PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html), `OKActions`). They report no incident. An OK email that ends an incident follows an ALARM email of the same alarm, and its previous state (`OldStateValue` in the notification) is `ALARM`, not `INSUFFICIENT_DATA`.

### Alarm drill: stop the app on one instance

Run it on `envs/dev` only when `devop2-dev-unhealthy-hosts` is `OK` and the OK emails of the deployment have arrived. The steps with explanations are in `docs/learning/task-12.md`, step 3.

The group uses the ELB health check and replaces a failed instance. A deregistered target no longer counts in `UnHealthyHostCount` ([ALB metrics](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-cloudwatch-metrics.html)), so if the group removes the instance before the alarm has seen two unhealthy periods of 60 seconds, the alarm may never fire. Suspend the `ReplaceUnhealthy` process for the drill: the group still marks the instance unhealthy but does not replace it ([how suspended processes affect other processes](https://docs.aws.amazon.com/autoscaling/ec2/userguide/understand-how-suspending-processes-affects-other-processes.html)).

1. **changes AWS**: suspend the replacement, then check (read-only) that the second command prints `ReplaceUnhealthy`:

   ```powershell
   aws autoscaling suspend-processes --auto-scaling-group-name devop2-dev-app --scaling-processes ReplaceUnhealthy --region ap-southeast-1
   aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names devop2-dev-app --query "AutoScalingGroups[0].SuspendedProcesses[].ProcessName" --output text --region ap-southeast-1
   ```

2. In a Session Manager session on one instance: `sudo systemctl stop app`. Expected: the target turns `unhealthy` after about 20 seconds, and the ALARM email of `devop2-dev-unhealthy-hosts` arrives after 2 to 3 minutes. If none arrives within 5 minutes, record the alarm **History** and `aws autoscaling describe-scaling-activities --auto-scaling-group-name devop2-dev-app --region ap-southeast-1 --max-items 5`.
3. After the ALARM email: `sudo systemctl start app` in the same session. Expected: the target turns `healthy` after about 20 seconds, and the OK email of the same alarm arrives 1 to 2 minutes later.
4. **changes AWS**: resume the replacement right after the OK email. The `describe-auto-scaling-groups` command of step 1 then prints nothing:

   ```powershell
   aws autoscaling resume-processes --auto-scaling-group-name devop2-dev-app --scaling-processes ReplaceUnhealthy --region ap-southeast-1
   ```

   The group may now replace the drill instance, because it marked the instance unhealthy while the process was suspended. That is expected and sends no new ALARM email. Never leave the process suspended: a really failed instance would not be replaced.

Flags from the AWS CLI reference ([suspend-processes](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/suspend-processes.html), [resume-processes](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/resume-processes.html)), read 2026-12-22.

### Activate the cost allocation tags

AWS lists a user-defined tag for activation only after it has seen the tag on a resource, up to 24 hours after the first deployment that uses it. Then, in `bootstrap/` (**changes AWS**):

```powershell
terraform plan -var="activate_cost_allocation_tags=true" -out=tfplan
terraform apply tfplan
```

Expected plan: `Plan: 2 to add, 0 to change, 0 to destroy.` (`aws_ce_cost_allocation_tag.this["Environment"]` and `["Project"]`). If AWS does not list a tag yet, the deployment fails (exact error to verify); wait and try again. The Billing console, **Cost allocation tags**, then shows both as Active. Pass the same `-var` in every later plan of `bootstrap/`, or set `activate_cost_allocation_tags = true` in `bootstrap/terraform.tfvars`; without it the next plan removes the two resources (whether AWS then sets the tags back to Inactive: to verify).

The console way is equal: Billing console, **Cost allocation tags**, **User-defined cost allocation tags**, select `Project` and `Environment`, **Activate**. Pick one way. With the console way, leave `activate_cost_allocation_tags` at `false`, so Terraform does not manage the tags.

### Remove the key

The key costs 1 USD per month while it exists (ADR 0008). To remove it, remove the alert resources from `bootstrap/main.tf` and deploy the change, or use the KMS console: **Customer managed keys**, `alias/devop2-alerts`, **Key actions**, **Schedule key deletion**, 7 days. The key cannot be used while it waits, so alarm emails stop. **Cancel key deletion** during the 7 days restores it.

## Handling drift (Task 15)

Drift is a difference between the code on `main` and the resources in AWS. `.github/workflows/drift.yml` (**Actions**, **Drift detection**) looks for it every day at 01:17 UTC and when you start it by hand. For dev and prod it runs `terraform plan -detailed-exitcode` with the read-only role `devop2-ci-plan` (ADR 0009). It changes nothing in AWS.

| Result of a job | Job | Job summary | Issue |
|---|---|---|---|
| The state is empty (environment torn down) | green | `skipped: <env> has no state (state is empty) ...` | none |
| Plan exit code 0: no changes | green | `No drift: the resources match the code on main.` | unchanged; an open issue stays open |
| Plan exit code 2: changes | green | the `Plan:` line and the issue number or link | opens `Drift detected: <env>`, or adds a comment when that issue is open |
| Plan exit code 1: an error | red | none; read the log of the step `terraform plan` | none |

The job stays green on drift: the issue is the alert, and a red run always means that the check itself failed.

The workflow needs the repository variables `TF_STATE_BUCKET` and `AWS_PLAN_ROLE_ARN` (see "CI plans for pull requests (Task 13)"); it is skipped until both exist. GitHub runs it only from `main`: a schedule runs on the latest commit of the default branch, and **Run workflow** appears only when the workflow file is on the default branch ([GitHub docs, events that trigger workflows](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows), `schedule` and `workflow_dispatch`, read 2026-12-22). A schedule may start late when GitHub is busy. GitHub names the start of every hour as a high-load time, when scheduled runs can be delayed and, under enough load, some queued jobs are dropped; that is why the cron runs at minute 17, not at minute 0 ([GitHub docs, events that trigger workflows](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows), `schedule`, read 2026-12-22). A dropped run shows no failure and sends no message: it is missing from the list of runs on **Actions**, **Drift detection**, and that day has no check. If a day has no scheduled run, start one by hand. In a public repository GitHub disables a scheduled workflow after 60 days without repository activity; re-enable it on the workflow page (**Actions**, **Drift detection**, **Enable workflow**).

Notifications of a scheduled workflow go to the user who created the workflow; after another user changes the cron syntax, to that user; after the workflow is disabled and enabled again, to the user who enabled it ([GitHub docs, notifications for workflow runs](https://docs.github.com/en/actions/concepts/workflows-and-actions/notifications-for-workflow-runs), read 2026-12-22). They report the result of the run. A run that finds drift stays green, so drift itself sends no failure email; only a broken check, a red run, does. The alert for drift is the new issue `Drift detected: <env>`, which reaches you only through the **Watch** setting of the repository and your GitHub notification settings: check them once, so that a new issue sends you a web or email notification.

To run it by hand: **Actions**, **Drift detection**, **Run workflow**, branch `main`, **Run workflow**. The run has two jobs, `drift (dev)` and `drift (prod)`.

### 1. Read the issue

The issue `Drift detected: <env>` holds a link to the run, the time in UTC, the `Plan:` line and the plan, folded under **Plan of envs/<env>**, with the account ID masked. A plan longer than 60000 bytes is cut; the full plan is in the log of the run. Each later run that still finds drift adds a comment with a new plan, so the newest comment shows the current difference.

In the plan, find:

- the resource address, for example `module.network.aws_vpc.this`;
- the action: `~` update in place, `-/+` replace, `+` create, `-` delete;
- the attribute and its two values. The value on the left is the one in AWS now; the value on the right is the one in the code. For example, after someone changes the tag `Owner` of the dev VPC in the console, the plan shows `module.network.aws_vpc.this` with `~` and a line like `~ "Owner" = "someone-else" -> "<owner from terraform.tfvars>"`. That tag comes from `default_tags` of the provider, so the line appears under `tags_all`, and possibly also under `tags`; which of the two is to verify on the first drill.

### 2. Find who made the change

CloudTrail **Event history** records the management events of the last 90 days in each Region at no charge ([CloudTrail User Guide, event history](https://docs.aws.amazon.com/awscloudtrail/latest/userguide/view-cloudtrail-events.html), read 2026-12-22). It holds one Region per search: use `ap-southeast-1`.

- Console: **CloudTrail**, **Event history**, **Lookup attributes** = **Resource name** with the resource ID from the plan (for example `vpc-0abc...`), or **Event name** with the API call. Open the event: **User name**, **Event time**, **Source IP address**, and the request in the event record.
- AWS CLI (read-only). One lookup attribute per command:

  ```powershell
  aws cloudtrail lookup-events --region ap-southeast-1 --lookup-attributes AttributeKey=ResourceName,AttributeValue=<resource ID from the plan> --max-items 10 --query "Events[].[EventTime,EventName,Username]" --output table
  aws cloudtrail lookup-events --region ap-southeast-1 --lookup-attributes AttributeKey=EventName,AttributeValue=CreateTags --max-items 10 --query "Events[].[EventTime,EventName,Username]" --output table
  ```

  The lookup attribute keys `ResourceName`, `EventName`, `Username` and the others, and the option `--max-items`, are listed in the [AWS CLI reference of `lookup-events`](https://docs.aws.amazon.com/cli/latest/reference/cloudtrail/lookup-events.html) (read 2026-12-22).

The event name is the name of the API call. Examples: a changed or added EC2 tag is `CreateTags`, a removed one `DeleteTags`; a security group rule added or changed in the console `AuthorizeSecurityGroupIngress` or `ModifySecurityGroupRules`; a load balancer attribute `ModifyLoadBalancerAttributes`; an Auto Scaling group setting `UpdateAutoScalingGroup`. How long an event takes to appear in Event history is to verify on the first drill. The event record holds the account ID in `userIdentity`, `recipientAccountId` and the ARNs: mask it before you paste it anywhere.

### 3. Tell a console change from code that is not deployed

The workflow runs a normal plan, so it also reports code on `main` that never reached AWS. Such a difference has no matching CloudTrail event by a person. Typical cases:

- a merge to `main` while `DEV_AUTO_APPLY` was `false`, so `deploy-dev` was skipped;
- a prod deployment that is still waiting for review, was rejected, or expired after one day (see "CD deployments (Task 14)");
- a newer Amazon Linux 2023 AMI. The roots read the AMI ID from the public SSM parameter at every plan, so a new release shows as a new `image_id` in `module.compute.aws_launch_template.this` and a changed Auto Scaling group (ADR 0004). Nobody changed anything in AWS.

### 4. Decide: revert or adopt

- **Revert** (the code is right, the console change is wrong): deploy the code again. Terraform sets the attribute back.
  - dev from your machine (sign in first): in `envs/dev`, `terraform init -backend-config=backend.hcl`, `terraform plan -out=tfplan`, check that the plan shows only the drift, then `terraform apply tfplan` (**changes AWS**).
  - dev through CD: with `DEV_AUTO_APPLY` set to `true`, the next merge to `main` deploys dev.
  - prod: **Actions**, **CD**, **Run workflow** on `main`, then approve `deploy-prod` after you read its plan (see "CD deployments (Task 14)").
- **Adopt** (the console change is right): change the code in a pull request, so the plan of the pull request shows no change for that attribute. After the merge and the deployment, the drift plan shows no changes.
- **Code not deployed** (step 3): deploy it as above, or write in the issue why it waits.

### 5. Close the issue

Run the workflow by hand on `main` and check that the job of that environment reports `No drift`. Then close the issue by hand with a comment that links the fix and the run, on the issue page or with the GitHub CLI:

```powershell
gh issue close <issue number> --comment "Reverted by <PR or run URL>. Drift run <run URL> reports No drift."
```

The workflow never closes an issue: it cannot tell whether the cause was understood. If you close the issue while drift remains, the next run opens a new issue.

### Limits

- The plan compares only the resources in the state, and only their attributes. A resource created outside Terraform is not drift. For example, an extra security group rule added in the console is a new rule resource that no state holds (Task 5), so no plan shows it. A resource deleted in the console does show, as `+` create.
- The desired capacity of the Auto Scaling group is not drift: the code sets no `desired_capacity`, so the scaling policy changes it without a difference in the plan (`modules/compute/main.tf`).
- One check per day per environment. A change that is made and undone between two runs leaves no issue; CloudTrail still has both events.
- A torn-down environment is skipped, so a resource left behind after a teardown (for example a load balancer that was not deleted) is not reported. The "End-of-session checklist" covers that.
- `bootstrap/` is not checked: CI never reads its state (ADR 0005).

## Rollback (Task 16)
