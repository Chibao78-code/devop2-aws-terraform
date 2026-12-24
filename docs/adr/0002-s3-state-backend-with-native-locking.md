# 2. Store Terraform state in S3 with native locking

- Date: 2026-12-17
- Status: Accepted

## Context

Terraform state maps every resource in the configuration to a real AWS object. It also holds attribute values in plain text, which can include secrets. Today the company keeps state on one laptop: nobody else can run Terraform, a lost laptop loses the state, and two people running `apply` at the same time can corrupt it.

The state store must:

- be shared by engineers and by GitHub Actions;
- allow only one write at a time;
- keep earlier versions, so a bad apply or a corrupted state can be rolled back;
- be encrypted, private, and reachable only over TLS;
- cost close to nothing.

## Decision

- Use the `s3` backend with one bucket per account, created by the `bootstrap/` layer with `modules/secure-bucket`: versioning, SSE-KMS with the AWS managed key, all public access blocked, ACLs disabled, a bucket policy that denies requests without TLS, and `prevent_destroy`.
- Lock with `use_lockfile = true`. Terraform writes a `<key>.tflock` object next to the state with a conditional write, and a second run fails with "Error acquiring the state lock".
- Set `encrypt = true` in every backend block.
- Use one state key per layer: `bootstrap/terraform.tfstate`, `dev/terraform.tfstate`, `prod/terraform.tfstate`. An error in one layer cannot overwrite another layer's state.
- Name the bucket `devop2-tfstate-<6 hex characters>`. The random suffix makes the name globally unique without putting the account ID in a public repository.
- Apply `bootstrap/` once with local state, because the bucket cannot store its own state before it exists. Then add the `backend "s3"` block and run `terraform init -migrate-state`.

## Consequences

- State is shared, locked, versioned and encrypted. A broken state can be restored from an earlier object version.
- The bootstrap layer has a one-time manual migration step, documented in the runbook.
- Deleting the bucket takes deliberate work: remove `prevent_destroy` in a reviewed change, migrate the bootstrap state back to local, and empty every object version.
- Anyone who runs Terraform needs `s3:ListBucket` on the bucket, `s3:GetObject` and `s3:PutObject` on the state key, and `s3:GetObject`, `s3:PutObject` and `s3:DeleteObject` on the `.tflock` key. The CI roles in Tasks 13 and 14 are scoped to these permissions.

## Alternatives considered

| Option | Why not |
|---|---|
| S3 with DynamoDB locking | HashiCorp marks DynamoDB-based locking as deprecated, to be removed in a future minor version. It also adds a table to create, secure and pay for. |
| HCP Terraform | Team features cost money, and the state would live with a third party. In December 2026 HashiCorp suspended HCP Terraform after unauthorized access (HCSEC-2026-64). Keeping state in our own account keeps control, and the audit trail, with us. |
| Local state | Cannot be shared with CI or other engineers, has no lock across machines, and is lost with the laptop. |

## References

- [Terraform S3 backend](https://developer.hashicorp.com/terraform/language/backend/s3): `use_lockfile`, DynamoDB deprecation, required IAM permissions
- [HCSEC-2026-64: Security Update Regarding HashiCorp CI Systems](https://discuss.hashicorp.com/t/hcsec-2026-64-security-update-regarding-hashicorp-ci-systems/78875)

## Update 2026-12-24

The decision "Set `encrypt = true` in every backend block" is withdrawn; the rest of this ADR stands. With `encrypt = true` and no `kms_key_id`, the Terraform 1.17 backend sends `x-amz-server-side-encryption: AES256` with every state and lock object (source of Terraform v1.17.3, `internal/backend/remote-state/s3/client.go`, `put()` and `lockWithFile()`, read 2026-12-24). That header overrides the bucket default, so the state would be stored with SSE-S3 instead of the SSE-KMS with the AWS managed key and Bucket Keys that this ADR describes. The backend blocks of `bootstrap/`, `envs/dev` and `envs/prod` now set no encryption argument, and S3 encrypts the state and lock objects with the bucket default. A `kms_key_id` was not chosen, because it would put a key ARN, which holds the account ID, into the backend configuration. `app/test/backend-config.test.js` checks that no backend block sets `encrypt` or `kms_key_id`.
