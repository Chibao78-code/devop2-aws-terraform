# devop2-aws-terraform

A production-style AWS environment built and operated with Terraform: a custom VPC across two Availability Zones, public and private subnets, an Application Load Balancer in front of an Auto Scaling Group of EC2 instances, least-privilege IAM and security groups, remote state with locking, reusable modules for `dev` and `prod`, and a GitHub Actions pipeline with plan review and production approval.

> **Status:** Tasks 1 to 16 are done in code and pass the local checks (`scripts/check.ps1`, with mock providers and no AWS credentials). Nothing has been deployed from this code yet. Every AWS and GitHub step (deployments, drills, settings, pull requests) is the owner's and runs once, on the final code of `main`; the steps are listed in order in [docs/evidence/task-16.md](docs/evidence/task-16.md#owners-checklist-main-steps-in-order). Until then, the evidence files linked below are templates. Task 17 (HTTPS with ACM and a custom domain) is optional and not planned for now, because it needs a paid domain and hosted zone. See the [roadmap](#roadmap).

## Scenario

A small e-commerce company runs its website on one EC2 instance that someone created by hand in the AWS console. When that instance or its Availability Zone fails, the site goes down. Nobody knows exactly how the server is configured, changes go straight to production, and the monthly bill keeps growing.

As the company's DevOps engineer, I am moving the website to an environment that is designed for availability and security, and managed entirely as code.

## Problems this project solves

| # | Problem | Solution | Proof (task) | Evidence |
|---|---|---|---|---|
| 1 | One server or one AZ failure takes the site down | ALB and Auto Scaling Group keep at least two instances in two AZs, with ELB health checks | Terminate an instance: the site stays up and the group replaces it (10) | [Task 10, drill 1](docs/evidence/task-10.md#drill-1-instance-failure) |
| 2 | Traffic spikes overload the server | Target tracking on `ALBRequestCountPerTarget` | A load test scales the group out, then back in (10) | [Task 10, drill 2](docs/evidence/task-10.md#drill-2-scale-out-and-in) |
| 3 | Deployments cause downtime | Instance refresh with 100% minimum and 200% maximum healthy | 0% failed requests during a deploy under load (10) | [Task 10, drill 3](docs/evidence/task-10.md#drill-3-deploy-under-load) |
| 4 | Servers exposed to the internet, SSH open, shared access keys | Private subnets, ALB-only security group, SSM Session Manager, IAM role, IMDSv2, encrypted EBS | No public IPs on instances; Checkov passes (5, 8, 9) | [Task 5](docs/evidence/task-05.md#console-checks-screenshots-or-cli-output), [Task 8](docs/evidence/task-08.md#policy-simulation), [Task 9](docs/evidence/task-09.md#group-and-instances-console-screenshots-or-cli-output) |
| 5 | Manual console changes; nobody knows the real configuration | Everything is code, with drift detection | A console change opens a drift issue (15) | [Task 15](docs/evidence/task-15.md#drift-drill) |
| 6 | No safe place to test changes | `dev` and `prod` built from the same modules with different inputs | The `prod` plan comes from the same code (11) | [Task 11](docs/evidence/task-11.md#prod-plan-and-apply) |
| 7 | State on a laptop; two people apply at the same time | S3 backend with versioning, encryption and native locking | A second concurrent run is blocked (2) | [Task 2](docs/evidence/task-02.md#state-lock) |
| 8 | Changes are not reviewed | Pull requests, CI checks, plan shown in the PR, approval for `prod`, OIDC instead of access keys | The PR shows the plan; `prod` waits for approval (13, 14) | [Task 13](docs/evidence/task-13.md#pull-request-plans), [Task 14](docs/evidence/task-14.md#approval-of-deploy-prod) |
| 9 | Customers report outages before the team knows | CloudWatch alarms that email the team through SNS | Stopping the app triggers an alarm email (12) | [Task 12](docs/evidence/task-12.md#alarm-drill-stop-the-app-on-one-instance) |
| 10 | The bill grows without explanation | Mandatory tags, one NAT gateway in `dev`, AWS Budgets | Budget email; cost grouped by tag (2, 12) | [Task 2](docs/evidence/task-02.md#budget), [Task 12](docs/evidence/task-12.md#cost-allocation-tags) |

## Architecture

The diagram shows one environment and the account-level `bootstrap/` layer. `dev` and `prod` are two copies of the environment, built from the same modules. [docs/architecture.md](docs/architecture.md) has the components by layer, the request, boot, deploy, CI/CD, alarm and drift flows, the security layers and the differences between `dev` and `prod`.

```mermaid
flowchart TB
    user((Customers)) -->|HTTP 80| alb
    subgraph vpc["VPC across two Availability Zones"]
        subgraph pub["Public subnets, one per AZ"]
            alb[Application Load Balancer]
            nat["NAT gateway: 1 in dev, 1 per AZ in prod"]
        end
        subgraph priv["Private subnets, one per AZ"]
            asg["Auto Scaling Group: EC2 instances running the Node.js app on port 3000"]
        end
        s3ep[S3 gateway endpoint]
    end
    subgraph boot["bootstrap: account level, kept between sessions"]
        state[(S3 state bucket)]
        art[(S3 artifacts bucket)]
        sns[SNS topic devop2-alerts]
        kms["KMS key alias/devop2-alerts"]
        budget[AWS Budgets]
        oidc[GitHub OIDC provider]
        roles["CI roles: devop2-ci-plan, devop2-ci-apply-dev, devop2-ci-apply-prod"]
    end
    alb -->|"app port, only from the ALB security group"| asg
    asg -->|"HTTPS: packages, Session Manager"| nat
    asg -->|"download the release"| s3ep --> art
    asg -.->|metrics| cw[CloudWatch alarms]
    cw -->|"ALARM and OK"| sns -->|email| team((Team))
    kms -.->|encrypts| sns
    gha[GitHub Actions] -->|"OIDC token"| oidc --> roles
    roles -->|"state with locking"| state
```

## Modules

Every module has its own README with inputs, outputs and tests (`tests/*.tftest.hcl` with `mock_provider`).

| Module | Purpose |
|---|---|
| [alb](modules/alb/) | Public Application Load Balancer with one HTTP listener on port 80 and one target group with the `/health` check |
| [app-iam](modules/app-iam/) | Instance role and instance profile: Session Manager, and read access to the releases of its own environment only |
| [compute](modules/compute/) | Hardened launch template and Auto Scaling Group in the private subnets, with target tracking scaling and instance refresh |
| [monitoring](modules/monitoring/) | Four CloudWatch alarms per environment that notify the SNS topic on ALARM and on OK |
| [network](modules/network/) | VPC with one public and one private subnet per AZ, an internet gateway, NAT gateways and an S3 gateway endpoint |
| [release](modules/release/) | Zips the app and uploads it to the artifacts bucket, under a key that holds a version computed from the file contents |
| [secure-bucket](modules/secure-bucket/) | S3 bucket hardened for state and artifacts: versioning, SSE-KMS, public access blocked, ACLs disabled, HTTPS only, no access through access points |
| [security](modules/security/) | Two security groups: the internet reaches only the load balancer, and only the load balancer reaches the app |

`bootstrap/` holds the account-level resources and is deployed by hand. `envs/dev` and `envs/prod` only call the modules; they differ in `terraform.tfvars` and the state key.

## Pipelines

| Workflow | Runs on | Jobs |
|---|---|---|
| CI (`.github/workflows/ci.yml`) | Pull requests into `main` | `checks` runs `scripts/check.ps1`; it is the one check that the ruleset of `main` (created by the owner) requires. `plan` plans `dev` and `prod` with the read-only role `devop2-ci-plan` and writes each plan to the job summary |
| CD (`.github/workflows/cd.yml`) | Push to `main`, manual run | `deploy-dev` deploys `dev` while the repository variable `DEV_AUTO_APPLY` is `true`. `plan-prod` plans `prod` with the read-only role and, when the plan has changes, uploads it encrypted, for one day. `deploy-prod` waits for a reviewer in the GitHub environment `prod`, then deploys exactly that plan |
| Drift detection (`.github/workflows/drift.yml`) | Daily at 01:17 UTC (`17 1 * * *`), manual run | `drift` plans `dev` and `prod` and opens or updates the issue `Drift detected: <env>` when the plan has changes |

Every job that calls AWS gets short-lived credentials through the GitHub OIDC token of the job; GitHub stores no AWS access key. The ARNs of the CI roles are repository secrets, because each holds the account ID and GitHub prints the inputs of a step in the public log, where it masks secrets but not variables. A job condition cannot read secrets, so each job is skipped until the owner sets the repository variable `TF_STATE_BUCKET`. The plans of pull requests and of the drift check take no state lock (`-lock=false`), so a cancelled run leaves none behind.

## Tools and versions

Terraform 1.17.3; AWS provider `~> 6.0` (6.75.0 in the lock files), `hashicorp/archive` `~> 2.0` (2.8.1) in `envs/*` and `hashicorp/random` `~> 3.0` (3.9.1) in `bootstrap/`; TFLint 0.66.0 with the AWS ruleset 0.50.0; Checkov 3.4.15; Node.js 24 for the app. CI installs the same tool versions and uses the lock files of the roots. The modules have no lock file in Git, so their tests in CI use the newest provider that the module constraints allow, and pip resolves the dependencies of Checkov on every run.

Run every check locally from the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
```

The script checks that `envs/dev` and `envs/prod` have the same `.tf` files, checks every relative link in the tracked Markdown files, and runs `terraform fmt`, `init`, `validate` and `test` in every Terraform folder, TFLint, Checkov and `node --test` in `app/`. CI runs the same script.

## Roadmap

A ticked task is done in code and passes `scripts/check.ps1`. Its pull request, deployment and evidence are the owner's and wait for the run described in the status line.

- [x] 1. Account hardening, tools, repository skeleton
- [x] 2. Secure state bucket, bootstrap layer, budget
- [x] 3. Network, part 1: VPC, public subnets, `dev` root
- [x] 4. Network, part 2: private subnets, NAT gateway, S3 gateway endpoint
- [x] 5. Security groups
- [x] 6. Application Load Balancer
- [x] 7. Node.js app and versioned release artifact
- [x] 8. IAM role for EC2
- [x] 9. Launch template and Auto Scaling Group
- [x] 10. Scaling, self-healing, zero-downtime deploys
- [x] 11. `prod` environment from the same modules
- [x] 12. Monitoring, alerts, cost allocation tags
- [x] 13. CI for pull requests with OIDC
- [x] 14. CD with production approval
- [x] 15. Drift detection
- [x] 16. Documentation, evidence, cleanup
- [ ] 17. Optional, not planned for now: HTTPS with ACM and a custom domain (needs a paid domain and hosted zone)

## Documentation

- [Architecture](docs/architecture.md): components, flows, security layers, `dev` and `prod` differences
- [Cost estimate](docs/cost-estimate.md): unit prices, cost per hour and per month, cost controls
- [Runbook](docs/runbook.md): sign-in, order of operations, drills, drift, rollback, teardown
- [Architecture decision records](docs/adr/)
- [Evidence](docs/evidence/): the proof for each task, filled in by the owner
- [Learning notes](docs/learning/) (Vietnamese)
- [Conventions](docs/conventions.md): naming, tags, IP plan, workflow
- [Backlog](docs/backlog/) and [QA reviews](docs/qa/)
