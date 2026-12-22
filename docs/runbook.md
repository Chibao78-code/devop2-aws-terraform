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
2. Set the alert email for this terminal only. It is never written to a file:

   ```powershell
   $env:TF_VAR_budget_email = "you@example.com"
   ```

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
- CI passes the same value on the command line: `terraform init -backend-config="bucket=${{ vars.TF_STATE_BUCKET }}"` (Task 13).
- `scripts/check.ps1` runs `terraform init -backend=false`, so it needs no `backend.hcl`.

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

After the destroy, the EC2 console (**Load balancers**) shows no `devop2-<env>-alb`, and the VPC console shows no NAT gateway in the Available state and no Elastic IP with the tag `Project = devop2`. A load balancer with deletion protection on (prod, Task 11) cannot be deleted; see "Tear down prod".

## Local quality checks

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
powershell -ExecutionPolicy Bypass -File .\scripts\check.ps1
```

Use `-SkipCheckov` or `-SkipTflint` for a faster run while iterating. Run the full script before opening a pull request.

## Incident drills (Task 10)

## Tear down prod (Task 11)

## Handling drift (Task 15)

## Rollback (Task 16)
