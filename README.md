# devop2-aws-terraform

A production-style AWS environment built and operated with Terraform: a custom VPC across two Availability Zones, public and private subnets, an Application Load Balancer in front of an Auto Scaling Group of EC2 instances, least-privilege IAM and security groups, remote state with locking, reusable modules for `dev` and `prod`, and a GitHub Actions pipeline with plan review and production approval.

> **Status:** work in progress. Task 1 (repository skeleton) is in progress. See the [roadmap](#roadmap).

## Scenario

A small e-commerce company runs its website on one EC2 instance that someone created by hand in the AWS console. When that instance or its Availability Zone fails, the site goes down. Nobody knows exactly how the server is configured, changes go straight to production, and the monthly bill keeps growing.

As the company's DevOps engineer, I am moving the website to an environment that is designed for availability and security, and managed entirely as code.

## Problems this project solves

| # | Problem | Solution | Proof (task) |
|---|---|---|---|
| 1 | One server or one AZ failure takes the site down | ALB and Auto Scaling Group keep at least two instances in two AZs, with ELB health checks | Terminate an instance: the site stays up and the group replaces it (10) |
| 2 | Traffic spikes overload the server | Target tracking on `ALBRequestCountPerTarget` | A load test scales the group out, then back in (10) |
| 3 | Deployments cause downtime | Instance refresh with 100% minimum and 200% maximum healthy | 0% failed requests during a deploy under load (10) |
| 4 | Servers exposed to the internet, SSH open, shared access keys | Private subnets, ALB-only security group, SSM Session Manager, IAM role, IMDSv2, encrypted EBS | No public IPs on instances; Checkov passes (5, 8, 9) |
| 5 | Manual console changes; nobody knows the real configuration | Everything is code, with drift detection | A console change opens a drift issue (15) |
| 6 | No safe place to test changes | `dev` and `prod` built from the same modules with different inputs | The `prod` plan comes from the same code (11) |
| 7 | State on a laptop; two people apply at the same time | S3 backend with versioning, encryption and native locking | A second concurrent run is blocked (2) |
| 8 | Changes are not reviewed | Pull requests, CI checks, plan shown in the PR, approval for `prod`, OIDC instead of access keys | The PR shows the plan; `prod` waits for approval (13, 14) |
| 9 | Customers report outages before the team knows | CloudWatch alarms that email the team through SNS | Stopping the app triggers an alarm email (12) |
| 10 | The bill grows without explanation | Mandatory tags, one NAT gateway in `dev`, AWS Budgets | Budget email; cost grouped by tag (2, 12) |

## Architecture

```mermaid
flowchart TB
    user((Users)) -->|HTTP 80| alb
    subgraph vpc["VPC across two Availability Zones"]
        subgraph pub["Public subnets: AZ a, AZ b"]
            alb[Application Load Balancer]
            nat[NAT gateway]
        end
        subgraph priv["Private subnets: AZ a, AZ b"]
            asg["Auto Scaling Group: EC2 instances running the Node.js app on port 3000"]
        end
        s3ep[S3 gateway endpoint]
    end
    alb -->|"only from the ALB security group"| asg
    asg -->|"HTTPS: packages, SSM"| nat
    asg -->|"download the release"| s3ep --> art[(S3 artifacts bucket)]
    asg -.->|metrics| cw[CloudWatch alarms] --> sns[SNS email]
    tf["Terraform and GitHub Actions"] -->|"state with locking"| state[(S3 state bucket)]
```

## Roadmap

- [ ] 1. Account hardening, tools, repository skeleton
- [ ] 2. Secure state bucket, bootstrap layer, budget
- [ ] 3. Network, part 1: VPC, public subnets, `dev` root
- [ ] 4. Network, part 2: private subnets, NAT gateway, S3 gateway endpoint
- [ ] 5. Security groups
- [ ] 6. Application Load Balancer
- [ ] 7. Node.js app and versioned release artifact
- [ ] 8. IAM role for EC2
- [ ] 9. Launch template and Auto Scaling Group
- [ ] 10. Scaling, self-healing, zero-downtime deploys
- [ ] 11. `prod` environment from the same modules
- [ ] 12. Monitoring, alerts, cost allocation tags
- [ ] 13. CI for pull requests with OIDC
- [ ] 14. CD with production approval
- [ ] 15. Drift detection
- [ ] 16. Documentation, evidence, cleanup
- [ ] 17. Optional: HTTPS with ACM and a custom domain

## Documentation

- [Conventions](docs/conventions.md): naming, tags, IP plan, workflow
- [Runbook](docs/runbook.md): sign-in, order of operations, teardown
- [Architecture decision records](docs/adr/)
- [Learning notes](docs/learning/) (Vietnamese)
