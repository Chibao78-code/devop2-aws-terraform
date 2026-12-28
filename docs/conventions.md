# Conventions

Rules that every change in this repository follows. TFLint, Checkov and `scripts/check.ps1` enforce most of them automatically.

## Naming

| Item | Pattern | Example |
|---|---|---|
| AWS resource names | `devop2-<env>-<component>` | `devop2-dev-alb` |
| S3 buckets | `devop2-<purpose>-<random hex>` (no account ID in the name) | `devop2-tfstate-a1b2c3` |
| Terraform labels | snake_case nouns without the resource type; `this` or `main` when a module has one resource of that type, or a noun that names the purpose when it says more (for example `aws_eip.nat`, `aws_vpc_endpoint.s3`) | `aws_lb.this`, `aws_subnet.public` |
| Variables and outputs | snake_case; numbers carry their unit | `health_check_interval_seconds` |
| Git branches | `task-NN-short-name` | `task-03-network-public` |
| Commit messages | [Conventional Commits](https://www.conventionalcommits.org/) | `feat(network): add public subnets` |

`<env>` is `dev` or `prod`. Account-level resources use `bootstrap` as the environment.

## Tags

Every provider block sets these `default_tags`:

| Tag | Value |
|---|---|
| `Project` | `devop2` |
| `Environment` | `bootstrap`, `dev` or `prod` |
| `Owner` | `var.owner` |
| `ManagedBy` | `terraform` |
| `Repository` | `var.repository_url` |

`default_tags` do not reach EC2 instances and volumes launched by an Auto Scaling Group. The launch template sets the same tags through `tag_specifications`.

## Environments and IP plan

Region: `ap-southeast-1`. Availability Zones: `ap-southeast-1a` and `ap-southeast-1b`, passed in through `terraform.tfvars`.

| | dev | prod |
|---|---|---|
| VPC CIDR | 10.10.0.0/16 | 10.20.0.0/16 |
| Public subnets | 10.10.0.0/24, 10.10.1.0/24 | 10.20.0.0/24, 10.20.1.0/24 |
| Private subnets | 10.10.10.0/24, 10.10.11.0/24 | 10.20.10.0/24, 10.20.11.0/24 |
| NAT gateways | 1 (shared) | 1 per AZ |
| Instance type | t3.micro | t3.small |
| Auto Scaling min / max | 2 / 4 | 2 / 6 |
| Scaling target (requests per instance per minute) | 60 | 500 |
| ALB deletion protection | off | on |
| App port | 3000 | 3000 |

The VPC ranges never overlap, so the environments can be peered or connected later without renumbering.

## Repository layout

```
app/                Node.js app (no dependencies) and its tests
bootstrap/          account-level resources, applied by hand
modules/<name>/     reusable modules
envs/dev, envs/prod environment roots that only call modules
scripts/            check.ps1 (quality gates), loadtest.js (k6)
docs/               conventions, runbook, adr/, evidence/, learning/
.github/workflows/  CI and CD pipelines
```

## Module layout

Every module in `modules/` contains:

- `main.tf`: resources and data sources
- `variables.tf`: every variable has `type` and `description`
- `outputs.tf`: every output has `description`
- `versions.tf`: `required_version = ">= 1.11"` and `aws = ">= 6.0, < 7.0"`
- `README.md`: purpose, inputs, outputs, example
- `tests/*.tftest.hcl`: tests that run with `mock_provider` and need no AWS credentials

## Terraform rules

- Install Terraform 1.17.3. Roots (`bootstrap/`, `envs/*`) require `~> 1.17`; modules require `>= 1.11`.
- AWS provider `~> 6.0` in roots. Commit each root's `.terraform.lock.hcl` with hashes for `windows_amd64` and `linux_amd64`. Module lock files are not committed.
- Run `terraform fmt` before every commit. VS Code formats on save.
- Write IAM and bucket policies with `jsonencode()`, so tests can read them.
- Use `for_each` keyed by a stable name (for example the AZ) for resources that have an identity. Use `count` only for on/off switches.
- Pass Availability Zones in as variables instead of reading them from a data source, so module tests run without AWS.
- Never commit secrets, state files, plan files, email addresses or account IDs. Emails come from `TF_VAR_*` environment variables. CI role ARNs live in GitHub repository secrets, because GitHub prints the inputs of every step, and variables unmasked, in the public job logs.
- A skipped Checkov check needs an inline comment, `# checkov:skip=<CHECK_ID>: <reason>`, and an entry in the exceptions ADR.

## Workflow

1. Create a branch `task-NN-short-name` from `main`.
2. Write the tests first and watch them fail.
3. Write the code until the tests pass, and wire it into an environment root.
4. Run `scripts/check.ps1` and `terraform plan`.
5. Apply in `dev`, verify, and save the proof in `docs/evidence/`.
6. Open a pull request. CI must pass before merging.
7. Destroy billable environments at the end of the session.

## Line endings

All text files use LF. `.gitattributes` enforces it in Git, and `.editorconfig` and `.vscode/settings.json` enforce it in the editor. Bash scripts with CRLF line endings fail on Linux.
