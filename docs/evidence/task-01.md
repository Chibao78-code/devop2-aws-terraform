# Evidence: Task 1 - account hardening, tools, repository skeleton

Mask the 12-digit account ID (for example `1234********`) before committing this file.

## Tool versions

```text
> terraform version
Terraform v1.17.3
on windows_amd64

> aws --version
aws-cli/2.44.1 Python/3.14.10 Windows/11 exe/AMD64

> git --version
git version 2.56.1.windows.2

> node --version
v26.15.0

> tflint --version
TFLint version 0.66.0

> checkov --version
3.4.15
```

## Caller identity

```text
(paste the output of: aws sts get-caller-identity
 The Arn must end with user/devop2-admin)
```

## Account hardening

- [ ] MFA enabled on the root user
- [ ] IAM access to billing information activated
- [ ] IAM user `devop2-admin` created, with MFA
- [ ] No access keys created for `devop2-admin`

## EC2 vCPU quota in ap-southeast-1 (L-1216C47A)

Value:

## scripts/check.ps1

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
Repository: C:\Devops\Devop2

================ Summary ================
SKIP  terraform: no Terraform directories yet
SKIP  tflint: no Terraform directories yet
SKIP  checkov: no Terraform directories yet
SKIP  node --test: no app/package.json yet

All checks passed.
> $LASTEXITCODE
0
```

## Unit prices in ap-southeast-1

Source: AWS Pricing Calculator. Date checked:

| Item | Price |
|---|---|
| NAT gateway, per hour | |
| NAT gateway, per GB processed | |
| Application Load Balancer, per hour | |
| Public IPv4 address, per hour | |
| EC2 t3.micro, Linux on-demand, per hour | |
| EC2 t3.small, Linux on-demand, per hour | |

## Repository

URL:
