# Architecture

This document describes the system as the code in this repository defines it. The code is tested with mock providers (`scripts/check.ps1`); the proof that it works in AWS is collected in `docs/evidence/` when the owner deploys it. Every fact below names the file it comes from. A decision and its trade-offs are explained in the ADR that section 8 lists.

## 1. Context

A small e-commerce company runs its website on one EC2 instance that was created by hand in the console. One failed instance or Availability Zone takes the site down, nobody knows the real configuration, changes go straight to production and the bill grows without explanation. The project moves the site to an environment built for availability and security and managed entirely as code. The ten problems that it solves, with the solution and the evidence for each, are in the README section [Problems this project solves](../README.md#problems-this-project-solves).

| # | Problem | Where the solution lives |
|---|---|---|
| 1 | One server or AZ failure takes the site down | `modules/alb`, `modules/compute` (two AZs, ELB health check) |
| 2 | Traffic spikes | `modules/compute`, `aws_autoscaling_policy.this` (target tracking) |
| 3 | Deployments cause downtime | `modules/compute`, `instance_refresh`; `app/src/server.js` (graceful shutdown) |
| 4 | Exposed servers, SSH, shared keys | `modules/network`, `modules/security`, `modules/compute`, `modules/app-iam` |
| 5 | Manual console changes | `.github/workflows/drift.yml` |
| 6 | No safe place to test | `envs/dev` and `envs/prod` with the same `.tf` files |
| 7 | State on a laptop, concurrent runs | `bootstrap/` state bucket, `backend "s3"` with `use_lockfile` |
| 8 | Changes not reviewed | `.github/workflows/ci.yml`, `.github/workflows/cd.yml`, OIDC roles in `bootstrap/` |
| 9 | Customers find outages first | `modules/monitoring`, SNS topic in `bootstrap/` |
| 10 | The bill grows | `bootstrap/` budget and cost allocation tags, `single_nat_gateway` in `envs/dev` |

## 2. Overview

```mermaid
flowchart TB
    user((Customers)) -->|HTTP 80| alb
    subgraph env["One environment: envs/dev or envs/prod"]
        subgraph pub["Public subnets, one per AZ"]
            alb[Application Load Balancer]
            nat[NAT gateways]
        end
        subgraph priv["Private subnets, one per AZ"]
            asg["Auto Scaling Group of app instances"]
        end
        s3ep[S3 gateway endpoint]
        cw[CloudWatch alarms]
    end
    subgraph boot["bootstrap: account level"]
        state[(State bucket)]
        art[(Artifacts bucket)]
        param[SSM parameter with the artifacts bucket name]
        sns[SNS topic devop2-alerts]
        kms[KMS key for the topic]
        budget[Monthly budget]
        oidc[GitHub OIDC provider]
        roles[CI roles and the workload boundary]
    end
    alb -->|app port 3000| asg
    asg -->|HTTPS 443| nat
    asg -->|release download| s3ep --> art
    asg -.-> cw -->|ALARM and OK| sns -->|email| team((Team))
    kms -.-> sns
    gha[GitHub Actions] -->|OIDC token| oidc --> roles
    roles --> state
```

Region `ap-southeast-1`, Availability Zones `ap-southeast-1a` and `ap-southeast-1b` (`envs/dev/terraform.tfvars`, `envs/prod/terraform.tfvars`). The environment roots read the SSM parameter during the plan to find the artifacts bucket (section 3.2).

## 3. Components by layer

### 3.1 Account layer: `bootstrap/`

Deployed by hand, rarely changed, and kept when the environments are torn down (`docs/runbook.md`, "Order of operations"). All resources are in `bootstrap/main.tf` unless noted.

| Resource | Name | Purpose | ADR |
|---|---|---|---|
| `module.state_bucket` (`modules/secure-bucket`) | `devop2-tfstate-<hex>` | Terraform state of `bootstrap/`, `dev` and `prod`, one key each | [0002](adr/0002-s3-state-backend-with-native-locking.md) |
| `module.artifacts_bucket` (`modules/secure-bucket`) | `devop2-artifacts-<hex>` | Release zips of the app, `app/<env>/app-<version>.zip` | [0004](adr/0004-app-packaging-and-deployment.md) |
| `random_id.suffix` | 3 bytes, 6 hex characters | Globally unique bucket names without the account ID | [0002](adr/0002-s3-state-backend-with-native-locking.md) |
| `aws_ssm_parameter.artifacts_bucket_name` | `/devop2/artifacts-bucket-name` | The environments find the artifacts bucket by this name | [0004](adr/0004-app-packaging-and-deployment.md) |
| `aws_kms_key.alerts`, `aws_kms_alias.alerts` | `alias/devop2-alerts` | Customer managed key of the alert topic, rotation on, 7-day deletion window | [0008](adr/0008-alert-topic-encryption.md) |
| `aws_sns_topic.alerts`, `aws_sns_topic_subscription.alert_email` | `devop2-alerts` | One alert topic for every environment, with an email subscription from `TF_VAR_alert_email` | [0008](adr/0008-alert-topic-encryption.md) |
| `aws_budgets_budget.monthly` | `devop2-bootstrap-monthly-budget` | 20 USD per month (`monthly_budget_usd` in `bootstrap/variables.tf`), credits excluded, emails at 80% and 100% actual and 100% forecasted | |
| `aws_ce_cost_allocation_tag.this` | `Project`, `Environment` | Activated only when `activate_cost_allocation_tags` is `true` (default `false`) | |
| `aws_iam_openid_connect_provider.github` | `token.actions.githubusercontent.com` | Lets GitHub Actions exchange its OIDC token for AWS credentials | [0005](adr/0005-github-oidc-for-ci.md) |
| `aws_iam_role.ci_plan` | `devop2-ci-plan` | Read-only plans of pull requests, `plan-prod` and drift | [0005](adr/0005-github-oidc-for-ci.md) |
| `aws_iam_role.ci_apply` | `devop2-ci-apply-dev`, `devop2-ci-apply-prod` | Deployments from CD, one role per environment | [0006](adr/0006-ci-apply-roles-and-plan-encryption.md) |
| `aws_iam_policy.workload_boundary` | `devop2-workload-boundary` | Permissions boundary for every role that a deployment creates | [0006](adr/0006-ci-apply-roles-and-plan-encryption.md) |

The backend block of `bootstrap/terraform.tf` stays commented until the owner moves the bootstrap state into the state bucket (`docs/runbook.md`, "Bootstrap and state migration (Task 2)").

### 3.2 Environment roots: `envs/dev` and `envs/prod`

Each root only calls modules, plus data sources that read what `bootstrap/` and AWS publish (`envs/dev/main.tf`):

- `data "aws_ssm_parameter" "artifacts_bucket"`: the artifacts bucket name from `/devop2/artifacts-bucket-name`;
- `data "aws_iam_policy" "workload_boundary"`: the boundary `devop2-workload-boundary`, passed to `modules/app-iam`;
- `data "aws_ssm_parameter" "ami"`: the latest Amazon Linux 2023 AMI from the public parameter `/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64`;
- `data "aws_sns_topic" "alerts"`: the topic `devop2-alerts`, passed to `modules/monitoring`.

ARNs hold the account ID, so nothing from `bootstrap/` is written into `terraform.tfvars`. `local.tags` (`Project`, `Environment`, `Owner`, `ManagedBy`, `Repository`) feeds the `default_tags` of the provider (`envs/dev/providers.tf`) and the `tags` input of `modules/compute`, because `default_tags` do not reach the instances and volumes that an Auto Scaling Group launches (`docs/conventions.md`, "Tags").

The two roots have the same `.tf` files. They differ only in `terraform.tfvars` and in the backend key in `terraform.tf` (`dev/terraform.tfstate`, `prod/terraform.tfstate`). The step `compare envs (dev, prod)` of `scripts/check.ps1` fails when any other difference appears.

### 3.3 Modules: `modules/`

| Module | Main resources | Used by |
|---|---|---|
| `network` | `aws_vpc.this`, `aws_internet_gateway.this`, `aws_subnet.public` and `aws_subnet.private` keyed by AZ, `aws_eip.nat` and `aws_nat_gateway.this` keyed by the AZs in `local.nat_azs`, one private route table per AZ, `aws_vpc_endpoint.s3` (Gateway), `aws_default_security_group.this` with no rules | `envs/*` |
| `security` | `aws_security_group.alb`, `aws_security_group.app`, one resource per rule | `envs/*` |
| `alb` | `aws_lb.this`, `aws_lb_target_group.app`, `aws_lb_listener.http` | `envs/*` |
| `release` | `data.archive_file.app`, `aws_s3_object.app` | `envs/*` |
| `app-iam` | `aws_iam_role.this`, `aws_iam_instance_profile.this`, the SSM managed policy, the inline policy `read-app-releases`, and the two `*_exclusive` resources | `envs/*` |
| `compute` | `aws_launch_template.this`, `aws_autoscaling_group.this`, `aws_autoscaling_policy.this` | `envs/*` |
| `monitoring` | `aws_cloudwatch_metric_alarm.this` with four keys | `envs/*` |
| `secure-bucket` | `aws_s3_bucket.this` with versioning, encryption, public access block, ownership controls, bucket policy and lifecycle | `bootstrap/` |

Each module README lists its inputs, outputs and tests.

### 3.4 App: `app/`

A Node.js 24 web app with no dependencies (`app/package.json`, `"engines": { "node": ">=24" }`). Every answer is JSON (`app/src/handler.js`):

| Request | Answer |
|---|---|
| `GET /health` | 200 `{"status":"ok"}`, the load balancer health check |
| `GET /` | 200 with `instanceId`, `availabilityZone` and `version` |
| Another path | 404 `{"error":"not found"}` |
| Another method on a known path | 405 |

Settings come from environment variables `PORT` (default 3000), `APP_VERSION` and `IMDS_ENDPOINT` (`app/src/config.js`). The app reads the instance ID and the AZ from IMDSv2 once, before it accepts requests. It keeps idle connections open for 65 seconds, longer than the 60-second idle timeout of the load balancer, and on SIGTERM it stops accepting connections, closes idle ones and lets open requests finish for up to 10 seconds (`app/src/server.js`, `KEEP_ALIVE_TIMEOUT_MS` and `SHUTDOWN_TIMEOUT_MS`). Tests run with `node --test` in `app/`.

### 3.5 CI/CD and checks: `.github/` and `scripts/`

| File | Jobs | AWS role |
|---|---|---|
| `.github/workflows/ci.yml` | `checks`: `scripts/check.ps1`. `plan`: matrix `dev`, `prod` | `plan`: `devop2-ci-plan` |
| `.github/workflows/cd.yml` | `deploy-dev`, `plan-prod`, `deploy-prod` | `devop2-ci-apply-dev`, `devop2-ci-plan`, `devop2-ci-apply-prod` |
| `.github/workflows/drift.yml` | `drift`: matrix `dev`, `prod` | `devop2-ci-plan` |
| `scripts/check.ps1` | compare envs, markdown links, `terraform fmt`, `init`, `validate`, `test`, TFLint, Checkov, `node --test` | none |
| `scripts/loadtest.js` | k6 load test for the drills, profiles `scale` and `deploy` | none |

Every action is pinned to a full commit SHA with the release tag in a comment, and `.github/dependabot.yml` proposes updates.

## 4. Network

Each environment has its own VPC (`modules/network/main.tf`). Subnets, route tables and NAT gateways are keyed by AZ name, so adding or removing an AZ never renumbers the others.

```mermaid
flowchart TB
    igw[Internet gateway]
    subgraph a["AZ ap-southeast-1a"]
        puba[Public subnet a]
        nata[NAT gateway a with Elastic IP]
        priva[Private subnet a]
        rta[Private route table a]
    end
    subgraph b["AZ ap-southeast-1b"]
        pubb[Public subnet b]
        natb[NAT gateway b, prod only]
        privb[Private subnet b]
        rtb[Private route table b]
    end
    s3ep[S3 gateway endpoint]
    puba --> igw
    pubb --> igw
    nata --- puba
    natb --- pubb
    priva --> rta
    privb --> rtb
    rta -->|"0.0.0.0/0"| nata
    rtb -->|"0.0.0.0/0 in prod"| natb
    rtb -.->|"0.0.0.0/0 in dev"| nata
    rta -->|S3 prefix list| s3ep
    rtb -->|S3 prefix list| s3ep
```

- The public route table sends `0.0.0.0/0` to the internet gateway and serves both public subnets. The load balancer and the NAT gateways live there.
- No subnet gives a public IP address at launch (`map_public_ip_on_launch = false`).
- `single_nat_gateway = true` (dev) creates one NAT gateway in the public subnet of `azs[0]`, and both private route tables point to it. `false` (prod) creates one per AZ, and each private route table points to the NAT gateway of its own AZ (`local.nat_azs`, `aws_route.private`). [ADR 0003](adr/0003-nat-gateway-layout.md) explains the trade-off: in dev, the loss of `ap-southeast-1a` cuts the outbound internet access of both private subnets.
- The S3 gateway endpoint is attached to every private route table, so S3 traffic, including the release download, does not go through a NAT gateway.
- `aws_default_security_group.this` takes over the default security group of the VPC and leaves it without rules.

## 5. Flows

### 5.1 A customer request

```mermaid
sequenceDiagram
    participant C as Customer
    participant LB as Load balancer
    participant TG as Target group
    participant I as App instance
    C->>LB: HTTP request on port 80
    LB->>TG: listener http forwards
    TG->>I: request on port 3000 to a healthy target
    I-->>LB: JSON answer
    LB-->>C: JSON answer
```

1. The customer calls the DNS name of the load balancer (output `alb_dns_name`). The security group of the load balancer has one inbound rule, TCP 80 from `0.0.0.0/0` (`modules/security/main.tf`, `aws_vpc_security_group_ingress_rule.alb_http`).
2. The listener `aws_lb_listener.http` on port 80 forwards to the target group `aws_lb_target_group.app`, HTTP on the app port 3000 (`modules/alb/main.tf`). The load balancer drops header fields with invalid names (`drop_invalid_header_fields = true`).
3. Only healthy targets get requests. The health check calls `/health` and expects 200, every 10 seconds with a 5-second timeout; 2 passed or 2 failed checks in a row change the state (`modules/alb/variables.tf`).
4. The load balancer may reach only the app security group on the app port (`alb_to_app`), and the app security group accepts the app port only from the load balancer security group (`app_from_alb`). The instances have no public IP address.
5. The app answers with JSON (section 3.4). Because the app keeps idle connections 65 seconds and the load balancer 60, the load balancer never reuses a connection that the app has just closed, which would give HTTP 502 (`modules/alb/main.tf`, comment on `idle_timeout`).

### 5.2 An instance boot and the artifact download

```mermaid
sequenceDiagram
    participant G as Auto Scaling Group
    participant I as New instance
    participant N as NAT gateway
    participant S as Artifacts bucket
    participant TG as Target group
    G->>I: launch from the latest launch template version
    I->>N: dnf install nodejs24 unzip over HTTPS
    I->>S: aws s3 cp of app/env/app-version.zip through the S3 endpoint
    I->>I: unpack, write app.service, systemctl enable --now app
    TG->>I: GET /health every 10 seconds
    I-->>TG: 200, the target becomes healthy
```

1. The group launches an instance from `aws_launch_template.this` in one of the private subnets: Amazon Linux 2023, the instance profile `devop2-<env>-app`, only the app security group, no public IP address, no key pair, IMDSv2 required with a hop limit of 1, an encrypted gp3 root volume of 8 GiB (`modules/compute/main.tf`; size default in `modules/compute/variables.tf`).
2. cloud-init runs the user data (`modules/compute/templates/user_data.sh.tftpl`) once, as root, with `set -euo pipefail` (`modules/compute/README.md`, "Boot sequence"):
   1. `dnf install -y nodejs24 unzip`. The security group allows TCP 443 out; the request leaves through the NAT gateway, unless the Amazon Linux repositories are reached through the S3 gateway endpoint (to verify, `modules/compute/README.md`, "Cost").
   2. Create the system user `app` without a home directory or login shell.
   3. Download `s3://<artifacts bucket>/<artifact key>` with `aws s3 cp` and the instance role, through the S3 gateway endpoint, with up to 5 attempts 10 seconds apart before the boot fails. The role may read `app/<env>/*` only (`modules/app-iam`, inline policy `read-app-releases`).
   4. Unpack into `/opt/app/<version>` and point `/opt/app/current` at it.
   5. Write `app.service`: `User=app`, `ExecStart=/usr/bin/node-24 /opt/app/current/server.js`, `PORT` and `APP_VERSION`, `Restart=always`, `TimeoutStopSec=30`, sandbox options.
   6. `systemctl enable --now app`.
3. The group registers the instance in the target group. After 2 passed health checks it gets requests. The group acts on a failed health check only after the grace period of 300 seconds (`health_check_grace_period_seconds`), which covers the boot; after that, an instance that the load balancer reports unhealthy is replaced (`health_check_type = "ELB"`).
4. Each step logs to the journal under the tag `devop2-user-data`; `docs/runbook.md`, "Connect to an app instance with Session Manager (Task 9)", shows how to read it.

Where the key comes from: `bootstrap/` writes the artifacts bucket name into `/devop2/artifacts-bucket-name`; the root reads it, `modules/release` uploads the zip under `app/<env>/app-<version>.zip`, and `modules/compute` puts the bucket, the key and the version into the user data.

### 5.3 A deploy through the instance refresh

```mermaid
sequenceDiagram
    participant D as Engineer or CD
    participant R as Release module
    participant LT as Launch template
    participant G as Auto Scaling Group
    participant TG as Target group
    D->>R: plan with a change in app/
    R->>R: new version, new key app/env/app-version.zip
    D->>LT: deploy the plan, new user data, new template version
    LT->>G: launch_template version changes
    G->>G: instance refresh starts, Rolling, 100 to 200 percent
    G->>TG: new instances register and pass the health check
    G->>G: wait the instance warmup of 240 seconds
    G->>TG: old instances deregister, 30 seconds delay
    G->>G: old instances stop, SIGTERM to the app
```

1. A change to a released file in `app/` gives a new version: the first 12 characters of a SHA-256 over one `<path>:<sha256>` line per file (`modules/release/README.md`). Tests, dependencies, dotfiles and logs are excluded.
2. The plan writes the zip into `envs/<env>/build/` and shows a new `aws_s3_object.app` with the new key. `create_before_destroy` uploads the new release before the old object is removed.
3. The new key and version change the user data, so the launch template gets a new version and becomes the default (`update_default_version = true`). The group uses `latest_version`, so its `launch_template` changes, and the provider starts an instance refresh (`modules/compute/main.tf`).
4. The refresh is `Rolling` with a minimum healthy percentage of 100 and a maximum of 200 (`modules/compute/variables.tf`): the group launches the new instances before it terminates the old ones. It waits `instance_warmup_seconds` (240) after each new instance is `InService`. An old instance leaves the target group first and gets the deregistration delay of 30 seconds to finish its requests, then systemd sends SIGTERM and the app shuts down gracefully (section 3.4).
5. Terraform does not wait for the refresh. Its status is in the EC2 console or `aws autoscaling describe-instance-refreshes` (`docs/runbook.md`, "Incident drills (Task 10)", drill 3).

A newer Amazon Linux AMI follows the same path: a new `image_id`, a new template version and a refresh ([ADR 0004](adr/0004-app-packaging-and-deployment.md)). A rollback is a revert pull request that brings back the earlier files, so the earlier version and key, and deploys them the same way (`docs/runbook.md`, "Rollback (Task 16)").

### 5.4 A pull request, a merge and a prod approval

```mermaid
sequenceDiagram
    participant E as Engineer
    participant CI as ci.yml
    participant CD as cd.yml
    participant AWS as AWS STS and the roles
    participant R as Reviewer
    E->>CI: open a pull request into main
    CI->>CI: checks runs scripts/check.ps1
    CI->>AWS: plan dev and prod with the token sub pull_request
    AWS-->>CI: devop2-ci-plan, read-only
    CI-->>E: plans in the job summaries
    E->>CD: merge, push to main
    CD->>AWS: deploy-dev with sub environment dev, if DEV_AUTO_APPLY is true
    CD->>AWS: plan-prod with sub ref refs/heads/main
    CD->>CD: encrypt the prod plan, upload for 1 day
    CD->>R: deploy-prod waits in the environment prod
    R-->>CD: approve
    CD->>AWS: deploy-prod with sub environment prod deploys the saved plan
```

Pull request (`.github/workflows/ci.yml`):

- `checks` runs `scripts/check.ps1` on `ubuntu-26.04` with Terraform 1.17.3, TFLint 0.66.0, Checkov 3.4.15 and Node.js 24. The ruleset of `main`, which the owner creates, requires this check.
- `plan` runs after `checks`, with a matrix of `dev` and `prod`. Only this job has `id-token: write`. Its OIDC token has the subject `<prefix>:pull_request`, one of the two subjects that `devop2-ci-plan` trusts; `<prefix>` is `github_oidc_subject_prefix` in `bootstrap/terraform.tfvars`. The ARN of the role comes from the repository secret `AWS_PLAN_ROLE_ARN`, because the runner prints step inputs in the public log and masks only secrets there. The job masks the account ID, plans with `-lock=false` (it saves nothing, so a cancelled run leaves no lock), replaces every account ID in the plan text with `sed`, writes the plan to the job summary and saves no plan file. It is skipped until the repository variable `TF_STATE_BUCKET` exists, for pull requests from forks, for runs triggered by Dependabot and after a failed `checks`.

Merge (`.github/workflows/cd.yml`, on push to `main` and on a manual run):

- `deploy-dev` runs in the GitHub environment `dev` only while the repository variable `DEV_AUTO_APPLY` is `true`. Its token subject is `<prefix>:environment:dev`, the only subject of `devop2-ci-apply-dev`. It saves a plan and deploys that file.
- `plan-prod` runs without an environment, so it gets `<prefix>:ref:refs/heads/main` and the read-only role. It runs when `deploy-dev` succeeded or was skipped, not when it failed. After a push it skips the plan while the prod state is empty; a manual run plans prod even from an empty state. With `-detailed-exitcode`, exit code 2 means changes. Then it packs `tfplan` and `build/` with `tar`, encrypts the archive with `openssl enc -aes-256-cbc -pbkdf2` and the secret `PLAN_ENCRYPTION_KEY`, and uploads only the encrypted file with `retention-days: 1`.
- `deploy-prod` runs only when `plan-prod` found changes. It runs in the GitHub environment `prod`, which has Required reviewers, so it waits for an approval. Then it gets `<prefix>:environment:prod` and `devop2-ci-apply-prod`, downloads and decrypts the plan and deploys exactly that file. If the state changed after the plan, Terraform refuses the stale plan.
- The concurrency groups `cd-dev` and `cd-prod` never cancel a running deployment. A manual cancel or the 60-minute `timeout-minutes` can, and Terraform cannot stop cleanly then (`docs/runbook.md`, "A deployment job was cancelled or timed out (Task 16)").
- The role ARNs are the repository secrets `AWS_APPLY_DEV_ROLE_ARN`, `AWS_PLAN_ROLE_ARN` and `AWS_APPLY_PROD_ROLE_ARN`; the repository variable `TF_STATE_BUCKET` switches the jobs on, because a job condition cannot read secrets. Every plan and deployment step turns workflow commands off while Terraform prints values read from AWS.

[ADR 0005](adr/0005-github-oidc-for-ci.md) covers OIDC and the plan role, [ADR 0006](adr/0006-ci-apply-roles-and-plan-encryption.md) the deployment roles, the boundary and the encrypted plan. `docs/runbook.md`, "CD deployments (Task 14)", has the one-time setup and the approval steps.

### 5.5 An alarm email

```mermaid
sequenceDiagram
    participant M as CloudWatch metric
    participant A as Alarm
    participant T as SNS topic devop2-alerts
    participant K as KMS key
    participant E as Email subscriber
    M->>A: data points every period
    A->>A: state changes to ALARM
    A->>T: publish, allowed by the topic policy
    T->>K: GenerateDataKey and Decrypt, allowed by the key policy
    T->>E: email
    A->>T: publish again when the state returns to OK
```

- `modules/monitoring` creates four alarms per environment, named `devop2-<env>-low-healthy-hosts`, `-target-5xx`, `-elb-5xx` and `-cpu-high`, on `HealthyHostCount` (below `asg_min_size`), `HTTPCode_Target_5XX_Count`, `HTTPCode_ELB_5XX_Count` and `CPUUtilization` (`modules/monitoring/README.md`, "Alarms", has the thresholds and why the healthy count is watched instead of the unhealthy count). Each alarm has the topic in `alarm_actions` and `ok_actions`.
- The root finds the topic by name (`data "aws_sns_topic" "alerts"`), because its ARN holds the account ID.
- The topic policy lets `cloudwatch.amazonaws.com` publish, and the key policy lets it use the key, both only when `aws:SourceAccount` is this account and `aws:SourceArn` matches the alarms of this account and Region (`bootstrap/main.tf`, `aws_sns_topic.alerts` and `aws_kms_key.alerts`). The AWS managed key `aws/sns` would not work, because its key policy cannot be changed ([ADR 0008](adr/0008-alert-topic-encryption.md)).
- The email subscription must be confirmed by hand once (`docs/runbook.md`, "Alert topic and alarms (Task 12)").

### 5.6 A drift run

```mermaid
flowchart TB
    start["Schedule 17 1 * * * or manual run on main"] --> role[Assume devop2-ci-plan with sub ref refs/heads/main]
    role --> list{terraform state list empty}
    list -->|yes| skip[Summary: skipped, no issue]
    list -->|no| plan["terraform plan -detailed-exitcode"]
    plan -->|exit 0| none[Summary: No drift]
    plan -->|exit 2| issue[Open or comment on the issue Drift detected env]
    plan -->|exit 1| red[Job fails]
```

- `.github/workflows/drift.yml` runs daily at 01:17 UTC and by hand, with one job `drift` and a matrix of `dev` and `prod`. Its permissions are `contents: read`, `id-token: write` and `issues: write`.
- A torn-down environment (empty state) is skipped, so it does not report a full create every day.
- Exit code 2 keeps the job green and opens the issue `Drift detected: <env>`, or adds a comment when that issue is open. The issue holds the plan with every account ID replaced. Only a failure of the check itself makes the job red.
- No step closes an issue; the engineer follows `docs/runbook.md`, "Handling drift (Task 15)", and CloudTrail Event history shows who made the change.
- The plan is a normal plan, so it also reports code on `main` that is not deployed yet and a newer AMI ([ADR 0009](adr/0009-drift-detection.md)). It sees only resources in the state. It takes no state lock (`-lock=false`), so it never blocks a deployment, and a plan that runs during a deployment can report the changes of that deployment.

## 6. Security layers

| Layer | Controls | Where |
|---|---|---|
| Account | The engineer signs in as the IAM user `devop2-admin`, which has MFA and no access key, with temporary credentials from `aws login`, never as root (checklist in `docs/evidence/task-01.md`). CI has no stored AWS key: every job gets credentials of at most 3600 seconds through OIDC. CloudTrail Event history records management events for 90 days. A budget emails at 80% and 100% of the actual and at 100% of the forecasted monthly cost | `docs/evidence/task-01.md`, "Account hardening"; `docs/runbook.md`, "Sign in to AWS from the command line"; `bootstrap/main.tf`, `max_session_duration` and `aws_budgets_budget.monthly` |
| Network | Instances in private subnets without public IP addresses; the internet reaches only the load balancer on TCP 80; the app port accepts only the load balancer security group; instances send only TCP 443 out; no rule opens port 22; the default security group has no rules | `modules/network/main.tf`, `modules/security/main.tf`, `modules/compute/main.tf` (`network_interfaces`) |
| Instance | IMDSv2 required with hop limit 1; encrypted gp3 root volume; no key pair, access through Session Manager; the app runs as the system user `app` with systemd sandbox options; the latest Amazon Linux 2023 AMI at every plan | `modules/compute/main.tf`, `modules/compute/README.md` ("Boot sequence"), `envs/dev/main.tf` (`data "aws_ssm_parameter" "ami"`) |
| Permissions | The app role has `AmazonSSMManagedInstanceCore` and `s3:GetObject` on `app/<env>/*` only, under the permissions boundary `devop2-workload-boundary`, which also allows `kms:Decrypt` through S3 so that the `aws/s3` key policy can decrypt the releases for it. The plan role has `ReadOnlyAccess`, the lock objects, and an explicit Deny on the bootstrap state. The deployment roles have `PowerUserAccess`, IAM limited to `devop2-<env>-*` roles that carry the boundary, Deny statements on the other environment's state and releases, and Deny statements on every bootstrap resource. Every trust policy names exact OIDC subjects with `StringEquals`. `*_exclusive` resources remove policies attached by hand | `modules/app-iam/main.tf`, `bootstrap/main.tf`; ADR 0005 and 0006 |
| Data | Both buckets: versioning, SSE-KMS with `aws/s3` and Bucket Keys, all public access blocked, ACLs disabled, HTTPS only, no request through an S3 access point, noncurrent versions kept 90 days, `prevent_destroy`. The S3 backend sets no `encrypt` argument, so the state and lock objects get the bucket default SSE-KMS with `aws/s3` (with `encrypt = true` the backend would send `AES256`, which overrides it; ADR 0002, "Update 2026-12-24"), and uses a lock file. The alert topic uses a customer managed KMS key. The saved prod plan is encrypted before upload. Emails come from `TF_VAR_*` variables; no state, plan file, email or account ID is committed | `modules/secure-bucket/main.tf`, `modules/secure-bucket/variables.tf`, `envs/*/terraform.tf`, `bootstrap/variables.tf` (`sensitive = true`), `.github/workflows/cd.yml`, `docs/conventions.md` ("Terraform rules") |
| Process | Every change goes through a pull request with the check `checks` (fmt, validate, tests, TFLint, Checkov). Every Checkov exception has an inline reason and a row in ADR 0007. prod deploys only after a reviewer approves. Drift detection runs daily. Actions are pinned to commit SHAs | `.github/workflows/ci.yml`, `.github/workflows/cd.yml`, `.github/workflows/drift.yml`, `.checkov.yaml`, [ADR 0007](adr/0007-checkov-exceptions.md) |

## 7. Differences between dev and prod

The `.tf` files are the same; these inputs differ. Values from `envs/dev/terraform.tfvars`, `envs/prod/terraform.tfvars` and `envs/*/terraform.tf`, matching `docs/conventions.md`, "Environments and IP plan".

| Input | dev | prod | Why |
|---|---|---|---|
| `vpc_cidr` | `10.10.0.0/16` | `10.20.0.0/16` | Ranges never overlap, so the VPCs can be connected later |
| `public_subnet_cidrs` | `10.10.0.0/24`, `10.10.1.0/24` | `10.20.0.0/24`, `10.20.1.0/24` | |
| `private_subnet_cidrs` | `10.10.10.0/24`, `10.10.11.0/24` | `10.20.10.0/24`, `10.20.11.0/24` | |
| `single_nat_gateway` | `true`: 1 NAT gateway | `false`: 1 per AZ, 2 in total | Cost against AZ independence ([ADR 0003](adr/0003-nat-gateway-layout.md)) |
| `instance_type` | `t3.micro` | `t3.small` | |
| `asg_min_size` / `asg_max_size` | 2 / 4 | 2 / 6 | `max_size` must be at least twice `min_size` for the instance refresh |
| `requests_per_target` | 60 | 500 | A small load test makes dev scale out |
| `alb_deletion_protection` | `false` | `true` | dev is torn down every session; prod needs "Tear down prod (Task 11)" in `docs/runbook.md` |
| `app_port` | 3000 | 3000 | |
| Backend `key` | `dev/terraform.tfstate` | `prod/terraform.tfstate` | One state per environment |

A full plan of the final code from an empty state counts 43 resources in dev and 45 in prod, with the mock provider: the second NAT gateway and its Elastic IP (`docs/evidence/task-16.md`, "Resource counts"). The hourly cost is about 0.128 USD in dev and 0.218 USD in prod (`docs/cost-estimate.md`, section 2).

## 8. Decisions

| ADR | Decision | Applies to |
|---|---|---|
| [0001](adr/0001-record-architecture-decisions.md) | Record significant decisions as ADRs | `docs/adr/` |
| [0002](adr/0002-s3-state-backend-with-native-locking.md) | State in S3 with native locking (`use_lockfile`), one key per layer | `bootstrap/`, `envs/*/terraform.tf` |
| [0003](adr/0003-nat-gateway-layout.md) | One shared NAT gateway in dev, one per AZ in prod | `modules/network`, `envs/*/terraform.tfvars` |
| [0004](adr/0004-app-packaging-and-deployment.md) | A content-versioned zip on S3, downloaded at boot, rolled out by instance refresh; the latest AL2023 AMI | `modules/release`, `modules/compute`, `bootstrap/` |
| [0005](adr/0005-github-oidc-for-ci.md) | GitHub Actions gets AWS credentials through OIDC; the read-only plan role | `bootstrap/`, `.github/workflows/ci.yml` |
| [0006](adr/0006-ci-apply-roles-and-plan-encryption.md) | Deployment roles with a permissions boundary and bootstrap protection; an encrypted, approved prod plan | `bootstrap/`, `modules/app-iam`, `.github/workflows/cd.yml` |
| [0007](adr/0007-checkov-exceptions.md) | Register of accepted Checkov exceptions | Inline `checkov:skip` comments |
| [0008](adr/0008-alert-topic-encryption.md) | Encrypt the alert topic with a customer managed KMS key | `bootstrap/` |
| [0009](adr/0009-drift-detection.md) | Daily drift plan with one open issue per environment | `.github/workflows/drift.yml` |

## 9. Known limits

- The load balancer serves plain HTTP on port 80. HTTPS with ACM and a custom domain is Task 17, which is optional and not planned for now; its Checkov skips stay in ADR 0007.
- dev and prod share one AWS account. The deployment role of dev cannot touch the IAM roles, the state or the releases of prod, but `PowerUserAccess` lets it change other prod resources (ADR 0006, "Consequences").
- In dev, the loss of `ap-southeast-1a` cuts the outbound internet access of both private subnets (ADR 0003).
- Drift detection sees only resources in the state; a resource created by hand is not reported (ADR 0009).
- No load balancer access logs, S3 access logs, VPC flow logs or AWS WAF, to stay within the budget (ADR 0007).
