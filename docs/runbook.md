# Runbook

Operational procedures for this repository. A section marked "(Task NN)" is written when that task is done.

Output of AWS CLI commands and of a `terraform plan` on your machine can contain the 12-digit account ID, for example inside ARNs. CI masks it; on your machine, mask it yourself before you paste any output into evidence, an issue or a chat.

## Sign in to AWS from the command line

The project uses temporary credentials from `aws login` (AWS CLI 2.32.0 or later). No long-lived access keys are created.

```powershell
aws login --profile devop2        # opens the browser; sign in as devop2-admin
$env:AWS_PROFILE = "devop2"       # applies to the current terminal
aws sts get-caller-identity --region ap-southeast-1   # the Arn must end with user/devop2-admin, never root
```

The output holds the account ID, in `Account` and in `Arn`: mask it before you paste it into evidence, an issue or a chat.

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

Tear down in reverse order: `prod`, then `dev`. Keep `bootstrap/`, which costs about 1 USD per month for the KMS key of the alert topic plus a few cents for the buckets (`docs/cost-estimate.md`, section 3). To stop the key charge when the project is closed for good, see "Delete the alerts key (Task 16)".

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
   aws s3 ls s3://<state-bucket-name>/bootstrap/ --region ap-southeast-1
   ```

6. When `terraform state list` shows the resources and the bucket contains `bootstrap/terraform.tfstate`, delete the local copies `terraform.tfstate` and `terraform.tfstate.backup` in `bootstrap/`. They are ignored by Git, but they still contain the full state.
7. Create `envs/dev/backend.hcl` (and later `envs/prod/backend.hcl`) with the same bucket name. No `.tf` file changes.

## Backend configuration file (Task 2)

The `backend "s3"` blocks in `bootstrap/terraform.tf` and `envs/*/terraform.tf` set `key`, `region` and `use_lockfile`, but not `bucket`. A backend block cannot read variables, and the bucket name differs between accounts, so it is passed at `terraform init` time instead. Terraform calls this a partial backend configuration.

The blocks set no `encrypt` and no `kms_key_id` on purpose. The state bucket encrypts every new object with SSE-KMS, the AWS managed key `aws/s3` and S3 Bucket Keys by default (`modules/secure-bucket`). With `encrypt = true` and no `kms_key_id`, Terraform sends `x-amz-server-side-encryption: AES256` with the state and lock objects, which overrides that default with SSE-S3 (ADR 0002, "Update 2026-12-24"). Without the argument, S3 applies the bucket default. After the state move, `docs/evidence/task-16.md`, "State encryption check", reads the encryption of the state object with the read-only S3 call `HeadObject`: `ServerSideEncryption` must be `aws:kms` and `BucketKeyEnabled` `true` (`--output text` prints it as `True`).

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

The job `plan` of `.github/workflows/ci.yml` plans dev and prod for pull requests from this repository and writes each plan to the job summary. It gets AWS credentials of the read-only role `devop2-ci-plan` through the OIDC token of the job (ADR 0005).

The job is skipped, not failed, in these cases (the `if` and `needs` of the job in `ci.yml`):

- The repository variable `TF_STATE_BUCKET` is not set. It is the switch of the job: the role ARN is a secret, and a job condition can read variables but not secrets ([GitHub docs, contexts reference](https://docs.github.com/en/actions/reference/workflows-and-actions/contexts), "Context availability", read 2026-12-24).
- The pull request comes from a fork. Such a run gets no write permission and therefore no OIDC token.
- The run was triggered by Dependabot. The condition reads `github.actor`, the account that triggered the first run of the workflow, and a re-run keeps that actor ([GitHub docs, contexts reference](https://docs.github.com/en/actions/reference/workflows-and-actions/contexts), `github.actor`), so **Re-run jobs** on a Dependabot pull request stays skipped. To get a plan for it, push a commit to its branch, or close and reopen the pull request yourself: you are then the actor.
- The job `checks` failed: `plan` runs after it (`needs: checks`). Fix `checks` first.

Set the variable and the secret once, after `bootstrap/` is deployed. Create the secret first: the variable turns the job on, and a job that starts while the secret is missing fails at **Configure AWS credentials**. The same variable also turns on the jobs of `cd.yml` and `drift.yml`. Create the GitHub environments `dev` and `prod` before it (steps 1 and 2 of "CD deployments (Task 14)", "One-time setup"): a job that names an environment that does not exist creates that environment without protection rules ([GitHub docs, managing environments for deployment](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments), read 2026-12-24), so a manual CD run could otherwise reach `deploy-prod` without the required reviewer. The simplest order is all of "One-time setup" of Task 14 first, and `TF_STATE_BUCKET` last. In GitHub: **Settings**, **Secrets and variables**, **Actions**, then:

- tab **Secrets**, **New repository secret**:

  | Name | Value |
  |---|---|
  | `AWS_PLAN_ROLE_ARN` | `terraform output -raw ci_plan_role_arn` in `bootstrap/` |

- tab **Variables**, **New repository variable**:

  | Name | Value |
  |---|---|
  | `TF_STATE_BUCKET` | `terraform output -raw state_bucket_name` in `bootstrap/` |

The role ARN is not a credential, but it holds the account ID, and the runner prints the inputs of every step at the top of its log, which is public in this repository, before the AWS action can mask the account ID. GitHub masks a secret there and prints a variable as it is ([GitHub docs, variables](https://docs.github.com/en/actions/concepts/workflows-and-actions/variables), read 2026-12-24). The bucket name holds no account ID, so it stays a variable. Copy the ARN straight from the terminal into the form, and never into a file. Both outputs of `bootstrap/` that hold an ARN are marked sensitive; `-raw` prints them anyway.

The plan runs with `-lock=false`. It saves no plan file and writes nothing, and a new push to the pull request cancels a running plan (`cancel-in-progress`), which gives Terraform no time to release a lock; without a lock, a cancelled plan leaves nothing behind. Without a lock, a plan that runs while a deployment of the same environment runs can show the changes that the deployment is making. Run the job again after the deployment.

Keep `plan` out of the required checks of the ruleset of `main`; only `checks` is required. A job that its condition skips reports its status as success and does not block a merge, even when it is a required check ([GitHub docs, using conditions to control job execution](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-jobs-with-conditions), read 2026-12-24). While `plan` is skipped, a required `plan` would therefore protect nothing, and once it runs it would make every merge, also one that changes only documentation, depend on AWS and the plan role being reachable.

If the job fails:

- An error at **Configure AWS credentials** that names no role (exact text to verify): the secret `AWS_PLAN_ROLE_ARN` is missing or empty while `TF_STATE_BUCKET` is set.
- `Not authorized to perform sts:AssumeRoleWithWebIdentity`: the `sub` of the token matches neither subject of the trust policy. Compare the trust policy (IAM console, role `devop2-ci-plan`, **Trust relationships**) with `github_oidc_subject_prefix` in `bootstrap/terraform.tfvars`; the prefix holds the owner and repository names and IDs, so it changes when the repository is renamed (repository name), transferred (owner name and owner ID) or created again (repository ID).
- `AccessDenied` during the plan: the read is not covered by `ReadOnlyAccess`. Note the action from the error and tell the tech lead; do not widen the role by hand, because the exclusive policy resources remove any policy that is not in the code.

## CD deployments (Task 14)

`.github/workflows/cd.yml` runs after every push to `main` (a merged pull request) and by hand (**Actions**, **CD**, **Run workflow**). Its three jobs and their roles are described in ADR 0006:

| Job | Role | GitHub environment | Runs when |
|---|---|---|---|
| `deploy-dev` | `devop2-ci-apply-dev` | `dev` | `DEV_AUTO_APPLY` is `true` |
| `plan-prod` | `devop2-ci-plan` (read-only) | none | after `deploy-dev` succeeded or was skipped, never after a failed `deploy-dev`; after a push it makes no plan while the prod state is empty, a manual run always plans |
| `deploy-prod` | `devop2-ci-apply-prod` | `prod` (Required reviewers) | `plan-prod` succeeded and found changes, also while `deploy-dev` is skipped; it then waits for a reviewer |

Every job is skipped until the repository variable `TF_STATE_BUCKET` exists, and on any branch other than `main`. The role ARNs are repository secrets (see "CI plans for pull requests (Task 13)" for why); a job condition cannot read secrets, so the variable is the switch. Create the secrets of the roles before the variable: a job that starts while its secret is missing fails at **Configure AWS credentials**.

### One-time setup

After `bootstrap/` is deployed with the Task 14 roles:

1. **Settings**, **Environments**, **New environment** `dev`. Under **Deployment branches and tags**, choose **Selected branches and tags** and add the rule `main`. No reviewer.
2. **New environment** `prod`. Under **Required reviewers**, add yourself. Leave **Prevent self-review** unchecked, or nobody can approve, because you work alone. Add the deployment branch rule `main` as for `dev`.
3. **Settings**, **Secrets and variables**, **Actions**, tab **Secrets**, **New repository secret**, one for each role:

   | Name | Value |
   |---|---|
   | `AWS_APPLY_DEV_ROLE_ARN` | `terraform output -raw ci_apply_dev_role_arn` in `bootstrap/` |
   | `AWS_APPLY_PROD_ROLE_ARN` | `terraform output -raw ci_apply_prod_role_arn` in `bootstrap/` |

   `AWS_PLAN_ROLE_ARN` exists since Task 13. Copy each ARN straight from the terminal into the form, never into a file. GitHub never shows a secret value again; to change one, save a new value over it.

   Then tab **Variables**, **New repository variable**:

   | Name | Value |
   |---|---|
   | `DEV_AUTO_APPLY` | `false` until you start a session |

   `TF_STATE_BUCKET` comes last, after these secrets and the environments of steps 1 and 2 (see "CI plans for pull requests (Task 13)").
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

- An error at **Configure AWS credentials** that names no role (exact text to verify): the secret of that job's role (`AWS_APPLY_DEV_ROLE_ARN`, `AWS_PLAN_ROLE_ARN` or `AWS_APPLY_PROD_ROLE_ARN`) is missing or empty. Create it (step 3 above), then re-run the failed jobs as described in the last bullet.
- `Not authorized to perform sts:AssumeRoleWithWebIdentity` in `deploy-dev` or `deploy-prod`: the job did not run in the GitHub environment of the same name, or the environment does not allow the branch. Check the environment name in the job and the deployment branch rule.
- `AccessDenied` for an `iam:` action during a deployment: the action is missing from the inline policy `manage-workload-roles` (ADR 0006). Note the action and tell the tech lead; the fix is a change in `bootstrap/`, never a wider policy by hand.
- `AccessDenied` with `explicit deny` on a bootstrap resource (the state or artifacts bucket settings, the alert key or topic, `/devop2/artifacts-bucket-name`, the budget, a `devop2-ci-*` role or the OIDC provider) or on an account setting (the S3 Block Public Access of the account, the cost allocation tags): the inline policy `protect-bootstrap` blocked it on purpose. An environment must not change bootstrap resources or account settings; move the change into `bootstrap/` and deploy it by hand.
- `plan-prod` and `deploy-prod` skipped after a red `deploy-dev`: intended. A change must work in dev before prod is planned. Fix dev, merge the fix, and the next run plans prod. The same happens when the concurrency group `cd-dev` cancels a `deploy-dev` that waits, because a newer run started: the older run shows `deploy-dev` **Cancelled** and skips `plan-prod` and `deploy-prod`. The newer run holds the later commit and plans prod itself. To plan prod for a run that was skipped this way, start the workflow by hand (**Actions**, **CD**, **Run workflow** on `main`).
- `Saved plan is stale` (or similar) in `deploy-prod`: the prod state changed after `plan-prod`. Run the workflow again to get a new plan, and review that one.
- `bad decrypt` in `deploy-prod`: `PLAN_ENCRYPTION_KEY` changed between the two jobs, or the artifact is damaged. Run the workflow again.
- `The repository secret PLAN_ENCRYPTION_KEY is not set` in `plan-prod`: create the secret (step 4 above).
- A `deploy-dev` or `deploy-prod` that was cancelled, or that reached its `timeout-minutes` of 60, while it deployed: follow "A deployment job was cancelled or timed out (Task 16)" before anything else runs Terraform in that environment.
- `Error acquiring the state lock`: another deployment, `plan-prod` or a local Terraform holds the lock of that environment; see "Verify state locking". The plans of pull requests and of the drift check take no lock (`-lock=false`), so they never cause this error. A lock that stays after its run has ended was left by a cancelled or timed-out job: see "A deployment job was cancelled or timed out (Task 16)". When the other holder has finished, open the failed CD run, select **Re-run jobs**, click **Re-run failed jobs**, then **Re-run jobs**. GitHub runs `deploy-dev` again with the commit and ref of the original push, and also re-runs the jobs that depend on it, `plan-prod` and `deploy-prod`; a run can be re-run up to 30 days after it started ([GitHub docs, re-running workflows and jobs](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/re-run-workflows-and-jobs), read 2026-12-22). A re-run is another attempt of the same run, which the push started, so `plan-prod` still skips an empty prod state (that `github.event_name` stays `push` in a re-run is to verify on the first case). Do not start a new run with **Run workflow** for this: a manual run is the request to build prod, so while prod is torn down it plans a full create of prod and `deploy-prod` waits for an approval; reject that approval if it happens. If a newer CD run has started since, let that run deploy dev instead: a re-run uses the commit of its own push, so a re-run of an older run deploys older code to dev.

## A deployment job was cancelled or timed out (Task 16)

Do not cancel a running `deploy-dev` or `deploy-prod`, and do not let one reach its `timeout-minutes` of 60: let it end, even when it seems slow. The concurrency groups `cd-dev` and `cd-prod` never cancel a running deployment, but **Cancel workflow** on the run page and `timeout-minutes` do. A `deploy-prod` that still waits for review has not started: rejecting it, or cancelling the run at that point, changes nothing in AWS.

Why: to cancel a step, the runner sends `SIGINT` to the entry process of the step, which is `bash` for a `run` step, not Terraform. If the process has not ended after 7500 ms, the runner sends `SIGTERM`, waits 2500 ms more, then kills the process tree ([GitHub docs, workflow cancellation reference](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-cancellation), read 2026-12-24). About 10 seconds is too short for Terraform to finish the AWS calls that are in flight (creating a NAT gateway or a load balancer takes minutes) and to write its final state, so the workflows do not try to pass the signal on. After a cancelled or timed-out deployment:

- the lock object `<env>/terraform.tfstate.tflock` stays in the state bucket, so every later deployment, `plan-prod` and local `terraform plan` of that environment fails with `Error acquiring the state lock`;
- resources that Terraform created after its last write of the state can be missing from the state, while they exist in AWS and may bill, for example a NAT gateway.

A cancelled `plan-prod` can leave the lock of prod behind too, but it changes nothing in AWS, so steps 1 to 3 below are enough.

Recovery, by the engineer together with the tech lead:

1. Check that nothing else runs Terraform in that environment: **Actions** shows no CD run in progress or queued, no drift run is still running (it takes no lock, but let it end), and no Terraform runs on your machine. Set `DEV_AUTO_APPLY` to `false`, so that no merge starts a deployment meanwhile.
2. Sign in, then read the lock from the error of a local plan (read-only). For prod use `envs\prod`:

   ```powershell
   Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
   terraform init -backend-config=backend.hcl
   terraform plan
   ```

   The plan fails with `Error acquiring the state lock` and prints the lock info, among it `ID`, `Who` and `Created`. Check that `Created` matches the time of the cancelled job and that `Who` is a GitHub runner, not your machine. Note the `ID`.
3. Remove the stale lock as in "Verify state locking (Task 2)", with the `ID` from step 2 (**changes the state**; the engineer runs it).
4. Run `terraform plan` again (read-only) and read it line by line with the tech lead. A resource that exists in AWS but not in the state shows as `+` create. Deploying that plan would fail on a name that already exists (for example `devop2-<env>-alb`, the launch template or the IAM role `devop2-<env>-app`) or create a second copy that bills. Stop and ask the tech lead before any deployment: bringing such a resource back into the state is a separate change that the tech lead plans and reviews.
5. When the plan shows only the changes of the cancelled deployment and no duplicate, deploy them the normal way: re-run the failed CD jobs (see "If a job fails" in "CD deployments (Task 14)"), or from your machine as in "Rollback (Task 16)" (**changes AWS**).

## Verify state locking (Task 2)

1. Terminal 1, in `bootstrap/`: `terraform apply -var="monthly_budget_usd=25"`. Leave it waiting at the "Enter a value" prompt; Terraform holds the lock while it waits. The `-var` gives the plan one in-place change of the budget amount: without a change, a bootstrap that is already deployed prints `No changes.` and exits without a prompt, so it would not hold the lock. Answering `no` in step 4 changes nothing in AWS.
2. Terminal 2, in `bootstrap/`: `terraform plan`. It fails with `Error acquiring the state lock` and shows the lock ID and who holds it.
3. The bucket now contains `bootstrap/terraform.tfstate.tflock`.
4. Answer `no` in terminal 1. Terraform releases the lock and deletes the `.tflock` object.

If a crashed run leaves a stale lock, confirm that no Terraform process is still running, then the person who owns the run removes it with `terraform force-unlock <LOCK_ID>`.

## End-of-session checklist

NAT gateways and load balancers are billed per hour, even when idle. At the end of every working session, destroy each environment you applied. If CD deployments of dev are on, set the repository variable `DEV_AUTO_APPLY` to `false` first (see "CD deployments (Task 14)"); otherwise the next merge rebuilds dev. In a new terminal or after deleting `.terraform/`, run `terraform init -backend-config=backend.hcl` first (see "Backend configuration file"). Tear prod down with "Tear down prod (Task 11)", then dev:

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
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names devop2-dev-app --query "AutoScalingGroups[0].Instances[].[InstanceId,AvailabilityZone,HealthStatus]" --output table --region ap-southeast-1
aws ssm start-session --target <instance-id> --region ap-southeast-1
```

Useful commands inside the session (the shell runs as `ssm-user`, which can use `sudo`):

| Command | Shows |
|---|---|
| `sudo systemctl status app --no-pager` | Whether the app service runs, and its command line |
| `sudo journalctl -t devop2-user-data --no-pager` | Each step of the boot script: install, download (and each failed download attempt, up to 5), unpack, service start, or `failed at line N` and `release download failed 5 times, giving up` |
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

     `--no-should-decrement-desired-capacity` keeps the desired capacity at 2, so the group launches a replacement ([AWS CLI reference](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/terminate-instance-in-auto-scaling-group.html), read 2026-12-22). This is a planned removal through the Auto Scaling API. The output can hold the ARN of the group, which contains the account ID: mask it before you paste it.

   - **Method B, EC2 console** (**changes AWS**): **Instances**, select the instance, **Instance state**, **Terminate (delete) instance**. The group sees the instance go away and launches a replacement with the same desired capacity. This is a crash from the point of view of the group and the load balancer.

3. Watch with the read-only commands. Record, in UTC: the termination request; the target `draining`; the activity `Launching a new EC2 instance`; the new target `initial`, then `healthy`; 2 healthy targets again.
4. Stop the loop with Ctrl+C. Count the lines that are not `200`:

   ```powershell
   (Select-String -Path $log -Pattern " 200$" -NotMatch).Count
   ```

Expected with method A: 0 or very few failed requests. Through the Auto Scaling API the group deregisters the instance first and waits for the deregistration delay (30 seconds) before it stops it ([instance lifecycle](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-lifecycle.html); the page states this for scale-in, so record in the evidence whether the target went `draining` before the instance stopped), so requests move to the other instance.

Expected with method B: a few failed requests are possible. The load balancer keeps sending requests to the instance until 2 health checks fail (about 20 seconds with the settings of `modules/alb`). Record the number either way.

With both methods, for about 5 minutes one instance serves everything, then the replacement becomes healthy in the same zone as the lost one. During that time fewer than `asg_min_size` (2) targets are healthy, so the alarm `devop2-dev-low-healthy-hosts` of Task 12 sends an ALARM email after 2 to 3 minutes and an OK email when the replacement is healthy; write both in the timeline of the postmortem.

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
   aws elbv2 describe-load-balancers --names devop2-prod-alb --query "LoadBalancers[].LoadBalancerName" --output text --region ap-southeast-1
   aws ec2 describe-nat-gateways --filter "Name=tag:Environment,Values=prod" "Name=state,Values=pending,available,deleting" --query "NatGateways[].[NatGatewayId,State]" --output text --region ap-southeast-1
   aws ec2 describe-addresses --filters "Name=tag:Environment,Values=prod" --query "Addresses[].[AllocationId,PublicIp]" --output text --region ap-southeast-1
   aws ec2 describe-instances --filters "Name=tag:Environment,Values=prod" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query "Reservations[].Instances[].InstanceId" --output text --region ap-southeast-1
   ```

   If the load balancer still exists, the first command prints its name; the `--query` keeps its ARN, which contains the account ID, out of the output. A deleted NAT gateway stays visible in the `deleted` state for a while; the state filter leaves it out. Or check in the consoles: **Load balancers** (EC2) shows no `devop2-prod-alb`; **NAT gateways** and **Elastic IPs** (VPC) show none with `Environment = prod` except NAT gateways in the `Deleted` state; **Instances** (EC2) shows none running with `Environment = prod`.

`terraform.tfvars` keeps `alb_deletion_protection = true`, so the next deployment of prod turns the protection on again.

## Alert topic and alarms (Task 12)

`bootstrap/` holds the SNS topic `devop2-alerts`, its KMS key `alias/devop2-alerts` and the email subscription; each environment adds four CloudWatch alarms, `devop2-<env>-low-healthy-hosts`, `-target-5xx`, `-elb-5xx` and `-cpu-high` (`modules/monitoring/README.md` says what each one means). Every alarm emails on ALARM and on OK. The environment plans read the topic by name, so they fail with a "not found" error until `bootstrap/` has created it.

### Confirm the email subscription

After the first deployment of `bootstrap/` with `TF_VAR_alert_email` set, AWS Notifications sends an email with the subject "AWS Notification - Subscription Confirmation". Click **Confirm subscription**, or use the safer way below. Terraform cannot do it. Check, read-only:

```powershell
aws sns list-subscriptions --region ap-southeast-1 --query "Subscriptions[?Protocol=='email'].[Protocol,contains(SubscriptionArn, 'PendingConfirmation')]" --output table
```

The second column must be `False`. While it is `True`, no alarm email arrives. After a change of `TF_VAR_alert_email`, the new address must confirm again (whether the plan replaces the subscription or updates it in place: to verify in the plan).

#### Optional: confirm so that unsubscribing needs AWS credentials

Every alarm email holds an unsubscribe link. After a confirmation by the link, one click on that link, by a person or by a mail scanner that opens links, ends the subscription without any credentials, and no alarm email arrives any more. The `Deny` of `sns:Unsubscribe` in `protect-bootstrap` binds the CI roles only, not that link. A confirmation through the API with the flag `--authenticate-on-unsubscribe true` and a signed request changes this: then only the topic owner and the subscription owner can unsubscribe the address, and unsubscribing requires AWS authentication ([AWS CLI reference, `confirm-subscription`](https://docs.aws.amazon.com/cli/latest/reference/sns/confirm-subscription.html), read 2026-12-24). The owner chooses; the click above is enough for the alerts to work. Choose before you click anything in the confirmation email:

1. In the confirmation email, copy the address of the **Confirm subscription** link (right-click, copy the link) without opening it. The token is the value after `Token=`, up to the next `&` or the end of the address. The token is short-lived, so go on right away.
2. Find the topic ARN (read-only). `$topic` holds the account ID: do not paste it.

   ```powershell
   $topic = aws sns list-topics --query "Topics[?ends_with(TopicArn, ':devop2-alerts')].TopicArn | [0]" --output text --region ap-southeast-1
   ```

3. Confirm, signed in as `devop2-admin` (**changes AWS**; the engineer runs it):

   ```powershell
   aws sns confirm-subscription --topic-arn $topic --token "<token from step 1>" --authenticate-on-unsubscribe true --region ap-southeast-1
   ```

   The output is the subscription ARN, which holds the account ID: do not paste it.
4. Check, read-only. The `list-subscriptions` command above shows `False`, and the subscription attribute `ConfirmationWasAuthenticated`, `true` when the confirmation request was authenticated ([SNS API reference, GetSubscriptionAttributes](https://docs.aws.amazon.com/sns/latest/api/API_GetSubscriptionAttributes.html), read 2026-12-24), prints `true`:

   ```powershell
   $sub = aws sns list-subscriptions-by-topic --topic-arn $topic --query "Subscriptions[?Protocol=='email'].SubscriptionArn | [0]" --output text --region ap-southeast-1
   aws sns get-subscription-attributes --subscription-arn $sub --query "Attributes.ConfirmationWasAuthenticated" --output text --region ap-southeast-1
   ```

If you already confirmed by the link, run the `list-subscriptions` check above now and then: it shows whether the address is still subscribed.

### Check the alarms of an environment

```powershell
aws cloudwatch describe-alarms --region ap-southeast-1 --alarm-name-prefix devop2-dev- --query "MetricAlarms[].[AlarmName,MetricName,StateValue,length(AlarmActions),length(OKActions)]" --output table
```

Four rows, each with 1 ALARM action and 1 OK action. After the instances are healthy every alarm is `OK`. Before any traffic, `INSUFFICIENT_DATA` is normal for the CPU alarm during its first 10 minutes. The CloudWatch console, alarm, tab **History**, shows `Successfully executed action arn:aws:sns:...` after a state change; an error there that mentions the encryption key means the key policy does not allow CloudWatch (ADR 0008).

Every deployment that creates the alarms sends up to four OK emails, one per alarm that leaves `INSUFFICIENT_DATA`: OK actions run on a change into OK from any other state ([PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html), `OKActions`). They report no incident. An OK email that ends an incident follows an ALARM email of the same alarm, and its previous state (`OldStateValue` in the notification) is `ALARM`, not `INSUFFICIENT_DATA`.

Every deployment that builds an environment from an empty state (the first one, and each one after a teardown) may also send one ALARM email of `devop2-<env>-low-healthy-hosts`, then its OK email: the first instances register in the target group while they still boot, so for a few minutes fewer than `asg_min_size` targets are healthy. Later deployments (an instance refresh at 100 to 200 percent) and a scale out or in keep at least `asg_min_size` healthy targets, so they send no ALARM email, as long as the instance warmup (`instance_warmup_seconds`, 240 seconds) covers the boot: the refresh stops an old instance only after the warmup of the new one. If drill 3 of "Incident drills (Task 10)" sends an ALARM email, the boot takes longer than the warmup; record the boot time from the journal and tell the tech lead, who raises `instance_warmup_seconds`. Whether the load balancer publishes `HealthyHostCount` while no request arrives is to verify on the first deployment: send no request for 15 minutes, then run the `describe-alarms` command above and record the state of `devop2-<env>-low-healthy-hosts`. `OK` means that the metric arrives without traffic; `INSUFFICIENT_DATA` means that it does not, and the alarm then sends no email on an idle environment.

### Alarm drill: stop the app on one instance

Run it on `envs/dev` only when `devop2-dev-low-healthy-hosts` is `OK` and the emails of the deployment have arrived. The steps with explanations are in `docs/learning/task-12.md`, step 3.

dev runs `asg_min_size = 2` instances, and the alarm fires when fewer than 2 targets are healthy for 2 periods of 60 seconds (`modules/monitoring/README.md`). Stopping the app on one instance leaves 1 healthy target. Suspend the `ReplaceUnhealthy` process for the drill: the group still marks the instance unhealthy but does not replace it ([how suspended processes affect other processes](https://docs.aws.amazon.com/autoscaling/ec2/userguide/understand-how-suspending-processes-affects-other-processes.html)), so the healthy count stays at 1 until you start the app again, and the ALARM and OK emails follow your two commands instead of the boot time of a replacement.

1. **changes AWS**: suspend the replacement, then check (read-only) that the second command prints `ReplaceUnhealthy`:

   ```powershell
   aws autoscaling suspend-processes --auto-scaling-group-name devop2-dev-app --scaling-processes ReplaceUnhealthy --region ap-southeast-1
   aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names devop2-dev-app --query "AutoScalingGroups[0].SuspendedProcesses[].ProcessName" --output text --region ap-southeast-1
   ```

2. In a Session Manager session on one instance: `sudo systemctl stop app`. Expected: the target turns `unhealthy` after about 20 seconds, 1 healthy target is left, below the minimum of 2, and the ALARM email of `devop2-dev-low-healthy-hosts` arrives after 2 to 3 minutes. If none arrives within 5 minutes, record the alarm **History** and `aws autoscaling describe-scaling-activities --auto-scaling-group-name devop2-dev-app --max-items 5 --query "Activities[].[StartTime,StatusCode,Description]" --output table --region ap-southeast-1`. The `--query` leaves out `AutoScalingGroupARN`, which contains the account ID; the actions in the alarm **History** name the topic ARN, which contains it too, so mask it there.
3. After the ALARM email: `sudo systemctl start app` in the same session. Expected: the target turns `healthy` after about 20 seconds, 2 healthy targets again, and the OK email of the same alarm arrives 1 to 2 minutes later.
4. **changes AWS**: resume the replacement right after the OK email. The `describe-auto-scaling-groups` command of step 1 then prints nothing:

   ```powershell
   aws autoscaling resume-processes --auto-scaling-group-name devop2-dev-app --scaling-processes ReplaceUnhealthy --region ap-southeast-1
   ```

   The group may now replace the drill instance, because it marked the instance unhealthy while the process was suspended. It terminates the instance and then launches a new one, so 1 target is healthy until the new instance has booted, and a second ALARM email and its OK email of `devop2-dev-low-healthy-hosts` can follow. That is expected; record both in the evidence. Never leave the process suspended: a really failed instance would not be replaced.

Flags from the AWS CLI reference ([suspend-processes](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/suspend-processes.html), [resume-processes](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/resume-processes.html)), read 2026-12-22.

### Activate the cost allocation tags

AWS lists a user-defined tag for activation only after it has seen the tag on a resource, up to 24 hours after the first deployment that uses it. Then, in `bootstrap/` (**changes AWS**):

```powershell
terraform plan -var="activate_cost_allocation_tags=true" -out=tfplan
terraform apply tfplan
```

Expected plan: `Plan: 2 to add, 0 to change, 0 to destroy.` (`aws_ce_cost_allocation_tag.this["Environment"]` and `["Project"]`). If AWS does not list a tag yet, the deployment fails (exact error to verify); wait and try again. The Billing console, **Cost allocation tags**, then shows both as Active. Pass the same `-var` in every later plan of `bootstrap/`; without it the next plan removes the two resources (whether AWS then sets the tags back to Inactive: to verify). Do not set `activate_cost_allocation_tags = true` in `bootstrap/terraform.tfvars`: `terraform test` reads that file, so the run `cost_allocation_tags_are_off_by_default` of `bootstrap/tests/alerts.tftest.hcl` fails and the check `checks` turns red (tried locally on 2026-12-22). Because of this, the console way below is the simpler choice.

The console way is equal: Billing console, **Cost allocation tags**, **User-defined cost allocation tags**, select `Project` and `Environment`, **Activate**. Pick one way. With the console way, leave `activate_cost_allocation_tags` at `false`, so Terraform does not manage the tags.

### Remove the key

The key costs 1 USD per month while it exists (ADR 0008), and it stays after the teardown of dev and prod, because `bootstrap/` keeps the alert topic. To stop the charge when the project is closed for good, follow "Delete the alerts key (Task 16)": it covers the console and the AWS CLI, the 7-day waiting period, how to cancel (a cancelled key must also be enabled again) and what stops working.

## Handling drift (Task 15)

Drift is a difference between the code on `main` and the resources in AWS. `.github/workflows/drift.yml` (**Actions**, **Drift detection**) looks for it every day at 01:17 UTC and when you start it by hand. For dev and prod it runs `terraform plan -detailed-exitcode` with the read-only role `devop2-ci-plan` (ADR 0009). It changes nothing in AWS.

| Result of a job | Job | Job summary | Issue |
|---|---|---|---|
| The state is empty (environment torn down) | green | `skipped: <env> has no state (state is empty) ...` | none |
| Plan exit code 0: no changes | green | `No drift: the resources match the code on main.` | unchanged; an open issue stays open |
| Plan exit code 2: changes | green | the `Plan:` line and the issue number or link | opens `Drift detected: <env>`, or adds a comment when that issue is open |
| Plan exit code 1: an error | red | none; read the log of the step `terraform plan` | none |

The job stays green on drift: the issue is the alert, and a red run always means that the check itself failed.

The workflow needs the repository variable `TF_STATE_BUCKET` and the repository secret `AWS_PLAN_ROLE_ARN` (see "CI plans for pull requests (Task 13)"); it is skipped until the variable exists. The plan runs with `-lock=false`: it saves nothing and writes nothing, so a cancelled or timed-out drift run cannot leave a lock that blocks a deployment, and a deployment never makes a drift run fail on the lock. GitHub runs it only from `main`: a schedule runs on the latest commit of the default branch, and **Run workflow** appears only when the workflow file is on the default branch ([GitHub docs, events that trigger workflows](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows), `schedule` and `workflow_dispatch`, read 2026-12-22). A schedule may start late when GitHub is busy. GitHub names the start of every hour as a high-load time, when scheduled runs can be delayed and, under enough load, some queued jobs are dropped; that is why the cron runs at minute 17, not at minute 0 ([GitHub docs, events that trigger workflows](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows), `schedule`, read 2026-12-22). A dropped run shows no failure and sends no message: it is missing from the list of runs on **Actions**, **Drift detection**, and that day has no check. If a day has no scheduled run, start one by hand. In a public repository GitHub disables a scheduled workflow after 60 days without repository activity; re-enable it on the workflow page (**Actions**, **Drift detection**, **Enable workflow**).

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
- a newer Amazon Linux 2023 AMI. The roots read the AMI ID from the public SSM parameter at every plan, so a new release shows as a new `image_id` in `module.compute.aws_launch_template.this` and a changed Auto Scaling group (ADR 0004). Nobody changed anything in AWS;
- a deployment that ran while the drift plan ran. The drift plan takes no lock, so it can show the changes that a running `deploy-dev` or `deploy-prod` was making at that moment. Compare the time of the drift run with the CD runs on **Actions**. Run the drift workflow again after the deployment has ended; when that run reports `No drift`, close the issue with a link to both runs.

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

Choose the smallest rollback that undoes the problem. The first two cases go through a pull request, the same path as every change, so the plan is reviewed before anything changes. The third case stops a deployment that is going wrong, and the fourth is a last resort for a damaged state. Commands marked **changes AWS** or **changes the state** are run by the engineer; every other command only reads.

### An app release

A release is the content of `app/`. Its version is a hash of the released files, and the key of the zip is `app/<env>/app-<version>.zip` (ADR 0004, Task 7). The files of an earlier commit therefore give the earlier version and the earlier key again.

1. On GitHub, open the merged pull request that brought the bad release and click **Revert** near the bottom. GitHub opens a new pull request that reverts the merge commit ([GitHub docs, reverting a pull request](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/incorporating-changes-from-a-pull-request/reverting-a-pull-request), read 2026-12-22). If that pull request also changed files outside `app/` that must stay, restore only `app/` instead: in a new branch, `git restore --source=<last good commit> -- app`, commit, and open a pull request.
2. Read the plan of the pull request (job summaries of `plan (dev)` and `plan (prod)`, Task 13). Expected: a new `module.release.aws_s3_object.app` whose key holds the earlier version, a new version of the launch template and a change of the Auto Scaling group, as in drill 3 of "Incident drills (Task 10)". Stop if anything else changes.
3. Merge it. With `DEV_AUTO_APPLY` set to `true`, `deploy-dev` deploys dev, then `plan-prod` plans prod and `deploy-prod` waits for your approval (see "CD deployments (Task 14)"). From your machine instead, in `envs/<env>` after `terraform init -backend-config=backend.hcl`: `terraform plan -out=tfplan`, then `terraform apply tfplan` (**changes AWS**).
4. The new launch template version starts an instance refresh with a minimum healthy percentage of 100, so the group launches the instances of the earlier release before it stops the others (Task 10). Follow it with `describe-instance-refreshes` (drill 3), then check that `curl.exe -s "http://$dns/"` shows the earlier `version`.

Terraform removed the object of the earlier release when its key changed, so the deployment uploads the zip again from the reverted files; the noncurrent versions that the artifacts bucket keeps for 90 days are not needed for this.

### An infrastructure change

1. Revert the pull request on GitHub with **Revert**, as for a release. If the change was merged in several pull requests, revert them newest first.
2. Read the plan of the revert pull request for dev and prod. A revert is not always an exact undo: a resource that the change replaced or deleted comes back as a new resource with a new ID, and data held in it does not come back. Stop and ask the tech lead if the plan deletes or replaces more than the change you want to undo.
3. Merge and deploy it the same way as any change: CD, or from your machine as above (**changes AWS**).

### A failed instance refresh

Terraform starts the instance refresh but does not wait for it (`modules/compute/main.tf`), so a deployment can end with `Apply complete!` while the refresh fails afterwards, for example when new instances never pass the health check.

See it:

- Console: EC2 console, **Auto Scaling Groups**, select `devop2-<env>-app`, tab **Instance refresh**. The active refresh shows its status and status reason.
- AWS CLI, read-only:

  ```powershell
  aws autoscaling describe-instance-refreshes --auto-scaling-group-name devop2-dev-app --max-records 1 --query "InstanceRefreshes[0].[Status,StatusReason,PercentageComplete,InstancesToUpdate]" --output table --region ap-southeast-1
  aws autoscaling describe-scaling-activities --auto-scaling-group-name devop2-dev-app --max-items 10 --query "Activities[].[StartTime,StatusCode,Description]" --output table --region ap-southeast-1
  ```

  For the cause on a new instance, open a Session Manager session and read `sudo journalctl -t devop2-user-data --no-pager` (see "Connect to an app instance with Session Manager (Task 9)").

Cancel it (**changes AWS**; the engineer runs it):

- Console: tab **Instance refresh**, under **Active instance refresh**, **Actions**, **Cancel**, then **Confirm**. The status changes to **Cancelling**, then **Cancelled**.
- AWS CLI:

  ```powershell
  aws autoscaling cancel-instance-refresh --auto-scaling-group-name devop2-dev-app --region ap-southeast-1
  ```

  The command prints the `InstanceRefreshId`. It fails with `ActiveInstanceRefreshNotFound` when no refresh is in progress. By default it waits for launches and terminations that are already under way.

Cancelling stops the refresh but does not roll back the instances that it already replaced ([AWS CLI reference, `cancel-instance-refresh`](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/cancel-instance-refresh.html); [EC2 Auto Scaling User Guide, cancel an instance refresh](https://docs.aws.amazon.com/autoscaling/ec2/userguide/cancel-instance-refresh.html); both read 2026-12-22). Then roll the release back as in "An app release": the deployment of the revert starts a new refresh to the earlier version. AWS also offers a rollback of an instance refresh through its API, but it would move the group back to an earlier launch template version outside Terraform, and the code turns on no automatic rollback; the rollback through a pull request keeps the code and AWS equal.

### State: restore an earlier version (last resort)

The state bucket keeps every earlier version of a state object for 90 days after it stops being current (`modules/secure-bucket`, `noncurrent_version_expiration_days`; ADR 0002). Restoring one is a last resort, for a state that is damaged or lost, for example when Terraform can no longer read it. It is never the way to undo a change in AWS; use the cases above for that. The engineer does it together with the tech lead.

**Risk:** the restored state describes AWS as it was when that version was written. A resource created after it is missing from the restored state, so the next plan wants to create it again, which fails on a name that already exists or creates a second copy that bills. A resource deleted after it is still in the restored state; the refresh of the next plan finds it missing and plans to create it again. Read the plan line by line before any deployment.

Steps for dev; for prod use `prod/terraform.tfstate` and `envs/prod`. Sign in first. Nothing else may run Terraform at the same time: set `DEV_AUTO_APPLY` to `false`, and check **Actions** for a running CD or drift workflow.

1. List the versions of the state object (read-only). `$bucket` is the name in `envs/dev/backend.hcl`:

   ```powershell
   Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
   $bucket = "<state bucket name from backend.hcl>"
   aws s3api list-object-versions --bucket $bucket --prefix dev/terraform.tfstate --query "Versions[?Key=='dev/terraform.tfstate'].[VersionId,LastModified,IsLatest,Size]" --output table --region ap-southeast-1
   ```

   The prefix also matches the lock object `dev/terraform.tfstate.tflock`; the query keeps the state object only. A state object deleted by mistake shows a delete marker under `DeleteMarkers` instead of a current version ([AWS CLI reference, `list-object-versions`](https://docs.aws.amazon.com/cli/latest/reference/s3api/list-object-versions.html), read 2026-12-22).

2. Save a copy of the current version, then download the chosen earlier version (read-only for AWS; both files hold the full state in plain text, and `build/` is ignored by Git):

   ```powershell
   aws s3api get-object --bucket $bucket --key dev/terraform.tfstate build\state-current.tfstate --query "VersionId" --output text --region ap-southeast-1
   aws s3api get-object --bucket $bucket --key dev/terraform.tfstate --version-id <VersionId> build\state-restore.tfstate --query "VersionId" --output text --region ap-southeast-1
   ```

   `--version-id` needs `s3:GetObjectVersion` ([AWS CLI reference, `get-object`](https://docs.aws.amazon.com/cli/latest/reference/s3api/get-object.html), read 2026-12-22). Each command prints the version ID it downloaded; the `--query` leaves out `SSEKMSKeyId`, the KMS key of the object, which holds the account ID. `get-object` writes the bytes as they are; Terraform needs a state file in UTF-8 without a byte order mark, which a PowerShell pipe can break.

3. With the tech lead, compare the two files: the resources, `serial` and `lineage`. Then write the earlier version as the current state (**changes the state**; the engineer runs it):

   ```powershell
   terraform init -backend-config=backend.hcl
   terraform state push -force build\state-restore.tfstate
   ```

   `-force` is needed because the earlier version has a lower `serial` than the current state, and Terraform refuses such a push without it; `-force` also turns off the check of `lineage`, so compare the lineage yourself first ([Terraform docs, `terraform state push`](https://developer.hashicorp.com/terraform/cli/commands/state/push), read 2026-12-22). The bucket keeps the replaced version as a noncurrent version, so this step can be undone the same way with `build\state-current.tfstate`.

4. `terraform plan` (read-only) and read it with the tech lead. Do not deploy a plan that creates resources which still exist in AWS; bringing them back into the state is a separate change that the tech lead plans and reviews.
5. When the state is confirmed, delete `build\state-current.tfstate` and `build\state-restore.tfstate`.

## Delete the alerts key (Task 16)

The KMS key `alias/devop2-alerts` encrypts the alert topic `devop2-alerts` (ADR 0008). It stays after the cleanup of dev and prod, because `bootstrap/` keeps the topic. It costs 1 USD per month, prorated by the hour, and each of the first two automatic rotations adds 1 USD per month; a key that is scheduled for deletion costs nothing, and a key whose deletion is cancelled is billed as if it had never been scheduled ([AWS KMS pricing](https://aws.amazon.com/kms/pricing/), read 2026-12-22).

Delete it only when the project is closed for good. If `bootstrap/` stays in use without alerts, the cleaner way is a reviewed change of `bootstrap/` that removes the alert resources, deployed like any change: Terraform then schedules the deletion with the 7-day window of `deletion_window_in_days`. That change also has to remove the references to the key and the topic in the `protect-bootstrap` policy, and the environments must stop looking up the topic by name for their alarms; the tech lead writes it.

### What stops working

- A key that waits for deletion cannot be used in any cryptographic operation, and after the waiting period KMS deletes the key and every alias that refers to it ([AWS CLI reference, `schedule-key-deletion`](https://docs.aws.amazon.com/cli/latest/reference/kms/schedule-key-deletion.html), read 2026-12-22). The topic encrypts every message with this key, so CloudWatch can no longer publish to `devop2-alerts`, and no alarm email arrives. What the alarm **History** shows then is to verify.
- The next plan of `bootstrap/` no longer matches AWS. The AWS provider 6.75.0 treats a key in the state `PendingDeletion` as deleted (`internal/service/kms/key.go`, function `findKeyByID`), so the plan proposes a new `aws_kms_key.alerts` and the changes that follow from it, for example the alias and the topic (exact plan output to verify). Deploying that plan creates a new key, which bills again.
- The deployment roles of CI cannot schedule the deletion: the statement `DenyAlertKeyChanges` of `protect-bootstrap` denies `kms:ScheduleKeyDeletion` on this key, together with `kms:DisableKey`, `kms:DisableKeyRotation`, `kms:PutKeyPolicy`, the alias changes and the grant actions (ADR 0006). It does not deny `kms:CancelKeyDeletion` or `kms:EnableKey`. `PowerUserAccess` allows every KMS action, and the key policy statement `AccountManagesTheKey` lets IAM policies grant access to the key, so a deployment role could cancel a scheduled deletion and enable the key again. That only keeps the key and the alerts working, and no deployment needs either action. The engineer signed in as `devop2-admin` can schedule and cancel.

### Schedule the deletion

Console (**changes AWS**; the engineer does it), as in the [KMS Developer Guide, schedule key deletion](https://docs.aws.amazon.com/kms/latest/developerguide/deleting-keys-scheduling-key-deletion.html) (read 2026-12-22): KMS console, Region `ap-southeast-1`, **Customer managed keys**, check the key with the alias `devop2-alerts`, **Key actions**, **Schedule key deletion**. Enter **Waiting period (in days)** `7`, check the confirmation box, then **Schedule deletion**. The key status changes to **Pending deletion**.

AWS CLI. `schedule-key-deletion`, `cancel-key-deletion` and `enable-key` take the key ID or the key ARN, not the alias; `describe-key` also accepts the alias name, so it finds the key ID first (read-only):

```powershell
$keyId = aws kms describe-key --key-id alias/devop2-alerts --query "KeyMetadata.KeyId" --output text --region ap-southeast-1
```

Then (**changes AWS**; the engineer runs it):

```powershell
aws kms schedule-key-deletion --key-id $keyId --pending-window-in-days 7 --region ap-southeast-1
```

Expected output: `KeyState` `PendingDeletion`, `PendingWindowInDays` `7` and the `DeletionDate`. The waiting period is 7 to 30 days, and without `--pending-window-in-days` it is 30. The output holds the key ARN, which contains the account ID: do not paste it.

Check (read-only): `aws kms describe-key --key-id $keyId --query "KeyMetadata.[KeyState,DeletionDate]" --output text --region ap-southeast-1` prints `PendingDeletion` and the date. CloudTrail records the scheduling and, after the waiting period, the deletion.

### Cancel during the waiting period

A cancelled deletion leaves the key in the state `Disabled`, so it must be enabled again before the topic can use it ([AWS CLI reference, `cancel-key-deletion`](https://docs.aws.amazon.com/cli/latest/reference/kms/cancel-key-deletion.html) and [`enable-key`](https://docs.aws.amazon.com/cli/latest/reference/kms/enable-key.html), read 2026-12-22). **Changes AWS**; the engineer runs it:

```powershell
aws kms cancel-key-deletion --key-id $keyId --region ap-southeast-1
aws kms enable-key --key-id $keyId --region ap-southeast-1
```

`cancel-key-deletion` prints the key ARN, which contains the account ID: do not paste it.

In the console: **Key actions**, **Cancel key deletion**, then enable the key (the exact console labels are to verify). Afterwards `describe-key` shows `Enabled`. Run the alarm drill of "Alert topic and alarms (Task 12)" once to prove that the alarm emails arrive again.
