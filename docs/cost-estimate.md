# Cost estimate

Status: draft. Sections 1 to 3, 5 and 6 are complete; sections 4 and 7 wait for the owner's numbers from Cost Explorer. The status changes from draft when those two tables are filled in. Every price has a source and the date it was checked; "to verify" marks a price that nobody has checked.

- Region: `ap-southeast-1` (Asia Pacific, Singapore)
- Pricing model: on-demand, Linux, USD, before tax
- Dates checked: 2026-12-17 for the first ten rows of section 1, 2026-12-22 for the KMS rows

## 1. Unit prices

| Item | Unit | Price (USD) | Source | Date checked |
|---|---|---|---|---|
| NAT gateway | per hour | 0.059 | https://b0.p.awsstatic.com/pricing/2.0/meteredUnitMaps/ec2/USD/current/natgateway.json ("Hourly charge for NAT Gateways"; data file of https://aws.amazon.com/vpc/pricing/) | 2026-12-17 |
| NAT gateway | per GB processed | 0.059 | Same file ("Charge for per GB data processed by NatGateways") | 2026-12-17 |
| Application Load Balancer | per hour | 0.0252 | https://b0.p.awsstatic.com/pricing/2.0/meteredUnitMaps/elb/USD/current/elb.json ("Application Load Balancer Hours"; data file of https://aws.amazon.com/elasticloadbalancing/pricing/) | 2026-12-17 |
| Application Load Balancer | per LCU-hour | 0.008 | Same file ("Application Load Balancer LCU Hours") | 2026-12-17 |
| Public IPv4 address, in use | per hour | 0.005 | https://b0.p.awsstatic.com/pricing/2.0/meteredUnitMaps/vpc/USD/current/vpc.json ("Hourly charge for In use Public IPv4 Addresses", Asia Pacific (Singapore)); also https://aws.amazon.com/vpc/pricing/ | 2026-12-17 |
| EC2 t3.micro, Linux | per hour | 0.0132 | https://b0.p.awsstatic.com/pricing/2.0/meteredUnitMaps/ec2/USD/current/ec2-ondemand-without-sec-sel/Asia%20Pacific%20(Singapore)/Linux/index.json (key "t3 micro Asia Pacific Singapore Linux"; data file of https://aws.amazon.com/ec2/pricing/on-demand/) | 2026-12-17 |
| EC2 t3.small, Linux | per hour | 0.0264 | Same file (key "t3 small Asia Pacific Singapore Linux") | 2026-12-17 |
| EBS gp3 storage | per GB-month | 0.096 | https://b0.p.awsstatic.com/pricing/2.0/meteredUnitMaps/ec2/USD/current/ebs.json ("Storage General Purpose gp3 GB Mo"; data file of https://aws.amazon.com/ebs/pricing/) | 2026-12-17 |
| CloudWatch alarm, standard resolution | per alarm-month | 0.10 | https://b0.p.awsstatic.com/pricing/2.0/meteredUnitMaps/cloudwatch/USD/current/cloudwatch.json ("Alarm Standard"; data file of https://aws.amazon.com/cloudwatch/pricing/) | 2026-12-17 |
| S3 Standard storage, first 50 TB | per GB-month | 0.025 | https://b0.p.awsstatic.com/pricing/2.0/meteredUnitMaps/s3/USD/current/s3-standard.json ("Standard Storage First 50 TB per GB Mo"; data file of https://aws.amazon.com/s3/pricing/) | 2026-12-17 |
| KMS customer managed key | per key-month, prorated by the hour | 1.00 | https://aws.amazon.com/kms/pricing/ ("Key storage") | 2026-12-22 |
| KMS key rotation | per key-month, added at each of the first two rotations; later rotations add nothing | 1.00 | Same page ("Key storage") | 2026-12-22 |
| KMS key scheduled for deletion | per key-month | 0.00 | Same page ("You are not charged for the following") | 2026-12-22 |
| KMS requests | first 20,000 per month, across all Regions | 0.00 | Same page ("Free tier"); above it, the examples on the page use 0.03 per 10,000 requests | 2026-12-22 |

## 2. Hourly cost of each environment while running

A full environment since Task 12: the network with its NAT gateways, the load balancer, two instances with their root volumes, and the four CloudWatch alarms. The Auto Scaling group runs `min_size` = 2 instances when there is no load (`envs/*/terraform.tfvars`). The root volume is 8 GiB of gp3 (`root_volume_size_gib`, default of `modules/compute`). The load balancer gets one public IPv4 address per AZ; whether it uses more when it scales is to verify.

### dev

| Item | Quantity | USD per hour |
|---|---|---|
| NAT gateway | 1 x 0.059 | 0.0590 |
| Public IPv4 address of the NAT gateway | 1 x 0.005 | 0.0050 |
| Application Load Balancer | 1 x 0.0252 | 0.0252 |
| Public IPv4 addresses of the load balancer | 2 x 0.005 | 0.0100 |
| EC2 t3.micro | 2 x 0.0132 | 0.0264 |
| EBS gp3, 2 x 8 GB | 16 x 0.096 / 730 | 0.0021 |
| **Total** | | **0.1277, about 0.128** |

### prod

| Item | Quantity | USD per hour |
|---|---|---|
| NAT gateways, one per AZ (ADR 0003) | 2 x 0.059 | 0.1180 |
| Public IPv4 addresses of the NAT gateways | 2 x 0.005 | 0.0100 |
| Application Load Balancer | 1 x 0.0252 | 0.0252 |
| Public IPv4 addresses of the load balancer | 2 x 0.005 | 0.0100 |
| EC2 t3.small | 2 x 0.0264 | 0.0528 |
| EBS gp3, 2 x 8 GB | 16 x 0.096 / 730 | 0.0021 |
| **Total** | | **0.2181, about 0.218** |

The four CloudWatch alarms of each environment are billed per alarm-month (4 x 0.10 = 0.40 USD per month while they exist). Whether CloudWatch prorates them by the hour is to verify, so they are listed in section 3 and left out of the hourly totals.

A scale-out adds instances and their volumes for the time they run: one more t3.micro with its volume adds about 0.0143 USD per hour in dev, one more t3.small about 0.0275 in prod. An instance refresh doubles the instances for a few minutes (Task 10).

The network of Task 3 alone (VPC, subnets, internet gateway, route tables) has no hourly charge. The NAT gateway arrives in Task 4 (0.064 USD per hour with its address), the load balancer in Task 6, the instances in Task 9.

## 3. Monthly cost if left running 24/7 (730 hours)

| | dev | prod |
|---|---|---|
| Hourly items of section 2, x 730 | 93.22 | 159.22 |
| CloudWatch alarms of the environment, 4 x 0.10 | 0.40 | 0.40 |
| **Environment per month** | **about 93.6** | **about 159.6** |

Both are far above the budget of 20 USD per month, which is why every billable environment is torn down at the end of each session (`docs/runbook.md`, "End-of-session checklist").

`bootstrap/` stays between sessions and after the project:

| Item | USD per month | Source |
|---|---|---|
| KMS key of the alert topic (ADR 0008) | 1.00 in the first year, 2.00 in the second, 3.00 from the third, because of the automatic rotation | Section 1 |
| State and artifacts buckets: a few MB of state, release zips and their noncurrent versions | below 0.01 at 0.025 per GB-month | Section 1 |
| S3 requests of plans and deployments | a few cents at most (to verify on https://aws.amazon.com/s3/pricing/) | to verify |
| SSM parameter `/devop2/artifacts-bucket-name`, standard tier | to verify (https://aws.amazon.com/systems-manager/pricing/) | to verify |
| SNS topic `devop2-alerts` and its email subscription | to verify (https://aws.amazon.com/sns/pricing/) | to verify |
| AWS Budgets, one budget | to verify (https://aws.amazon.com/aws-cost-management/aws-budgets/pricing/) | to verify |
| IAM roles, OIDC provider, CloudTrail Event history | no charge expected (to verify for IAM; Event history is free, CloudTrail User Guide) | to verify |
| **bootstrap per month** | **about 1.01 in the first year**, plus the items marked to verify | |

## 4. Expected total project cost

The real cost comes from Cost Explorer, grouped by the tag `Environment`. The owner fills in the table; the numbers are USD, before credits.

How to read it (Billing and Cost Management console, **Cost Explorer**):

1. Date range: the months of the project. Granularity: **Monthly**.
2. **Group by**: **Tag**, `Environment`.
3. **Filters**: **Tag** `Project` = `devop2`. Leave out credits: **Charge type**, exclude **Credit** (filter and value names to verify in the console; the budget also excludes credits, `include_credit = false` in `bootstrap/main.tf`).
4. Costs from before the tags were activated as cost allocation tags (Task 12) show under "No tag key"; activation applies from then on, not to earlier costs (to verify on the first report). The `Project` filter of step 3 leaves those untagged costs out, so read the column "No tag key" and the column "Total before credits" from a second report with the same grouping and no `Project` filter. Cost Explorer shows the cost of a day on the next day (to verify).
5. Copy the totals below. Mask nothing: these numbers hold no account ID.

| Month | bootstrap | dev | prod | No tag key | Total before credits | Credits used | Charged |
|---|---|---|---|---|---|---|---|
| | | | | | | | |
| | | | | | | | |
| **Project total** | | | | | | | |

Expected, for comparison: the total is the sum of the sessions of section 7 plus about 1.01 USD per month for `bootstrap/`. For example, 10 full dev sessions of 8 hours and 3 prod sessions of 2 hours over two months give 10 x 1.02 + 3 x 0.44 + 2 x 1.01 = about 13.5 USD. This example is an assumption about the number of sessions, not a measurement.

## 5. Cost controls in the project

| Control | Where | Effect |
|---|---|---|
| AWS Budgets, 20 USD per month, credits excluded, emails at 80% and at 100% of the actual cost and at 100% of the forecast | `bootstrap/main.tf`, `aws_budgets_budget.monthly` (Task 2) | The owner hears about the cost while promotional credits still pay for it. AWS needs about 5 weeks of usage data before it sends forecast alerts, so in a new account the 100% actual alert is the one that reports the cost passing the budget ([best practices for AWS Budgets](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-best-practices.html), "Setting budget alerts", read 2026-12-24) |
| One NAT gateway in dev, shared by both AZs | `envs/dev/terraform.tfvars`, `single_nat_gateway = true`; ADR 0003 | 0.064 USD per hour less than one per AZ |
| S3 gateway endpoint for the private subnets | `modules/network`, `aws_vpc_endpoint.s3` (Task 4) | No charge for the endpoint; release downloads and other S3 traffic skip the NAT data processing charge of 0.059 USD per GB |
| Teardown at the end of every session; only `bootstrap/` stays | `docs/runbook.md`, "End-of-session checklist" and "Tear down prod (Task 11)" | An environment bills only for the hours of a session |
| `DEV_AUTO_APPLY` off by default | `.github/workflows/cd.yml`; ADR 0006 | A merge after the teardown does not rebuild dev |
| Cost allocation tags `Project` and `Environment` | `bootstrap/main.tf`, `aws_ce_cost_allocation_tag.this` (Task 12) | Cost Explorer groups the cost by environment (section 4) |
| Basic monitoring only | `modules/compute`, launch template `monitoring { enabled = false }`; group metrics at one-minute granularity have no charge | No detailed monitoring charge |
| Small instances and volumes | t3.micro in dev, t3.small in prod, 8 GiB gp3 root volumes | The lowest compute cost that runs the app |
| No load balancer or S3 access logs, no AWS WAF, no VPC flow logs, no cross-region replication | ADR 0007 (`CKV_AWS_91`, `CKV_AWS_18`, `CKV2_AWS_28`, `CKV2_AWS_11`, `CKV_AWS_144`) | No log storage, ingestion or web ACL charges |
| Noncurrent object versions expire after 90 days | `modules/secure-bucket`, `noncurrent_version_expiration_days` | The buckets do not grow without limit |
| The AWS managed key `aws/s3` with an S3 Bucket Key for the buckets, one customer managed key for the whole account | `modules/secure-bucket`; ADR 0008 | No key charge for the buckets; one key of 1 USD per month instead of one per environment |
| CloudTrail Event history instead of a trail | `docs/runbook.md`, "Handling drift (Task 15)" | Who changed what, for 90 days, at no charge |

## 6. What is not included

- Load balancer capacity units (LCU), 0.008 USD per LCU-hour (section 1). They depend on new connections, active connections, processed bytes and rule evaluations; a load test (Task 10) uses more than a quiet session.
- NAT gateway data processing, 0.059 USD per GB (section 1): packages from `dnf` and Session Manager traffic. Release downloads go through the S3 gateway endpoint.
- Data transfer: to the internet, and across AZs in dev, where the instances of `ap-southeast-1b` reach the NAT gateway of `ap-southeast-1a` (ADR 0003). Prices to verify on https://aws.amazon.com/ec2/pricing/on-demand/.
- S3 requests, and KMS requests beyond the 20,000 free requests per month (section 1).
- SNS email notifications (to verify on https://aws.amazon.com/sns/pricing/).
- The two CloudWatch alarms that AWS creates for each target tracking policy (`modules/compute`); whether they are billed like the four alarms of `modules/monitoring` is to verify.
- Extra instances during a scale-out or an instance refresh (section 2).
- GitHub Actions: standard runners for a public repository are expected to be free (to verify on the GitHub Actions billing page).
- The domain and the Route 53 hosted zone of Task 17, which is not part of this round.
- Tax.

## 7. Comparison with the plan

The estimate per session type comes from section 2. The owner fills in the real cost from Cost Explorer (section 4, daily granularity for the day of the session) and the reason for each difference, for example LCU charges during a load test, NAT data processing, a teardown later than planned, or an extra prod session.

| Session type | What runs | Estimate per hour (USD) | Planned length | Estimate per session (USD) | Real per session (USD) | Reason for the difference |
|---|---|---|---|---|---|---|
| Network only (Task 3) | VPC, subnets, internet gateway, route tables | 0.0000 | any | 0.00 | | |
| Private network (Task 4) | + 1 NAT gateway with its address | 0.0640 | 2 hours | 0.13 | | |
| Load balancer (Tasks 5 and 6) | + load balancer with 2 addresses | 0.0992 | 2 hours | 0.20 | | |
| Full dev (Tasks 7 to 10, 12, 15) | + 2 t3.micro with 8 GB each | 0.1277 | 8 hours | 1.02 | | |
| Full prod (Tasks 11 and 14) | prod as in section 2 | 0.2181 | 2 hours | 0.44 | | |
| Between sessions | `bootstrap/` only | about 1.01 per month | per month | 1.01 | | |
