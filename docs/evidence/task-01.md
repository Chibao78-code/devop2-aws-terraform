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

Source: the price data behind the official AWS pricing pages ([VPC](https://aws.amazon.com/vpc/pricing/), [Elastic Load Balancing](https://aws.amazon.com/elasticloadbalancing/pricing/), [EC2 On-Demand](https://aws.amazon.com/ec2/pricing/on-demand/)). Date checked: 2026-12-17.

| Item | Price (USD) |
|---|---|
| NAT gateway, per hour | 0.059 |
| NAT gateway, per GB processed | 0.059 |
| Application Load Balancer, per hour | 0.0252 |
| Public IPv4 address, per hour | 0.005 |
| EC2 t3.micro, Linux on-demand, per hour | 0.0132 |
| EC2 t3.small, Linux on-demand, per hour | 0.0264 |

## Repository

URL: https://github.com/Chibao78-code/devop2-aws-terraform
