# Evidence: Task 8 - IAM role for the app instances

Mask the 12-digit account ID (for example `1234********`) before committing this file. The ARNs of the role and the instance profile contain it, and so does the command line of the policy simulation, because `--policy-source-arn` is the role ARN. The role name, the bucket name and the simulation decisions do not contain it.

## Local checks

Paste the Summary section of the last full run on this branch (no `-Skip*` switches). Run it again before you open the pull request.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
(paste the Summary section)
```

- [ ] The Summary has PASS lines for `terraform test (modules/app-iam)`, `terraform test (envs/dev)` and `checkov`

## dev plan and apply

`envs/dev/backend.hcl` holds the name of the state bucket, as one line: `bucket = "<state bucket name>"`. Git ignores this file (`.gitignore`).

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform init -backend-config=backend.hcl
(paste the "Terraform has been successfully initialized!" line)

> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected numbers: see docs/learning/task-08.md)

> terraform apply tfplan
(paste the "Apply complete!" line)

> terraform output app_role_name
> terraform output app_instance_profile_name
(paste both values)
```

## Console checks (screenshots or CLI output)

IAM console, **Roles**, `devop2-dev-app`:

- [ ] **Trust relationships**: one statement, principal `ec2.amazonaws.com`, action `sts:AssumeRole`
- [ ] **Permissions**: the AWS managed policy `AmazonSSMManagedInstanceCore` and one inline policy, nothing else
- [ ] The inline policy allows only `s3:GetObject` on `arn:aws:s3:::devop2-artifacts-<hex>/app/dev/*`
- [ ] **Permissions boundary**: not set
- [ ] The role summary shows the instance profile `devop2-dev-app`
- [ ] Tags include `Project = devop2`, `Environment = dev` and `ManagedBy = terraform`

## Policy simulation

The commands are read-only. `$roleArn` holds the account ID, so do not paste the variable or the full command line unmasked. The `--query` below selects only the resource ARNs, which contain the bucket name but no account ID, and the decisions.

```text
> $roleArn = aws iam get-role --role-name devop2-dev-app --query "Role.Arn" --output text
> $bucket = aws ssm get-parameter --region ap-southeast-1 --name /devop2/artifacts-bucket-name --query "Parameter.Value" --output text
> aws iam simulate-principal-policy --policy-source-arn $roleArn --action-names s3:GetObject --resource-arns "arn:aws:s3:::$bucket/app/dev/app-test.zip" "arn:aws:s3:::$bucket/app/prod/app-test.zip" --query "EvaluationResults[].ResourceSpecificResults[].[EvalResourceName,EvalResourceDecision]" --output table
(paste the table)

> aws iam simulate-principal-policy --policy-source-arn $roleArn --action-names s3:PutObject --resource-arns "arn:aws:s3:::$bucket/app/dev/app-test.zip" --query "EvaluationResults[].ResourceSpecificResults[].[EvalResourceName,EvalResourceDecision]" --output table
(paste the table)
```

- [ ] `s3:GetObject` under `app/dev/`: `allowed`
- [ ] `s3:GetObject` under `app/prod/`: `implicitDeny`
- [ ] `s3:PutObject` under `app/dev/`: `implicitDeny`

The simulator returns one result per action. Its top-level `EvalDecision` is the most restrictive decision across all the resources in the request, so the first command shows `implicitDeny` there; the decision for each resource is in `ResourceSpecificResults` ([AWS CLI reference](https://docs.aws.amazon.com/cli/latest/reference/iam/simulate-principal-policy.html)). The objects do not need to exist: the simulator evaluates the policies only.

## Destroy at the end of the session

The role has no charge, but `envs/dev` also contains the NAT gateway and the load balancer, which are billed per hour (see "Cost note").

```text
> terraform destroy
(paste the "Destroy complete!" line)
```

- [ ] IAM console: the role `devop2-dev-app` is gone
- [ ] EC2 console, **Load balancers**: `devop2-dev-alb` is gone
- [ ] VPC console, **NAT gateways**: no NAT gateway in the Available state
- [ ] VPC console, **Elastic IPs**: no address with the tag `Project = devop2`

## Cost note

IAM roles and policies have no charge (to verify in the IAM documentation). `envs/dev` costs 0.0992 USD per hour while it runs: NAT gateway 0.059, its Elastic IP 0.005, load balancer 0.0252 and two load balancer addresses 2 x 0.005, plus LCU and NAT data charges.

Source: `docs/cost-estimate.md`, section 1 (`ap-southeast-1`, on-demand, USD). Date checked: 2026-12-17.

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] The description contains `Closes #<issue>`
