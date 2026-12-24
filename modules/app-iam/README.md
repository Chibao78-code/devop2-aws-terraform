# app-iam

IAM role and instance profile for the app instances. An instance with the instance profile gets temporary credentials for the role from the instance metadata service, so no access key is stored on it. The role allows two things only: Session Manager instead of SSH, and downloading the releases of its own environment from the artifacts bucket. A dev instance cannot read prod releases, and no instance can write to the bucket.

| Resource | Setting | Why |
|---|---|---|
| `data.aws_partition.current` | | The ARNs use `arn:<partition>:`, so the module works in every AWS partition |
| `aws_iam_role.this` | Name `<name_prefix>-app`; trust policy with one statement: `Allow`, principal `{"Service": "ec2.amazonaws.com"}`, action `sts:AssumeRole`; `permissions_boundary = var.permissions_boundary_arn` | Only the EC2 service can assume the role, for an instance that has the instance profile. With `null` the role has no boundary |
| `aws_iam_role_policy_attachment.ssm` | `arn:<partition>:iam::aws:policy/AmazonSSMManagedInstanceCore` | Lets the SSM Agent register the instance and open Session Manager sessions ([AWS managed policy reference](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/AmazonSSMManagedInstanceCore.html), ARN checked 2026-12-22) |
| `aws_iam_role_policy.artifacts` | Inline policy `read-app-releases` with one statement: `Allow`, action `s3:GetObject`, resource `arn:<partition>:s3:::<artifacts_bucket_name>/app/<environment>/*` | The release keys are `app/<environment>/app-<version>.zip` (`modules/release`). The only wildcard is the last character |
| `aws_iam_instance_profile.this` | Name `<name_prefix>-app`, with the role | The launch template refers to the instance profile, not to the role (Task 9) |
| `aws_iam_role_policy_attachments_exclusive.this` | `role_name` of the role; `policy_arns` = the ARN of `aws_iam_role_policy_attachment.ssm` | The role keeps exactly this list of managed policies (see "Policies attached by hand") |
| `aws_iam_role_policies_exclusive.this` | `role_name` of the role; `policy_names` = the name of `aws_iam_role_policy.artifacts` | The role keeps exactly this list of inline policies |

Both policies are written with `jsonencode()`, so the tests read them as objects.

## Policies attached by hand

The two `*_exclusive` resources make Terraform the only owner of the policy lists of the role. When someone attaches another managed policy or adds an inline policy in the console:

- the next `terraform plan` shows an update of `aws_iam_role_policy_attachments_exclusive.this` or `aws_iam_role_policies_exclusive.this`, with the extra policy in the diff, so a drift check sees it;
- the next deployment removes the extra policy from the role.

Removing these resources from the code only stops this control: the provider detaches nothing when they are deleted ([`aws_iam_role_policy_attachments_exclusive`](https://registry.terraform.io/providers/hashicorp/aws/6.75.0/docs/resources/iam_role_policy_attachments_exclusive), [`aws_iam_role_policies_exclusive`](https://registry.terraform.io/providers/hashicorp/aws/6.75.0/docs/resources/iam_role_policies_exclusive), provider documentation v6.75.0, read 2026-12-22). A policy attached by hand stays on the role until the next deployment, so the control does not prevent the change; it reports and reverts it.

## Permissions that the role does not have, and what follows

- **No `s3:ListBucket`.** The instance knows the exact key from its user data, so it never lists the bucket. Without `s3:ListBucket`, S3 answers a request for a missing key with `403 Access Denied` instead of `404 Not Found` ([S3 API reference, GetObject, "Permissions"](https://docs.aws.amazon.com/AmazonS3/latest/API/API_GetObject.html), read 2026-12-22). When a download fails with 403 in Task 9, first check that the key exists, then the permissions.
- **No `kms:Decrypt` in the role policies.** The bucket encrypts every object with SSE-KMS and the AWS managed key `aws/s3`. The key policy of an AWS managed key allows every principal in the account to use the key, but only for requests that come through the service that created it: the statement has the principal `{"AWS": "*"}` with the conditions `kms:CallerAccount` and `kms:ViaService` ([AWS KMS condition keys](https://docs.aws.amazon.com/kms/latest/developerguide/conditions-kms.html), sections `kms:CallerAccount` and `kms:ViaService`, read 2026-12-22). A download through S3 meets both conditions. The role carries the permissions boundary `devop2-workload-boundary`, and a role with a boundary has only the permissions that the boundary also allows ([permissions boundaries for IAM entities](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_boundaries.html)). The boundary therefore has a statement that allows `kms:Decrypt` on the keys of the account and Region, only with `kms:ViaService = s3.<region>.amazonaws.com` and `kms:CallerAccount = <account>` (`bootstrap/main.tf`, statement `DecryptReleasesThroughS3`). It grants nothing by itself; it only keeps the boundary from capping the key policy grant. The S3 GetObject reference says that an SSE-KMS download needs `kms:Decrypt` "in IAM identity-based policies and AWS KMS key policies", so whether the key policy grant is enough is not proven yet: the first real download checks it (`journalctl -t devop2-user-data` on an instance, `docs/runbook.md`). If that download fails with a KMS `AccessDenied`, add the same `kms:Decrypt` statement to `read-app-releases`; the boundary already allows it, so that change stays in this module.
- **No `s3:PutObject` or `s3:DeleteObject`.** A compromised instance cannot replace a release.

## Usage

```hcl
data "aws_ssm_parameter" "artifacts_bucket" {
  name = "/devop2/artifacts-bucket-name"
}

data "aws_iam_policy" "workload_boundary" {
  name = "devop2-workload-boundary"
}

module "app_iam" {
  source = "../../modules/app-iam"

  name_prefix              = "devop2-dev"
  environment              = "dev"
  artifacts_bucket_name    = data.aws_ssm_parameter.artifacts_bucket.insecure_value
  permissions_boundary_arn = data.aws_iam_policy.workload_boundary.arn
}
```

Since Task 14 the roots pass the permissions boundary `devop2-workload-boundary`, which `bootstrap/` creates. The deployment roles of CI may create `devop2-<env>-*` roles only with that boundary, so a deployment from CI fails if the boundary is missing. The boundary allows exactly the actions of `AmazonSSMManagedInstanceCore`, `s3:GetObject` on `app/*` of the artifacts bucket, and `kms:Decrypt` through S3 on the keys of the account, so the role keeps the permissions described above.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | | Prefix of the role and instance profile names. 1 to 60 characters from letters, digits and `+ = , . @ _ -`, so that `<name_prefix>-app` fits the 64-character limit of IAM role names |
| `environment` | `string` | | `dev` or `prod`. The role reads only `app/<environment>/*` |
| `artifacts_bucket_name` | `string` | | Name of the artifacts bucket. Must be an S3 bucket name, so no wildcard or slash can widen the policy |
| `permissions_boundary_arn` | `string` | `null` | ARN of one IAM managed policy (`arn:<partition>:iam::<account or aws>:policy/<optional path/><name>`) used as the permissions boundary, or `null`. Wildcards such as `policy/*` are rejected |

## Outputs

| Name | Description |
|---|---|
| `role_name` | Name of the role, `<name_prefix>-app` |
| `role_arn` | ARN of the role. Contains the account ID: do not commit it or paste it unmasked |
| `instance_profile_name` | Name of the instance profile, `<name_prefix>-app`. Used by the launch template (Task 9). The output waits for the managed and inline policies of the role, so an instance never boots with a role that cannot yet download its release |
| `instance_profile_arn` | ARN of the instance profile. Contains the account ID |
| `artifacts_read_arn` | Resource of the inline policy statement. Root module tests read it to check which bucket and prefix reach the module |
| `permissions_boundary_arn` | Permissions boundary of the role, read from the role, or `null`. Root module tests read it (Task 14). Contains the account ID |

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
- that the exclusive lists hold exactly `AmazonSSMManagedInstanceCore` and `read-app-releases`, for the app role;
- the inline policy: one statement, `Allow`, the single action `s3:GetObject`, the single resource `arn:aws:s3:::<bucket>/app/dev/*`, and `app/prod/*` for `environment = "prod"`;
- that no action or principal has a wildcard, and that the resource has one wildcard, at the end after `/app/dev/`;
- no permissions boundary by default, and the given ARN when it is set, also in the `permissions_boundary_arn` output;
- the instance profile name and its role, and the outputs;
- that the ARNs follow the partition of the provider (`aws-cn` with `override_data`);
- that an unknown environment, an invalid bucket name or one with a path, a prefix of 61 characters or with a space, an empty prefix, and a boundary that is not a policy ARN or holds a wildcard are rejected, and that a prefix of 60 characters and a boundary under a policy path are accepted.

`tests/app_iam_edge_cases.tftest.hcl` (written by QA, `docs/qa/review-task-08.md`, section 5.2) adds edge cases: the trailing slash of the prefix and the single wildcard for prod, the instance profile name limit, environment and bucket name forms, and boundary ARNs in another partition or with a short account ID.

A test cannot see policies that someone attaches outside Terraform. The exclusive resources make the next plan show them (see "Policies attached by hand"), and the IAM console check in the evidence file covers the state right after the deployment.
