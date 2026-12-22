# 7. Accepted Checkov exceptions

- Date: 2026-12-17
- Status: Accepted

## Context

Checkov runs in `scripts/check.ps1` and in the CI `checks` job, and a failed check blocks the pull request. Some checks protect against risks that this project accepts on purpose, usually because the fix costs money that a learning project with a 20 USD monthly budget cannot justify, or because the feature arrives in a later task.

A skipped check that nobody can explain becomes a hidden risk. Every exception therefore needs a reason that a reviewer can challenge.

## Decision

- A check may be skipped only with an inline comment in the resource it applies to: `# checkov:skip=<CHECK_ID>: <reason>`.
- Every skip is listed in the register below, with the compensating control and the condition that removes it.
- This ADR is a register: a pull request that adds or removes a skip updates the table in the same change. Changing the policy itself needs a new ADR.
- No check is skipped globally in `.checkov.yaml`.

## Register

| Check | Resource | Reason | Compensating control | Remove when |
|---|---|---|---|---|
| `CKV_AWS_18` (S3 access logging) | `modules/secure-bucket`: `aws_s3_bucket.this` | Server access logs need a second bucket and grow with every request | CloudTrail management events (free, 90 days) record changes to bucket settings and policies | The account gets a central log bucket |
| `CKV_AWS_144` (S3 cross-region replication) | `modules/secure-bucket`: `aws_s3_bucket.this` | Replication doubles storage and adds transfer cost | Versioning keeps earlier object versions for 90 days | The project needs recovery from the loss of a whole Region |
| `CKV2_AWS_62` (S3 event notifications) | `modules/secure-bucket`: `aws_s3_bucket.this` | Nothing consumes object events from the state or artifacts buckets | None needed | A consumer for object events is added |
| `CKV2_AWS_11` (VPC flow logs) | `modules/network`: `aws_vpc.this` | Flow logs add ingestion and storage charges for vended logs ([VPC Flow Logs pricing](https://docs.aws.amazon.com/vpc/latest/userguide/flow-logs.html#flow-logs-pricing)), and nothing reads them yet | The default security group allows no traffic; CloudTrail management events (free, 90 days) record every change to the network | An incident review needs traffic records, or the account gets central logging |
| `CKV_AWS_260` (ingress from 0.0.0.0/0 to port 80) | `modules/security`: `aws_vpc_security_group_ingress_rule.alb_http` | The public load balancer serves plain HTTP on port 80 until HTTPS arrives; a custom domain and an ACM certificate are needed first | The rule opens TCP 80 only, and only on the load balancer security group; the app security group accepts the app port from the load balancer security group alone, and no rule opens port 22 | Task 17 |
| `CKV2_AWS_5` (security group attached to a resource) | `modules/security`: `aws_security_group.alb`, `aws_security_group.app` | Task 5 creates the groups before the resources that use them. The check passes only when the same scan finds a resource that references the group, and no rule resource counts | The groups hold only the rules in the module; Terraform removes the allow-all egress rule that AWS adds to a new group | Task 6 and Task 9 |

## Consequences

- Reviewers see every accepted risk in one place, with the reason next to it.
- Removing an exception is a planned task, not a forgotten one: the "Remove when" column says what has to change first.
