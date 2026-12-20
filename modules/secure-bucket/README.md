# secure-bucket

An S3 bucket hardened for Terraform state and release artifacts.

| Setting | Value | Why |
|---|---|---|
| Versioning | Enabled | A bad apply or a deleted object can be rolled back to an earlier version |
| Default encryption | SSE-KMS with the AWS managed key `aws/s3`, S3 Bucket Keys on | Encrypted at rest at no key cost; Bucket Keys cut KMS request charges |
| Public access block | All four settings on | The bucket and its objects can never become public |
| Object ownership | `BucketOwnerEnforced` | ACLs are disabled; access is controlled by IAM and the bucket policy only |
| Bucket policy | Deny every request where `aws:SecureTransport` is `false` | Data never travels over plain HTTP |
| Lifecycle | Expire noncurrent versions after `noncurrent_version_expiration_days`; abort incomplete multipart uploads after 7 days | Old versions and abandoned uploads do not grow the bill forever |
| `prevent_destroy` | On | `terraform destroy` cannot delete the bucket by accident |

## Usage

```hcl
module "state_bucket" {
  source = "../modules/secure-bucket"

  name = "devop2-tfstate-${random_id.suffix.hex}"
}
```

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name` | `string` | | Bucket name: 3-63 lowercase letters, numbers and hyphens, no reserved prefix or suffix |
| `noncurrent_version_expiration_days` | `number` | `90` | Days S3 keeps a version after it stops being current |

## Outputs

| Name | Description |
|---|---|
| `id` | Name of the bucket, which is also its ID |
| `arn` | ARN of the bucket |

## Accepted Checkov exceptions

Recorded in [ADR 0007](../../docs/adr/0007-checkov-exceptions.md):

- `CKV_AWS_18`: access logging
- `CKV_AWS_144`: cross-region replication
- `CKV2_AWS_62`: event notifications

## Deleting the bucket

`prevent_destroy` blocks deletion on purpose. To remove a bucket created with this module, remove the `lifecycle` block in a reviewed change, empty every object version, and then destroy. The runbook describes the order for the bootstrap layer.

## Tests

```powershell
terraform init -backend=false
terraform test
```

The tests use `mock_provider "aws"` and need no AWS credentials.
