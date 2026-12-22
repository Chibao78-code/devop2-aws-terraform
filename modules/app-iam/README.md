# app-iam

IAM role and instance profile for the app instances. An instance with the instance profile gets temporary credentials for the role from the instance metadata service, so no access key is stored on it. The role allows two things only: Session Manager instead of SSH, and downloading the releases of its own environment from the artifacts bucket. A dev instance cannot read prod releases, and no instance can write to the bucket.

| Resource | Setting | Why |
|---|---|---|
| `data.aws_partition.current` | | The ARNs use `arn:<partition>:`, so the module works in every AWS partition |
| `aws_iam_role.this` | Name `<name_prefix>-app`; trust policy with one statement: `Allow`, principal `{"Service": "ec2.amazonaws.com"}`, action `sts:AssumeRole`; `permissions_boundary = var.permissions_boundary_arn` | Only the EC2 service can assume the role, for an instance that has the instance profile. With `null` the role has no boundary |
| `aws_iam_role_policy_attachment.ssm` | `arn:<partition>:iam::aws:policy/AmazonSSMManagedInstanceCore` | Lets the SSM Agent register the instance and open Session Manager sessions ([AWS managed policy reference](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/AmazonSSMManagedInstanceCore.html), ARN checked 2026-12-22) |
| `aws_iam_role_policy.artifacts` | Inline policy `read-app-releases` with one statement: `Allow`, action `s3:GetObject`, resource `arn:<partition>:s3:::<artifacts_bucket_name>/app/<environment>/*` | The release keys are `app/<environment>/app-<version>.zip` (`modules/release`). The only wildcard is the last character |
| `aws_iam_instance_profile.this` | Name `<name_prefix>-app`, with the role | The launch template refers to the instance profile, not to the role (Task 9) |

Both policies are written with `jsonencode()`, so the tests read them as objects.

## Permissions that the role does not have, and what follows

- **No `s3:ListBucket`.** The instance knows the exact key from its user data, so it never lists the bucket. Without `s3:ListBucket`, S3 answers a request for a missing key with `403 Access Denied` instead of `404 Not Found` ([S3 API reference, GetObject, "Permissions"](https://docs.aws.amazon.com/AmazonS3/latest/API/API_GetObject.html), read 2026-12-22). When a download fails with 403 in Task 9, first check that the key exists, then the permissions.
- **No `kms:Decrypt`.** The bucket encrypts every object with SSE-KMS and the AWS managed key `aws/s3`. The key policy of an AWS managed key allows every principal in the account to use the key, but only for requests that come through the service that created it: the statement has the principal `{"AWS": "*"}` with the conditions `kms:CallerAccount` and `kms:ViaService` ([AWS KMS condition keys](https://docs.aws.amazon.com/kms/latest/developerguide/conditions-kms.html), sections `kms:CallerAccount` and `kms:ViaService`, read 2026-12-22). A download through S3 meets both conditions. The S3 GetObject reference says that an SSE-KMS download needs `kms:Decrypt` "in IAM identity-based policies and AWS KMS key policies", so this is not proven yet: the first real download in Task 9 checks it. If that download fails with a KMS error, add `kms:Decrypt` on the key, limited with `kms:ViaService = s3.<region>.amazonaws.com`.
- **No `s3:PutObject` or `s3:DeleteObject`.** A compromised instance cannot replace a release.

## Usage

```hcl
data "aws_ssm_parameter" "artifacts_bucket" {
  name = "/devop2/artifacts-bucket-name"
}

module "app_iam" {
  source = "../../modules/app-iam"

  name_prefix           = "devop2-dev"
  environment           = "dev"
  artifacts_bucket_name = data.aws_ssm_parameter.artifacts_bucket.insecure_value
}
```

Task 14 creates a permissions boundary and passes its ARN in `permissions_boundary_arn`; until then the roots leave it out.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | | Prefix of the role and instance profile names. 1 to 60 characters from letters, digits and `+ = , . @ _ -`, so that `<name_prefix>-app` fits the 64-character limit of IAM role names |
| `environment` | `string` | | `dev` or `prod`. The role reads only `app/<environment>/*` |
| `artifacts_bucket_name` | `string` | | Name of the artifacts bucket. Must be an S3 bucket name, so no wildcard or slash can widen the policy |
| `permissions_boundary_arn` | `string` | `null` | ARN of an IAM managed policy (`arn:<partition>:iam::<account or aws>:policy/<name>`) used as the permissions boundary, or `null` |

## Outputs

| Name | Description |
|---|---|
| `role_name` | Name of the role, `<name_prefix>-app` |
| `role_arn` | ARN of the role. Contains the account ID: do not commit it or paste it unmasked |
| `instance_profile_name` | Name of the instance profile, `<name_prefix>-app`. Used by the launch template (Task 9) |
| `instance_profile_arn` | ARN of the instance profile. Contains the account ID |
| `artifacts_read_arn` | Resource of the inline policy statement. Root module tests read it to check which bucket and prefix reach the module |

## Cost

IAM roles, policies and instance profiles have no charge. The IAM policy simulator has no charge either.

## Accepted Checkov exceptions

None. Checkov 3.4.15 reports no failed check on this module.

## Tests

```powershell
terraform init -backend=false
terraform test
```

The tests use `mock_provider "aws"` with `partition = "aws"` and need no AWS credentials. `tests/app_iam.tftest.hcl` checks:

- the role name and the trust policy: one statement, `Allow`, `sts:AssumeRole`, the principal `{"Service": "ec2.amazonaws.com"}` and no other key such as `Condition` or `NotPrincipal`;
- the ARN of the managed policy and that it is attached to the role;
- the inline policy: one statement, `Allow`, the single action `s3:GetObject`, the single resource `arn:aws:s3:::<bucket>/app/dev/*`, and `app/prod/*` for `environment = "prod"`;
- that no action or principal has a wildcard, and that the resource has one wildcard, at the end after `/app/dev/`;
- no permissions boundary by default, and the given ARN when it is set;
- the instance profile name and its role, and the outputs;
- that the ARNs follow the partition of the provider (`aws-cn` with `override_data`);
- that an unknown environment, an invalid bucket name or one with a path, a prefix of 61 characters or with a space, an empty prefix, and a boundary that is not a policy ARN are rejected, and that a prefix of 60 characters is accepted.

The module has one `aws_iam_role_policy_attachment` and one `aws_iam_role_policy`, so a test cannot count attached policies beyond these resources. A policy that someone attaches by hand in the console is a separate object that `terraform plan` does not report; the IAM console check in the evidence file covers it.
