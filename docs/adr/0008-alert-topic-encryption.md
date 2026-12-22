# 8. Encrypt the alert topic with a customer managed KMS key

- Date: 2026-12-22
- Status: Accepted

## Context

The CloudWatch alarms of every environment (Task 12) notify one SNS topic, `devop2-alerts`, in `bootstrap/`, and the topic emails the team. Checkov expects an SNS topic to be encrypted at rest (`CKV_AWS_26`), and the project encrypts the state and artifacts buckets as well (`modules/secure-bucket`).

SNS encrypts a topic with an AWS KMS key. A service that publishes to an encrypted topic needs `kms:GenerateDataKey*` and `kms:Decrypt` on that key. CloudWatch alarms can use the key only when its key policy allows the service principal `cloudwatch.amazonaws.com`. The AWS managed key `alias/aws/sns` does not work, because nobody can change its key policy; an alarm that notifies a topic encrypted with it fails with "CloudWatch Alarms does not have authorization to access the SNS topic encryption key" ([AWS re:Post, CloudWatch alarm with an encrypted SNS topic](https://repost.aws/knowledge-center/cloudwatch-configure-alarm-sns), read 2026-12-22).

Prices ([AWS KMS pricing](https://aws.amazon.com/kms/pricing/), read 2026-12-22):

- A customer managed key costs 1 USD per month, prorated by the hour.
- Automatic rotation adds 1 USD per month at the first rotation (after one year) and another 1 USD at the second; later rotations add nothing. So the key costs 1 USD per month in its first year, 2 USD in the second and 3 USD from the third.
- A key that is scheduled for deletion costs nothing.
- The first 20,000 requests per month are free. Alarm notifications use a few requests per state change.

The project budget is 20 USD per month. `bootstrap/` is kept between sessions, so the key is billed every month.

## Decision

- `bootstrap/` creates `aws_kms_key.alerts`, a symmetric customer managed key with automatic rotation on and a deletion window of 7 days, and the alias `alias/devop2-alerts`.
- The key policy, written with `jsonencode()`, has two statements:
  - the account (`arn:<partition>:iam::<account>:root`, with the account ID from `data "aws_caller_identity"`) gets `kms:*`, so IAM policies of the account decide who manages the key. Without this statement nobody could manage or delete the key;
  - `cloudwatch.amazonaws.com` gets `kms:Decrypt` and `kms:GenerateDataKey*`, only when `aws:SourceAccount` is this account and `aws:SourceArn` matches `arn:<partition>:cloudwatch:<region>:<account>:alarm:*`, so another account cannot make CloudWatch use the key (confused deputy).
- `aws_sns_topic.alerts` uses the key (`kms_master_key_id`) and has a topic policy with one statement: `cloudwatch.amazonaws.com` may `sns:Publish` to the topic, with the same two conditions. This follows the re:Post article above. It replaces the default topic policy, which allows every principal of the owner account; principals of this account keep their access through IAM policies.
- The environments find the topic by name (`data "aws_sns_topic"`), because its ARN contains the account ID.

## Consequences

- 1 USD per month for the key from the first deployment of `bootstrap/` (2 USD after one year, 3 USD after two, because of rotation). The key stays when the environments are torn down.
- If the key is ever removed, AWS waits 7 days before it deletes it. A key that waits for deletion cannot be used, so CloudWatch can no longer publish to the topic. Removing the key from `bootstrap/` and deploying the change schedules the deletion, and so does the KMS console (**Key actions**, **Schedule key deletion**). The deletion can be cancelled during the 7 days, and the key costs nothing while it waits. A cancelled deletion leaves the key disabled, so it must be enabled again before CloudWatch can publish ([AWS CLI reference, `cancel-key-deletion`](https://docs.aws.amazon.com/cli/latest/reference/kms/cancel-key-deletion.html), read 2026-12-22). `docs/runbook.md`, "Delete the alerts key (Task 16)", has the steps.
- A wrong key policy or topic policy breaks every alarm notification without an error in Terraform. The alarm drill of Task 12 proves the path: the alarm history must show `Successfully executed action arn:aws:sns:...`.
- The email subscription must be confirmed by hand; Terraform cannot click the link.

## Alternatives considered

- **AWS managed key `alias/aws/sns`.** No monthly charge, but CloudWatch alarms cannot publish to a topic encrypted with it, because its key policy cannot be changed. Rejected: the alerts would never arrive.
- **No encryption, with a Checkov skip of `CKV_AWS_26`.** Free, and the alert messages hold no customer data: alarm names, metric values and ARNs. The owner chose the key instead, so that every store of the project is encrypted and no new Checkov exception is needed. Rejected.
- **One key per environment.** Each environment would pay 1 USD per month for a key, and the topic would have to move into each environment. Rejected: one topic for the account is enough, and `bootstrap/` already holds the account-level resources.
