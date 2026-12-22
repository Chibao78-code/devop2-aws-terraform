# Evidence: Task 6 - Application Load Balancer

Mask the 12-digit account ID (for example `1234********`) before committing this file. The DNS name of the load balancer does not contain the account ID. The ARNs of the load balancer, the listener and the target group do, and the console shows them on the details pages.

## Local checks

Paste the Summary section of the last full run on this branch (no `-Skip*` switches). Run it again before you open the pull request.

```text
> powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1
(paste the Summary section)
```

- [ ] The Summary has PASS lines for `terraform test (modules/alb)`, `terraform test (envs/dev)` and `checkov`

The full run reads `.checkov.yaml`, whose `quiet: true` hides passed checks. Run Checkov once inside the module folder, where that file is not read, to list every check with its result and every skip with its reason:

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\modules\alb"
> checkov -d . --framework terraform
(paste the "Passed checks, Failed checks, Skipped checks" line and every SKIPPED entry with its suppress comment)
```

- [ ] `Failed checks: 0`
- [ ] Every skip added in this task has a row in `docs/adr/0007-checkov-exceptions.md`, with the same reason
- [ ] The rows for plain HTTP say "Remove when: Task 17"

## dev plan and apply

`envs/dev/backend.hcl` holds the name of the state bucket, as one line: `bucket = "<state bucket name>"`. Git ignores this file (`.gitignore`), so it is created once on each machine and never committed.

```text
> Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
> terraform init -backend-config=backend.hcl
(paste the "Terraform has been successfully initialized!" line)

> terraform plan -out=tfplan
(paste the "Plan:" line)
(Expected numbers: see docs/learning/task-06.md)

> terraform apply tfplan
(paste the "Apply complete!" line)

> terraform output alb_dns_name
(paste the DNS name)
```

## HTTP check

```text
> $alb = terraform output -raw alb_dns_name
> curl.exe -i "http://$alb/"
(paste the status line and the response headers)
```

- [ ] The status is 503. The target group has no registered targets yet, and the load balancer answers 503 in that case ([ALB troubleshooting](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html), "HTTP 503").

If `curl.exe` reports that it could not resolve the host, wait a minute and run it again.

## Console checks (screenshots or CLI output)

EC2 console, **Load balancers**, `devop2-dev-alb`:

- [ ] Type Application, scheme Internet-facing, state Active, IP address type IPv4
- [ ] **Network mapping**: `ap-southeast-1a` with the subnet `devop2-dev-public-ap-southeast-1a`, and `ap-southeast-1b` with `devop2-dev-public-ap-southeast-1b`
- [ ] **Security**: only the load balancer security group from Task 5
- [ ] **Attributes**: deletion protection Off, drop invalid header fields On, idle timeout 60 seconds
- [ ] **Listeners and rules**: one listener, HTTP:80, default action Forward to `devop2-dev-app`

EC2 console, **Target groups**, `devop2-dev-app`:

- [ ] Target type Instance, protocol HTTP, port 3000, VPC `devop2-dev-vpc`
- [ ] **Health checks**: protocol HTTP, path `/health`, port Traffic port, success codes 200
- [ ] **Attributes**: deregistration delay 30 seconds
- [ ] **Targets**: no registered targets

Both resources:

- [ ] Tags include `Project = devop2`, `Environment = dev` and `ManagedBy = terraform`

## Destroy at the end of the session

The load balancer, its public IPv4 addresses and the NAT gateway from Task 4 are billed per hour (see "Cost note"). Run this in `envs/dev` when the checks are done (`docs/runbook.md`, "End-of-session checklist"):

```text
> terraform destroy
(paste the "Destroy complete!" line)
```

- [ ] EC2 console, **Load balancers**: `devop2-dev-alb` is gone
- [ ] VPC console, **NAT gateways**: no NAT gateway in the Available state
- [ ] VPC console, **Elastic IPs**: no address with the tag `Project = devop2`

## Cost note

Source: `docs/cost-estimate.md`, section 1 (`ap-southeast-1`, on-demand, USD). Date checked: 2026-12-17.

| Item | Price (USD) |
|---|---|
| Application Load Balancer, per hour | 0.0252 |
| Application Load Balancer, per LCU-hour | 0.008 |
| Public IPv4 address, in use, per hour | 0.005 |
| NAT gateway, per hour | 0.059 |
| NAT gateway, per GB processed | 0.059 |

dev with one NAT gateway, its Elastic IP, the load balancer and two load balancer addresses (at least one per AZ; the real number is on the console, to verify): 0.059 + 0.005 + 0.0252 + 2 x 0.005 = 0.0992 USD per hour, plus LCU and NAT data charges.

## Pull request

URL:

- [ ] Job `checks` is green
- [ ] The description contains `Closes #<issue>`
