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
| `CKV2_AWS_5` (security group attached to a resource) | `modules/security`: `aws_security_group.alb`, `aws_security_group.app` | The check passes only when the same scan finds a resource that references the group, and no rule resource counts. `alb`: the load balancer in `modules/alb` uses the group since Task 6, but the group ID reaches it from the output of `modules/security` into the input of `modules/alb`. Checkov 3.4.15 follows an ID from a resource into a module input, but not from one module's output into another module's input (QA reproduction, `docs/qa/review-task-06.md`, section 2.4). With the skip removed, the scan at the repository root still reported `module.security.aws_security_group.alb` (2026-12-22), so this is a false positive that comes from scanning each module on its own. `app`: nothing uses the group until the launch template of Task 9, which receives the ID the same way, from module output to module input | The groups hold only the rules in the module; Terraform removes the allow-all egress rule that AWS adds to a new group. The dev root tests check that the load balancer gets exactly the load balancer group (`envs/dev/tests/dev.tftest.hcl`, run `alb_uses_public_subnets_and_alb_security_group`) | `alb`: Checkov follows security group IDs from a module output into another module's input. `app`: retry after Task 9; most likely the skip stays with the same reason as `alb` |
| `CKV_AWS_2` (load balancer listener uses HTTPS) | `modules/alb`: `aws_lb_listener.http` | The load balancer serves plain HTTP on port 80 until HTTPS arrives; a custom domain and an ACM certificate are needed first | Only port 80 is open on the load balancer security group; the app is reachable only through the load balancer | Task 17 |
| `CKV_AWS_103` (listener uses at least TLS 1.2) | `modules/alb`: `aws_lb_listener.http` | The TLS policy applies to an HTTPS listener, and the only listener uses plain HTTP until HTTPS arrives | As for `CKV_AWS_2` | Task 17 |
| `CKV2_AWS_20` (load balancer redirects HTTP to HTTPS) | `modules/alb`: `aws_lb.this` | A redirect needs an HTTPS listener to send clients to, which needs a custom domain and an ACM certificate | As for `CKV_AWS_2` | Task 17 |
| `CKV_AWS_91` (load balancer access logs) | `modules/alb`: `aws_lb.this` | Access logs need a second bucket with a bucket policy for Elastic Load Balancing, and grow with every request | The load balancer metrics in CloudWatch (request count, 5XX counts, unhealthy hosts) and the alarms of Task 12; CloudTrail management events (free, 90 days) record changes to the load balancer | The project needs per-request records, for example for an incident review, or the account gets a central log bucket |
| `CKV2_AWS_28` (public load balancer protected by AWS WAF) | `modules/alb`: `aws_lb.this` | A web ACL has a monthly charge: 5 USD per web ACL and 1 USD per rule per month through 2027-01-31, then 0.01 USD per hour per protected resource (about 7.30 USD per month), plus 0.60 USD per million requests ([AWS WAF pricing](https://aws.amazon.com/waf/pricing/), checked 2026-12-22). That is a large share of the 20 USD budget | Only TCP 80 is open on the load balancer; invalid header fields are dropped (`drop_invalid_header_fields`); desync mitigation stays at the default `defensive` mode (`CKV_AWS_328` passes); the app has no login or data entry yet | The site handles customer data or logins, or the budget allows it |
| `CKV_AWS_150` (load balancer deletion protection) | `modules/alb`: `aws_lb.this` | dev and prod differ on purpose: dev turns deletion protection off so that the environment can be torn down at the end of each session; prod turns it on (Task 11). The skip sits in the module, so it also covers prod | `enable_deletion_protection` follows the `deletion_protection` input, which has no default; the dev root test checks `false` (`envs/dev/tests/dev.tftest.hcl`, run `dev_alb`) and the prod root test checks `true` (Task 11) | Not planned while dev is torn down every session |
| `CKV_AWS_378` (target group does not use HTTP) | `modules/alb`: `aws_lb_target_group.app` | TLS ends at the load balancer. The hop from the load balancer to the instances stays inside the VPC, and TLS on the instances would need a certificate on every instance. Not planned, even after Task 17 | The app security group accepts the app port only from the load balancer security group; the instances have no public IP address (Task 9) | Not planned; revisit if a compliance rule asks for encryption in transit inside the VPC |
| `CKV2_AWS_34` (SSM parameter encrypted) | `bootstrap`: `aws_ssm_parameter.artifacts_bucket_name` | The value is the name of the artifacts bucket, not a secret. A `SecureString` would hide the name in every plan and add a KMS decrypt to every read by the environments | Access to the bucket is controlled by IAM and the bucket policy, not by keeping its name secret; the bucket blocks all public access and allows only HTTPS (`modules/secure-bucket`); CloudTrail management events (free, 90 days) record changes to the parameter | The parameter holds a secret; then it becomes a `SecureString` |

## Consequences

- Reviewers see every accepted risk in one place, with the reason next to it.
- Removing an exception is a planned task, not a forgotten one: the "Remove when" column says what has to change first.
