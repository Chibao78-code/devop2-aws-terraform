# QA review: Task 4 (private subnets, NAT gateways and S3 gateway endpoint)

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Date | 2026-12-21 |
| Branch | `task-04-network-private`, compared with `task-02-test-gaps` at `4c75d9f` |
| Commits reviewed | `30e256a` to `1010485` (section 1.1). HEAD was `1010485` and the working tree was clean when the review started. |
| Reviewed against | `docs/backlog/task-04.md` (Scope, Acceptance criteria); issue "Task 04" in `scripts/create-task-issues.ps1`; `docs/plan.md` section 4 (Task 4) and section 3.3; `docs/conventions.md`; the tech lead's decisions in the assignment |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked); TFLint 0.66.0 with ruleset AWS 0.50.0; Checkov 3.4.15 |

Line numbers refer to the files at `1010485`. The two QA test files are referred to at `ec39581`.

Severity scale, as in `docs/qa/review-task-02.md`:

- **blocker**: wrong or insecure behavior, or a broken quality gate. Fix before the Task 4 pull request merges or before anything is applied.
- **major**: a requirement from the backlog, the plan or the conventions is missing or unproven. Fix before Task 4 is marked done.
- **minor**: a gap in tests, validation or documentation with low risk. Fix in Task 4 if it is cheap.
- **info**: an observation or a question. No change required.

## Summary

- No blocker and no major finding. Each of the four acceptance criteria that `terraform test` can check has a passing run. The code follows every decision in the assignment: zonal public NAT gateways, the Region from `data.aws_region.current.region`, AZ names as `for_each` keys, the Name tags `<prefix>-private-<az>`, `<prefix>-nat-<az>` and `<prefix>-s3`, NAT gateways that loop over `aws_eip.nat`, and `connectivity_type = "public"`.
- `scripts/check.ps1` exits 0 before and after the QA tests: 16 PASS and 1 SKIP (no app yet). Checkov reports 33 passed, 0 failed and 4 skipped. `CKV2_AWS_19` passes for the Elastic IP in the module scan and in the dev scan, without a skip.
- The plan sizes in the learning note are right: `20 to add` from an empty state, and `11 to add` on top of the 9 Task 3 resources. Both plans have `0 to change, 0 to destroy`.
- QA added 7 runs in 2 files (`5cc2a86`, `2eccaf5`, `ec39581`). They close 4 test gaps: the order of the list outputs when `azs` is not sorted, a hard-coded Region in the endpoint service name, the dev root passing `single_nat_gateway` to the module, and the public subnet CIDR validation.
- Open items: 2 minor findings and 4 info findings. R4-01: the dev root tests cannot see which CIDR blocks reach the module. R4-02: overlapping subnets and subnets outside the VPC are caught only by AWS, during the apply. R4-03 to R4-06 need no change.

## 1. Commits and files

### 1.1 Commits

From `git log --oneline task-02-test-gaps..HEAD` and `git log --name-only`:

| Commit | Role | Message | Files |
|---|---|---|---|
| `30e256a` | BA | docs(evidence): add the task 04 evidence template (task 04) | `docs/evidence/task-04.md` |
| `710abfa` | TL | docs(team): explain why some words are blocked in shell calls (task 04) | `AGENTS.md`, `docs/team.md` |
| `27d1519` | dev | feat(network): add private subnets, NAT gateways and S3 endpoint (task 04) | `modules/network/`: `main.tf`, `variables.tf`, `outputs.tf`, `README.md`, `tests/network.tftest.hcl` |
| `bf0ae91` | dev | feat(dev): wire private networking into the dev root (task 04) | `envs/dev/`: `main.tf`, `variables.tf`, `outputs.tf`, `terraform.tfvars`, `tests/dev.tftest.hcl` |
| `c6896d9` | dev | docs(adr): record the NAT gateway layout (task 04) | `docs/adr/0003-nat-gateway-layout.md` |
| `476821c` | dev | docs(learning): explain private subnets, NAT gateways and the S3 endpoint (task 04) | `docs/learning/task-04.md` |
| `1688235` | dev | fix(network): loop NAT gateways over their Elastic IPs (task 04) | `modules/network/main.tf` |
| `be3144c` | dev | refactor(network): set the NAT gateway connectivity type explicitly (task 04) | `modules/network/`: `main.tf`, `README.md`, `tests/network.tftest.hcl` |
| `1010485` | dev | docs(learning): explain the Checkov EIP finding (task 04) | `docs/learning/task-04.md` |

`git diff --stat task-02-test-gaps..HEAD`: 15 files, 890 insertions, 23 deletions. `envs/dev/.terraform.lock.hcl` did not change, which fits a task without a new provider.

### 1.2 Files

Line counts come from `git diff --numstat` against the empty tree at `1010485`.

| File | Lines | Last commit | How reviewed |
|---|---|---|---|
| `modules/network/main.tf` | 173 | `be3144c` | Line by line |
| `modules/network/variables.tf` | 65 | `27d1519` | Line by line |
| `modules/network/outputs.tf` | 34 | `27d1519` | Line by line |
| `modules/network/versions.tf` | 10 | unchanged | Read |
| `modules/network/README.md` | 82 | `be3144c` | Against the code |
| `modules/network/tests/network.tftest.hcl` | 372 | `be3144c` | Line by line, run |
| `envs/dev/main.tf` | 18 | `bf0ae91` | Line by line |
| `envs/dev/variables.tf` | 49 | `bf0ae91` | Line by line |
| `envs/dev/outputs.tf` | 34 | `bf0ae91` | Line by line |
| `envs/dev/terraform.tfvars` | 16 | `bf0ae91` | Line by line |
| `envs/dev/tests/dev.tftest.hcl` | 79 | `bf0ae91` | Line by line, run |
| `envs/dev/providers.tf`, `envs/dev/terraform.tf` | 13, 20 | unchanged | Read for `default_tags` and the backend |
| `docs/adr/0003-nat-gateway-layout.md` | 61 | `c6896d9` | Claims checked (5.4) |
| `docs/learning/task-04.md` | 251 | `1010485` | Technical claims checked (5.4) |
| `docs/evidence/task-04.md` | 70 | `30e256a` | Against the backlog (section 8) |
| `AGENTS.md`, `docs/team.md` | | `710abfa` | Read: one paragraph added to each, no effect on code |

## 2. Commands and main output

### 2.1 Quality gate

From the repository root at `1010485`, before any QA change:

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
==> terraform test (modules/network)
tests\network.tftest.hcl... in progress
  run "public_network"... pass
  run "private_subnets"... pass
  run "single_nat"... pass
  run "s3_endpoint"... pass
  run "nat_per_az"... pass
  run "rejects_single_az"... pass
  run "rejects_duplicate_azs"... pass
  run "rejects_public_cidr_count_mismatch"... pass
  run "rejects_private_cidr_count_mismatch"... pass
  run "rejects_invalid_private_cidr"... pass
  run "rejects_invalid_vpc_cidr"... pass
Success! 11 passed, 0 failed.
==> terraform test (envs/dev)
  run "dev_network"... pass
Success! 1 passed, 0 failed.
==> checkov
Passed checks: 33, Failed checks: 0, Skipped checks: 4

================ Summary ================
PASS  terraform fmt -check -recursive
PASS  terraform init (bootstrap)
PASS  terraform validate (bootstrap)
PASS  terraform test (bootstrap)
PASS  terraform init (modules/network)
PASS  terraform validate (modules/network)
PASS  terraform test (modules/network)
PASS  terraform init (modules/secure-bucket)
PASS  terraform validate (modules/secure-bucket)
PASS  terraform test (modules/secure-bucket)
PASS  terraform init (envs/dev)
PASS  terraform validate (envs/dev)
PASS  terraform test (envs/dev)
PASS  tflint --init
PASS  tflint --recursive
PASS  checkov
SKIP  node --test: no app/package.json yet

All checks passed.
(exit code 0)
```

At `ec39581`, with the QA tests committed, the same command gave the same 16 PASS and 1 SKIP with exit code 0. `terraform test (modules/network)` reported `17 passed, 0 failed` (11 + 6 QA runs), and `terraform test (envs/dev)` reported `2 passed, 0 failed` (1 + 1 QA run). Checkov still reported 33 passed, 0 failed and 4 skipped: test files contain no resources. `terraform fmt -check` passed for the new files.

### 2.2 Plan size in envs/dev

`terraform test -verbose` in `envs/dev/`, run `dev_network` (empty state, dev inputs from `terraform.tfvars`). The 11 Task 4 addresses, with the values that matter:

```text
  # module.network.aws_eip.nat["ap-southeast-1a"] will be created
  # module.network.aws_nat_gateway.this["ap-southeast-1a"] will be created
      + connectivity_type                  = "public"
  # module.network.aws_route.private["ap-southeast-1a"] will be created
  # module.network.aws_route.private["ap-southeast-1b"] will be created
  # module.network.aws_route_table.private["ap-southeast-1a"] will be created
  # module.network.aws_route_table.private["ap-southeast-1b"] will be created
  # module.network.aws_route_table_association.private["ap-southeast-1a"] will be created
  # module.network.aws_route_table_association.private["ap-southeast-1b"] will be created
  # module.network.aws_subnet.private["ap-southeast-1a"] will be created
      + cidr_block                          = "10.10.10.0/24"
      + map_public_ip_on_launch             = false
  # module.network.aws_subnet.private["ap-southeast-1b"] will be created
      + cidr_block                          = "10.10.11.0/24"
  # module.network.aws_vpc_endpoint.s3 will be created
      + service_name          = "com.amazonaws.ap-southeast-1.s3"
      + vpc_endpoint_type     = "Gateway"

Plan: 20 to add, 0 to change, 0 to destroy.
```

The other 9 addresses are the Task 3 resources. The plan has no NAT gateway for `ap-southeast-1b`, and the Name tags are `devop2-dev-private-<az>` (subnets and route tables), `devop2-dev-nat-ap-southeast-1a` (Elastic IP and NAT gateway) and `devop2-dev-s3`.

The `11 to add` case needs a state that holds only the Task 3 resources. Two temporary runs at the top of `envs/dev/tests/nat_layout_wiring.tftest.hcl`, removed before the commit, built that state. The first run used `command = apply` with `plan_options { target = [...] }` on the 7 Task 3 resource blocks (`aws_vpc.this`, `aws_internet_gateway.this`, `aws_subnet.public`, `aws_route_table.public`, `aws_route.public`, `aws_route_table_association.public`, `aws_default_security_group.this`, all under `module.network`). The second run planned the whole configuration. `terraform test -verbose -no-color` (excerpt):

```text
  run "qa_tmp_task03_state"... pass
# module.network.aws_default_security_group.this:
# module.network.aws_internet_gateway.this:
# module.network.aws_route.public:
# module.network.aws_route_table.public:
# module.network.aws_route_table_association.public["ap-southeast-1a"]:
# module.network.aws_route_table_association.public["ap-southeast-1b"]:
# module.network.aws_subnet.public["ap-southeast-1a"]:
# module.network.aws_subnet.public["ap-southeast-1b"]:
# module.network.aws_vpc.this:
Warning: Resource targeting is in effect
  run "qa_tmp_task04_plan"... pass
  (the same 11 addresses as above, all "will be created")
Plan: 11 to add, 0 to change, 0 to destroy.
```

The Task 4 code neither changes nor replaces any of the 9 Task 3 resources.

### 2.3 Checkov, check by check

`.checkov.yaml` sets `quiet: true`, which hides passed checks. Checkov read that file when it ran from the repository root, and did not find it when it ran inside a Terraform folder, so these runs list every check:

```text
PS modules\network> checkov -d . --framework terraform
Passed checks: 12, Failed checks: 0, Skipped checks: 1
Check: CKV_AWS_130 ... PASSED for resource: aws_subnet.private          File: \main.tf:75-87
Check: CKV2_AWS_35 ... PASSED for resource: aws_route_table.private     File: \main.tf:126-134
Check: CKV2_AWS_35 ... PASSED for resource: aws_route.private           File: \main.tf:136-143
Check: CKV2_AWS_19 ... PASSED for resource: aws_eip.nat["${[][0]}"]     File: \main.tf:91-99
Check: CKV2_AWS_44 ... PASSED for resource: aws_route_table.private     File: \main.tf:126-134
Check: CKV2_AWS_12 ... PASSED for resource: aws_vpc.this                File: \main.tf:15-24
Check: CKV2_AWS_11 ... SKIPPED for resource: aws_vpc.this
    Suppress comment:  Flow logs cost per GB ingested; left as an extension. See ADR 0007.
(the Task 3 checks on the public resources also pass)

PS envs\dev> checkov -d . --framework terraform
Passed checks: 17, Failed checks: 0, Skipped checks: 1
Check: CKV2_AWS_19 ... PASSED for resource: module.network.aws_eip.nat["${ap-southeast-1a}"]
```

- The only skip is still `CKV2_AWS_11` (`modules/network/main.tf:16`). ADR 0007 needs no new row.
- The instance keys in the node names are still unresolved (`${[][0]}`, `${ap-southeast-1a}`), as the learning note describes. The check passes because the NAT gateway's `for_each` refers to the whole `aws_eip.nat` resource (`main.tf:108`).

### 2.4 Other read-only checks

- `git diff --check task-02-test-gaps..HEAD`: no output, so no whitespace errors in the diff.
- `terraform version`: `Terraform v1.17.3 on windows_amd64`. `tflint --version`: `TFLint version 0.66.0`, `ruleset.aws (0.50.0)`.

## 3. Acceptance criteria

| AC | Source | Criterion | Result | Evidence |
|---|---|---|---|---|
| AC-1 | Backlog line 43; issue criterion 2 | `single_nat`: exactly 1 NAT gateway, both private route tables point to it | Pass | `modules/network/tests/network.tftest.hcl`, run `single_nat` (lines 179-227). One NAT gateway and one Elastic IP: lines 182-185. Both routes `0.0.0.0/0` to that NAT gateway: lines 213-221. The run does not set `single_nat_gateway`, so it also checks the default (comment at line 178). |
| AC-2 | Backlog line 44; issue criterion 3 | `nat_per_az` (`single_nat_gateway = false`): 2 NAT gateways, each private route table uses the NAT gateway in its own AZ | Pass | Same file, run `nat_per_az` (lines 266-309): count at lines 273-276; each NAT gateway in its own public subnet with its own Elastic IP at lines 278-285; each route to the NAT gateway of its AZ at lines 292-300. |
| AC-3 | Backlog line 45; issue criterion 4 | The S3 endpoint is attached to both private route tables | Pass | Same file, run `s3_endpoint` (lines 229-264): `route_table_ids` equals exactly the set of both private route tables at lines 242-248, and does not contain the public one at lines 250-253. |
| AC-4 | Backlog line 46; issue criterion 1 | 2 private subnets with the expected CIDR blocks | Pass | Same file, run `private_subnets` (lines 98-176): count at lines 101-104, CIDR blocks at lines 106-112. dev: `envs/dev/tests/dev.tftest.hcl`, run `dev_network`, values at lines 41-44 and count at lines 51-54. The CIDR blocks that reach the module were checked in the verbose plan (2.2), not by a test (R4-01). |
| AC-5 | Backlog line 47 | After the apply, each private route table has `0.0.0.0/0` to `nat-...` and `pl-...` to `vpce-...` | Manual, for the PO | `docs/evidence/task-04.md`, "Console checks"; section 8 of this file |
| AC-6 | Backlog line 48; issue criterion 5 (second half) | Destroy right after the check; no NAT gateway in the Available state | Manual, for the PO | `docs/evidence/task-04.md`, "Destroy right after the check"; section 8 |
| AC-7 | Backlog line 49; issue criterion 5 (first half) | ADR 0003 is in `docs/adr/` and records the NAT trade-off | Pass | `docs/adr/0003-nat-gateway-layout.md`: Decision at lines 27-35 (dev one NAT gateway in `azs[0]`, prod one per AZ, the accepted dev risk at line 34); Consequences; four alternatives, including the regional NAT gateway |

## 4. Scope and conventions

| # | Requirement | Source | Result | Evidence |
|---|---|---|---|---|
| S-01 | `private_subnet_cidrs` has one entry per AZ | Backlog line 18 | Pass | `variables.tf:50-53`; run `rejects_private_cidr_count_mismatch` (`network.tftest.hcl:343-351`). Validity rule at `variables.tf:55-58`, run `rejects_invalid_private_cidr` (lines 353-362). |
| S-02 | `single_nat_gateway`: bool, default true | Backlog line 19 | Pass | `variables.tf:61-65`; run `single_nat` relies on the default |
| S-03 | `aws_subnet.private`: `for_each` per AZ, tag `Tier = "private"` | Backlog line 20 | Pass | `main.tf:75-87`; `network.tftest.hcl:127-130`; no public IP at lines 122-125 |
| S-04 | `local.nat_azs` is `[azs[0]]` or all AZs | Backlog line 21 | Pass | `main.tf:9`; runs `single_nat`, `nat_per_az`, and the QA runs in 5.2 |
| S-05 | `aws_eip.nat`: `for_each = toset(local.nat_azs)`, `domain = "vpc"` | Backlog line 22 | Pass | `main.tf:91-99`; `network.tftest.hcl:192-198` |
| S-06 | `aws_nat_gateway.this`: `for_each`, in `aws_subnet.public[az]`, `depends_on` the internet gateway; TL: loop over `aws_eip.nat`, `connectivity_type = "public"` | Backlog line 23; assignment | Pass | `main.tf:104-123` (`for_each` line 108, `connectivity_type` line 112, subnet line 114, `depends_on` line 122); tests at `network.tftest.hcl:187-190`, `200-203`, `278-285`, `287-290`. `depends_on` is checked by reading only. |
| S-07 | One private route table per AZ, one association per private subnet | Backlog line 24 | Pass | `main.tf:126-134`, `145-150`; `network.tftest.hcl:140-154` |
| S-08 | Route to the NAT gateway of the same AZ, or to the one in `azs[0]` | Backlog lines 25-26 | Pass | `main.tf:136-143`; AC-1, AC-2; three AZs in 5.2 |
| S-09 | S3 endpoint: `Gateway`, `com.amazonaws.<region>.s3` with the Region from the data source, private route tables | Backlog lines 27-30; assignment | Pass | `main.tf:13`, `154-163`; `network.tftest.hcl:232-248`; QA run `s3_endpoint_follows_provider_region` (5.1) |
| S-10 | Outputs `private_subnet_ids` (AZ order), `nat_gateway_ids`, `private_route_table_ids` | Backlog line 31 | Pass | `outputs.tf:16-29`, plus `s3_endpoint_id` at lines 31-34; `network.tftest.hcl:161-175`, `223-226`, `302-308`; order with unsorted AZs in 5.1 |
| S-11 | `envs/dev`: `single_nat_gateway = true` and the private CIDR blocks of the IP plan | Backlog line 32; plan 3.3; conventions | Pass, see R4-01 | `terraform.tfvars:12`, `16`; `envs/dev/main.tf:16-17`; `dev.tftest.hcl:41-49`; QA run `root_passes_nat_layout_to_module` (5.1) |
| S-12 | Every variable has `type` and `description` | Conventions, "Module layout" | Pass | 6 variables in `modules/network/variables.tf`, 9 in `envs/dev/variables.tf`; TFLint `terraform_documented_variables` is on (`.tflint.hcl:25-27`) |
| S-13 | Every output has `description` | Conventions | Pass | 7 outputs in each `outputs.tf`; TFLint `terraform_documented_outputs` (`.tflint.hcl:29-31`) |
| S-14 | No `count`; `for_each` keyed by AZ | Conventions, "Terraform rules" | Pass | No `count` in `modules/network/*.tf` or `envs/dev/*.tf`. Keys come from `var.azs`: `main.tf:4-5`, `76`, `92`, `108`, `127`, `137`, `146`. |
| S-15 | AZs passed in, not read from a data source | Conventions | Pass | The only data source is `aws_region` (`main.tf:13`) |
| S-16 | Name tags `<prefix>-private-<az>`, `<prefix>-nat-<az>`, `<prefix>-s3` | Assignment; conventions, "Naming" | Pass | `main.tf:84`, `97`, `117`, `132`, `161`; `network.tftest.hcl:132-138`, `140-146`, `205-211`, `255-258`; dev values in 2.2 |
| S-17 | Labels are snake_case nouns; `this` or `main` for the only resource of a type | Conventions line 11 | Pass, see R4-05 | `aws_nat_gateway.this`; `aws_eip.nat` and `aws_vpc_endpoint.s3` follow the backlog |
| S-18 | The module README matches the code | Conventions | Pass, see R4-04 | Resource table (`README.md:11-14`), inputs (lines 38-43) and outputs (lines 49-55) match `main.tf`, `variables.tf` and `outputs.tf`; the test list (lines 76-82) matches the dev's runs |
| S-19 | New `envs/dev` variables have no default, so prod can reuse the files | Assignment; learning note | Pass | `envs/dev/variables.tf:41-44`, `46-49` |
| S-20 | `envs/dev` only calls modules | Conventions, "Repository layout" | Pass | `envs/dev/main.tf:1-18`: one local and one module call |
| S-21 | Module files and version constraints | Conventions | Pass | `main.tf`, `variables.tf`, `outputs.tf`, `versions.tf`, `README.md`, `tests/`; `versions.tf:2` (`>= 1.11`), `versions.tf:7` (`>= 6.0, < 7.0`) |
| S-22 | No new Checkov skip; `CKV2_AWS_19` fixed in code | Conventions; ADR 0007 | Pass | 2.3 |
| S-23 | LF line endings | Conventions, "Line endings" | Pass by config | `.gitattributes:3` (`* text=auto eol=lf`); `git diff --check` clean. Bytes not read (section 7). |

## 5. Test design and edge cases

### 5.1 Gaps in the dev's tests, closed by QA runs

| Gap | Why the dev's runs miss it | QA run | Proof that the QA run can fail |
|---|---|---|---|
| Order of the list outputs | The test AZs `["ap-southeast-1a", "ap-southeast-1b"]` are already sorted. An output built from the map (sorted by key), for example `values(aws_subnet.private)[*].id`, would still pass `network.tftest.hcl:89-95`, `161-175` and `302-308`, so these asserts do not prove the README claim at `README.md:81`. | `reordered_azs_single_nat`, assert at `nat_layout_edge_cases.tftest.hcl:95-102` (subnets, private route tables); `reordered_azs_nat_per_az`, assert at lines 192-195 (NAT gateways) | Temporary asserts that expected the old order failed in both runs. Example: the actual list was the reverse of the expected one (`"xgmwob2z", "hej9xnim", "511z2p57"` against `"511z2p57", "hej9xnim", "xgmwob2z"`). Same IDs, new order. |
| Hard-coded Region in the endpoint service name | The mock pins the Region to `ap-southeast-1` (`network.tftest.hcl:6-10`), the same value that the assert at lines 237-240 expects | `s3_endpoint_follows_provider_region` (lines 209-223): `override_data` sets the Region to `eu-west-1` | A temporary assert that expected `com.amazonaws.ap-southeast-1.s3` in this run failed with the actual value `com.amazonaws.eu-west-1.s3` |
| The dev root passes `single_nat_gateway` | dev sets `true`, which is also the module default (`variables.tf:64`). Without the line `envs/dev/main.tf:17`, `dev.tftest.hcl:46-59` would still pass, and a prod root copied from these files would get one NAT gateway. | `root_passes_nat_layout_to_module` (`envs/dev/tests/nat_layout_wiring.tftest.hcl:16-27`) | With `false`, the verbose plan contains `module.network.aws_nat_gateway.this["ap-southeast-1b"]` and `Plan: 13 to add`; with the module default the plan has one NAT gateway (2.2). I could not remove line 17 to see the run fail: the tester may not edit `envs/dev/main.tf`. |
| Public subnet CIDR validity (Task 3 code, `variables.tf:40-43`) | No run passes an invalid public CIDR block | `rejects_invalid_public_cidr` (lines 227-236) | The input has 3 entries for 3 AZs, so the count rule at line 35 passes and only the validity rule can produce the expected failure |

### 5.2 Committed QA runs

`modules/network/tests/nat_layout_edge_cases.tftest.hcl` (`5cc2a86`, one run added in `ec39581`) has its own state and uses three AZs (`ap-southeast-1a`, `1b`, `1c`). Each run builds on the state of the run before it.

| Run | Lines | Checks |
|---|---|---|
| `three_azs_single_nat` | 23-80 | One NAT gateway and one Elastic IP, both keyed `ap-southeast-1a`, in that AZ's public subnet; all 3 routes go to it; CIDR blocks and associations of the 3 private subnets; the endpoint is on exactly the 3 private route tables; output lengths |
| `reordered_azs_single_nat` | 86-129 | `azs` and both CIDR lists reversed: subnets, route tables and the endpoint keep their IDs; the list outputs follow the new order; every subnet keeps its CIDR block; the NAT gateway and its Elastic IP move to the new `azs[0]` (`ap-southeast-1c`) and every route uses it |
| `three_azs_nat_per_az` | 134-178 | `single_nat_gateway = false`: 3 NAT gateways and 3 Elastic IPs; each AZ uses its own; `nat_gateway_ids` in AZ order; subnets, private route tables, the endpoint and the existing NAT gateway in `ap-southeast-1c` keep their IDs, as ADR 0003 line 32 says |
| `reordered_azs_nat_per_az` | 182-204 | One NAT gateway per AZ and `azs` reversed: every NAT gateway keeps its ID, `nat_gateway_ids` follows the new order, and each route still uses the NAT gateway of its own AZ |
| `s3_endpoint_follows_provider_region` | 209-223 | The service name follows `data.aws_region.current.region` |
| `rejects_invalid_public_cidr` | 227-236 | The validation at `variables.tf:40-43` |

`envs/dev/tests/nat_layout_wiring.tftest.hcl` (`2eccaf5`) has one run, `root_passes_nat_layout_to_module` (lines 16-27, `command = plan`).

Note for test writers: in an expression, a resource with `for_each` is an object, so `keys(aws_nat_gateway.this)` returns a tuple. My first draft compared it with `tolist([...])`, and the assert failed although the keys were right. The committed asserts wrap both sides in `tolist()`.

### 5.3 Edge cases and wrong inputs

| Case | Input | Expected, with source | Observed | Stopped by | Run |
|---|---|---|---|---|---|
| 3 AZs, one NAT gateway | 3 AZs, default layout | One NAT gateway in `azs[0]` (backlog line 21) | As expected | | `three_azs_single_nat` |
| 3 AZs, one NAT gateway per AZ | `single_nat_gateway = false` | One per AZ (backlog line 25) | As expected | | `three_azs_nat_per_az` |
| AZ order reversed, CIDR lists reversed with it | `["ap-southeast-1c", "ap-southeast-1b", "ap-southeast-1a"]` | Keyed resources stay (conventions); the NAT gateway follows `azs[0]` (backlog line 21) | Subnets, route tables and the endpoint keep their IDs. The NAT gateway and the Elastic IP get new IDs in `ap-southeast-1c`; a temporary assert confirmed the new NAT gateway ID. | | `reordered_azs_single_nat`; R4-04 |
| AZ order reversed, one NAT gateway per AZ | Same lists, `single_nat_gateway = false` | Every resource is keyed by AZ, so nothing changes | All 3 NAT gateways keep their IDs; only the order of `nat_gateway_ids` changes | | `reordered_azs_nat_per_az` |
| Layout change from one NAT gateway to one per AZ | `false` after `true` | ADR 0003 line 32 | Only NAT gateways and Elastic IPs are added and routes change | | `three_azs_nat_per_az` |
| A private CIDR block equal to a public one | private `["10.10.0.0/24", "10.10.11.0/24"]` | Subnets in a VPC cannot overlap [1]; `CreateSubnet` fails with `InvalidSubnet.Conflict` [2] | `terraform plan` and the mock apply pass | AWS only, during the apply | Temporary; R4-02 |
| Private CIDR blocks outside the VPC | `["10.99.10.0/24", "10.99.11.0/24"]` in `10.10.0.0/16` | A subnet CIDR block must be inside the VPC CIDR block [1] | `terraform plan` passes | AWS only, during the apply (error code not checked) | Temporary; R4-02 |
| IPv6 CIDR block | private `["10.10.10.0/24", "2001:db8::/64"]` | IPv4 only | The module validation passes. The AWS provider stops the plan, also under the mock: `"2001:db8::/64" is not a valid IPv4 CIDR block`, at `main.tf:80` | AWS provider, during the plan | Temporary; R4-03 |
| Host bits set | private `["10.10.10.5/24", "10.10.11.0/24"]` | A network address | The module validation passes. The provider stops the plan: `"10.10.10.5/24" is not a valid IPv4 CIDR block; did you mean "10.10.10.0/24"?`, at `main.tf:80` | AWS provider, during the plan | Temporary; R4-03 |
| `single_nat_gateway = null` | `null` | | `Error: Null condition` at `main.tf:9`: "The condition value is null." | Terraform, during the plan | Temporary. No change: `nullable = false` would turn `null` into the default `true` without a warning. |
| Invalid public CIDR block | `"10.10.2.0"` | The module validation | Rejected | `variables.tf:40-43` | `rejects_invalid_public_cidr` |

- [1] Subnet CIDR blocks: https://docs.aws.amazon.com/vpc/latest/userguide/subnet-sizing.html (read 2026-12-21)
- [2] Error codes for the Amazon EC2 API: https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html (read 2026-12-21)

All temporary runs were removed before the commit.

### 5.4 Claims checked in the learning note and ADR 0003

| Claim | Where | Result | Evidence |
|---|---|---|---|
| `Plan: 20 to add` from an empty state | Learning note, "Bước 1" | Confirmed | 2.2 |
| `Plan: 11 to add` on the Task 3 state, and the list of the 11 resources | Learning note, "Bước 1" | Confirmed, same list | 2.2 |
| `network.tftest.hcl` has 11 runs: 5 positive, 6 negative | Learning note, file table | Confirmed | 2.1 |
| `CKV2_AWS_19` passes in both scans after the fix | Learning note, Checkov section | Confirmed | 2.3 |
| A layout change keeps the subnets and route tables, and the existing NAT gateway | ADR 0003 line 32; learning note, interview question 6 | Confirmed under the mock. A route change is an in-place update in AWS too: the provider's `resourceRouteUpdate` sends `ReplaceRoute` with `NatGatewayId` [4]. | `three_azs_nat_per_az` |
| `connectivity_type` defaults to `public`; `availability_mode` accepts `zonal` and `regional` | `main.tf:110-111`; ADR 0003, Alternatives | Confirmed [3] | |
| The provider documentation recommends `depends_on` on the internet gateway | `main.tf:120-121` | Confirmed: example "Public NAT" [3] | |
| Under the mock, an unset `connectivity_type` is `null` | Learning note, "Giải thích code" | Not re-run: it needs an edit to `main.tf` | |
| The dev's three code mutations each fail a test | Learning note, "Giải thích code" | Not re-run (section 7). By reading, each mutation breaks an assert: route always to `azs[0]` breaks `network.tftest.hcl:292-300`; endpoint on one route table breaks lines 242-248; `map_public_ip_on_launch = true` breaks lines 122-125. | |

- [3] Terraform AWS provider v6.75.0, `aws_nat_gateway`: https://raw.githubusercontent.com/hashicorp/terraform-provider-aws/v6.75.0/website/docs/r/nat_gateway.html.markdown (read 2026-12-21)
- [4] Terraform AWS provider v6.75.0 source, `internal/service/ec2/vpc_route.go`: https://raw.githubusercontent.com/hashicorp/terraform-provider-aws/v6.75.0/internal/service/ec2/vpc_route.go (read 2026-12-21)

## 6. Findings

No blocker or major finding.

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R4-01 | minor | `envs/dev/main.tf:15-16`; `envs/dev/tests/dev.tftest.hcl:36-44`, `51-54`; `modules/network/outputs.tf:11-19` | The dev root tests prove the values in `terraform.tfvars`, but not which CIDR blocks reach the module. A test assert cannot read resources inside a child module: a temporary assert on `module.network.aws_subnet.private["ap-southeast-1a"].cidr_block` failed with `module.network is object with 7 attributes` and `This object does not have an attribute named "aws_subnet"`. The module outputs subnet IDs only. If the module call swapped `public_subnet_cidrs` and `private_subnet_cidrs`, every root test would pass, and AWS would accept the subnets, because both lists are inside the VPC and do not overlap. The plan shows the CIDR blocks, and the learning note asks the PO to read the plan, so the risk is low. | Option A: add outputs `public_subnet_cidr_blocks` and `private_subnet_cidr_blocks` in AZ order (values are known at plan time) and assert them in `dev.tftest.hcl`; prod (Task 11) can reuse the asserts. Option B: accept, and keep checking the CIDR blocks in the plan review. |
| R4-02 | minor | `modules/network/variables.tf:31-59` | Nothing checks that the subnet CIDR blocks are inside `vpc_cidr` or differ from each other. Both wrong inputs in 5.3 pass the module validation, the provider's own checks and `terraform plan`; the duplicate also passed a mock apply. Only AWS rejects them, while the apply runs. The Elastic IP and the NAT gateway do not depend on the private subnets, so they can still be created and start billing before the engineer fixes the input (Terraform behavior, not run against AWS). | Cheap and optional: add the two validations in 6.1 to `private_subnet_cidrs`, and the containment check to `public_subnet_cidrs`, each with one `expect_failures` run. The module already compares variables in a validation (`variables.tf:51` uses `var.azs`). Partial overlaps, for example a `/23` that covers a `/24`, would still be caught only by AWS. |
| R4-03 | info | `modules/network/variables.tf:40-43`, `55-58`; `modules/network/main.tf:80` | The CIDR validations use `can(cidrhost(cidr, 0))`, which accepts IPv6 and addresses with host bits set, while the messages say "valid IPv4 CIDR block". The AWS provider rejects both inputs during the plan (5.3), so no wrong subnet can be created; the error points to `main.tf:80` instead of the input. The `vpc_cidr` validation (`variables.tf:10-13`) uses the same function; I did not test it. | No change needed. Optional: make the message match the check, or check the IPv4 form explicitly. |
| R4-04 | info | `modules/network/main.tf:9`; `modules/network/README.md:40`, `43`; `docs/adr/0003-nat-gateway-layout.md:30` | With `single_nat_gateway = true`, the first entry of `azs` decides which AZ holds the NAT gateway. Listing the AZs in another order keeps every subnet and route table, but replaces the NAT gateway and its Elastic IP (`reordered_azs_single_nat`). The public address of outbound traffic changes, and open outbound connections through the old NAT gateway are cut. With one NAT gateway per AZ, the prod layout, a new order replaces nothing (`reordered_azs_nat_per_az`). This matches the backlog (line 21), but the README and ADR 0003 do not mention it. | Add one sentence to the `azs` or `single_nat_gateway` row of the README, or to the Consequences of ADR 0003, for example: "The first AZ in azs holds the single NAT gateway; changing it replaces the NAT gateway and its Elastic IP." The README test list (lines 76-82) can also mention `nat_layout_edge_cases.tftest.hcl`. |
| R4-05 | info | `docs/conventions.md:11`; `modules/network/main.tf:91`, `154`; `docs/backlog/task-04.md:22`, `27` | The conventions ask for `this` or `main` when a module has one resource of a type. `aws_eip.nat` and `aws_vpc_endpoint.s3` are the only resources of their type in the module. The backlog names them this way, Task 3 already used `aws_route_table.public` the same way, and TFLint `terraform_naming_convention` only checks snake_case. | No code change. The tech lead may reword the convention, for example "or a descriptive noun when more resources of that type are expected (interface endpoints, other Elastic IPs)". |
| R4-06 | info | `modules/network/main.tf:154-163` | The S3 endpoint has no `policy`, so AWS attaches the default endpoint policy, which allows full access [5]. This is no new exposure: the same instances can reach any bucket through the NAT gateway. Checkov passes. | Consider an endpoint policy limited to the project buckets when the artifacts bucket and the EC2 role arrive (Task 7, 8). Which buckets the package manager on Amazon Linux 2023 reads through the endpoint must be checked first (to verify), or `dnf` may break. |

- [5] Control access to VPC endpoints using endpoint policies, "Default endpoint policy": https://docs.aws.amazon.com/vpc/latest/privatelink/vpc-endpoints-access.html (read 2026-12-21)

### 6.1 Validations proposed for R4-02

```hcl
  validation {
    condition     = length(distinct(concat(var.public_subnet_cidrs, var.private_subnet_cidrs))) == length(concat(var.public_subnet_cidrs, var.private_subnet_cidrs))
    error_message = "Each subnet CIDR block may appear only once across public_subnet_cidrs and private_subnet_cidrs."
  }

  validation {
    condition = alltrue([
      for cidr in var.private_subnet_cidrs : try(
        tonumber(split("/", cidr)[1]) >= tonumber(split("/", var.vpc_cidr)[1]) &&
        cidrhost("${cidrhost(cidr, 0)}/${split("/", var.vpc_cidr)[1]}", 0) == cidrhost(var.vpc_cidr, 0),
        false
      )
    ])
    error_message = "Every entry in private_subnet_cidrs must be inside vpc_cidr."
  }
```

Temporary runs evaluated both conditions without the `try()` wrapper. The duplicate check returned false for the duplicate input (3 distinct values for 4 entries). The containment check returned false for `10.99.10.0/24` and `10.99.11.0/24`, and true for the public and private CIDR blocks of the dev IP plan. `try()` keeps an invalid CIDR block from turning the condition into an evaluation error; the existing validity rule then reports it.

## 7. Not checked, and why

- Anything that needs AWS: no credentials, and the tester may not call AWS. The real NAT gateway, routes, endpoint, tags, the `CreateSubnet` errors in 5.3 and the release of the Elastic IP at teardown are in the PO checklist (section 8).
- `default_tags`: the mock provider does not merge them; the state printed by `-verbose` shows `tags_all = {}`. The PO checks the `Project`, `Environment` and `ManagedBy` tags on the console.
- The dev's code mutations, the old `CKV2_AWS_19` failure and the `null` value of an unset `connectivity_type`: re-running them needs edits to `modules/network/main.tf`, and the tester may not edit `.tf` files outside `tests/`. The test-side mutations in 5.1 cover the new asserts.
- Removing `envs/dev/main.tf:17` to watch `root_passes_nat_layout_to_module` fail: same reason.
- `depends_on` ordering at `main.tf:122`: `terraform test` cannot observe it; checked by reading.
- The CI `checks` job: the branch is not pushed yet.
- Line endings and ASCII by bytes: no allowed command reads bytes. `git diff --check` is clean, and `.gitattributes:3` normalizes text files to LF.
- The Vietnamese text of the learning note: read for technical claims only (5.4), not for language.

## 8. Manual checks for the PO after the dev apply

These follow `docs/evidence/task-04.md` and the learning note, steps 1 to 3. Every `aws` command here only reads. Do not paste the account ID into the evidence: `aws sts get-caller-identity` prints it, and so does the console in the top bar and in the Owner fields.

Before the apply, in `envs/dev`:

- [ ] `aws sts get-caller-identity`: `Arn` ends with `user/devop2-admin`.
- [ ] `terraform plan -out=tfplan` prints `Plan: 20 to add, 0 to change, 0 to destroy.` (empty state) or `Plan: 11 to add, 0 to change, 0 to destroy.` (the Task 3 resources still exist). Any other number of changes or destroys: stop and send the plan to the team.
- [ ] The plan has `module.network.aws_nat_gateway.this["ap-southeast-1a"]` and no NAT gateway for `ap-southeast-1b`. The private subnets show `10.10.10.0/24` and `10.10.11.0/24` (R4-01).

After `terraform apply tfplan`:

- [ ] `terraform output`: `nat_gateway_ids` has 1 `nat-...` ID, `private_subnet_ids` 2 `subnet-...` IDs, `private_route_table_ids` 2 `rtb-...` IDs, `s3_endpoint_id` a `vpce-...` ID.

Console checks (the same list as "Console checks" in the evidence file):

- [ ] Two private subnets: `10.10.10.0/24` in `ap-southeast-1a` and `10.10.11.0/24` in `ap-southeast-1b`, both with the tag `Tier = private`.
- [ ] Both private subnets: auto-assign public IPv4 address is off.
- [ ] One NAT gateway in the Available state, connectivity type Public, in the public subnet `10.10.0.0/24` (`ap-southeast-1a`), with an Elastic IP address.
- [ ] Two private route tables, each associated with the private subnet of its own AZ (tab **Subnet associations**).
- [ ] Each private route table, tab **Routes**: `10.10.0.0/16` to `local`, `0.0.0.0/0` to `nat-...` (the same NAT gateway in both tables), and the S3 prefix list `pl-...` to `vpce-...`.
- [ ] No private route table has a route to the internet gateway (`igw-...`).
- [ ] S3 gateway endpoint `devop2-dev-s3`: service name `com.amazonaws.ap-southeast-1.s3`, type Gateway, attached to both private route tables and to no other route table.
- [ ] Tags `Project = devop2`, `Environment = dev` and `ManagedBy = terraform` on the private subnets, the private route tables, the NAT gateway, the Elastic IP and the S3 endpoint.

The learning note, step 2, lists the CLI form of these checks (`describe-route-tables`, `describe-nat-gateways`, `describe-vpc-endpoints`, with `--query` fields that do not contain the account ID). For the subnets:

```powershell
aws ec2 describe-subnets --region ap-southeast-1 --filters "Name=tag:Project,Values=devop2" "Name=tag:Tier,Values=private" --query "Subnets[].[CidrBlock,AvailabilityZone,MapPublicIpOnLaunch]" --output table
```

Expected: two rows, `10.10.10.0/24` in `ap-southeast-1a` and `10.10.11.0/24` in `ap-southeast-1b`, both `False`.

Right after the checks (the same list as "Destroy right after the check" in the evidence file):

- [ ] `terraform destroy` in `envs/dev` prints `Destroy complete! Resources: 20 destroyed.`
- [ ] VPC console, **NAT gateways**: no NAT gateway in the Available state. A deleted one stays listed for about an hour.
- [ ] VPC console, **Elastic IPs**: no address with the tag `Project = devop2`.

The same two checks with the CLI. Each command must print nothing:

```powershell
aws ec2 describe-nat-gateways --region ap-southeast-1 --filter "Name=tag:Project,Values=devop2" "Name=state,Values=pending,available" --query "NatGateways[].NatGatewayId" --output text
aws ec2 describe-addresses --region ap-southeast-1 --filters "Name=tag:Project,Values=devop2" --query "Addresses[].AllocationId" --output text
```

`describe-nat-gateways` takes `--filter` (singular); `describe-addresses` takes `--filters`.

## 9. Round 2 (2026-12-22): fixes for R4-01 to R4-05

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Date | 2026-12-22 |
| Branch | `task-04-network-private` |
| Commits reviewed | `git diff f5682ed..HEAD`: `6fe408e`, `24a3cdc`, `b1a4752`, `5fadd20`, `96e1e8a`, `0e65a07`, and `ed57c66` (team rules, no effect on code). HEAD was `ed57c66` and the working tree was clean when this round started. |
| Reviewed against | Section 6 of this file (R4-01 to R4-06); the tech lead's assignment for round 2, including the three accepted points below; `docs/backlog/task-04.md` and the Task 4 criteria in `scripts/create-task-issues.ps1:66-70`; decision D-08 in `docs/plan.md` section 4 |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked); TFLint 0.66.0 with ruleset AWS 0.50.0; Checkov 3.4.15 |

Line numbers in this section refer to the files at `ed57c66`, and to `modules/network/tests/subnet_cidr_edge_cases.tftest.hcl` at `906bd5c`. Sections 1 to 8 describe `1010485` and stay as they were; 9.6 lists what in them no longer holds.

Before this round the tech lead accepted three points. QA checked them as behavior (9.3, 9.5), not as findings:

1. The overlap rule counts a pair that cannot be compared as not overlapping (`try(..., true)`).
2. The containment rule counts a block that cannot be compared as outside the VPC (`try(..., false)`).
3. When `public_subnet_cidrs` is wrong, the errors of `private_subnet_cidrs` appear only in the next plan, after the public list is fixed.

### 9.1 Summary

- R4-01 to R4-05 are fixed. The R4-02 fix goes beyond the proposal in 6.1: an overlap rule that compares every pair of subnet blocks also rejects partial overlaps. R4-06 stays closed without a change (D-08).
- `scripts/check.ps1` exits 0 before and after the QA tests: 16 PASS and 1 SKIP (no app yet). `terraform test (modules/network)` reports 29 passed at `ed57c66` and 40 passed at `906bd5c`. Checkov reports 33 passed, 0 failed and 4 skipped, as in round 1.
- AC-1 to AC-4 (section 3) still pass with the same runs. AC-5 and AC-6 stay manual. AC-7 (ADR 0003) gained one Consequences line (R4-04).
- QA added 11 runs in `modules/network/tests/subnet_cidr_edge_cases.tftest.hcl` (`906bd5c`): the cases in the assignment, three gaps in the dev's runs, and two runs that pin the order in which Terraform reports input errors (9.5).
- The dev plan under the mock is still `Plan: 20 to add, 0 to change, 0 to destroy.`, and the root still has 7 outputs.
- New findings: 1 minor and 4 info. R4-07 (minor): subnet blocks smaller than /28 pass every input rule and the plan, and only AWS rejects them while the change is made. R4-08 (info): the provider, not the module rule, stops a VPC block outside /16 to /28. R4-09 to R4-11 (info): documentation follow-ups.

### 9.2 Commits and files

| Commit | Message | Files |
|---|---|---|
| `6fe408e` | feat(network): output subnet CIDR blocks for root tests (task 04) | `modules/network/outputs.tf`, `modules/network/README.md`, `modules/network/tests/network.tftest.hcl`, `envs/dev/tests/dev.tftest.hcl` |
| `24a3cdc` | feat(network): accept only IPv4 CIDR blocks written with their network address (task 04) | `modules/network/`: `variables.tf`, `README.md`, `tests/network.tftest.hcl` |
| `b1a4752` | feat(network): reject subnet CIDR blocks that overlap or leave the VPC (task 04) | `modules/network/`: `variables.tf`, `README.md`, `tests/network.tftest.hcl` |
| `5fadd20` | docs(network): note that the first AZ holds the shared NAT gateway (task 04) | `docs/adr/0003-nat-gateway-layout.md`, `modules/network/README.md` |
| `96e1e8a` | docs(network): explain the subnet CIDR checks (task 04) | `docs/learning/task-04.md`, `modules/network/README.md` |
| `0e65a07` | docs(conventions): allow a purpose name for a single resource of a type (task 04) | `docs/conventions.md` |
| `ed57c66` | docs(team): let the tech lead decide open questions | `AGENTS.md`, `docs/team.md`. Read only: no effect on code or tests |

`git diff --stat f5682ed..HEAD`: 10 files, 300 insertions, 30 deletions. `modules/network/main.tf` and every `.tf` file in `envs/dev/` outside `tests/` are unchanged. `git diff --check f5682ed..HEAD` prints nothing.

### 9.3 Commands and main output

From the repository root at `ed57c66`, before any QA change. Excerpt: the lines for each run are replaced by counts in parentheses, and the Summary is complete.

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
==> terraform test (modules/network)
tests\nat_layout_edge_cases.tftest.hcl... pass        (6 runs)
tests\network.tftest.hcl... pass                      (23 runs, the 11 of round 1 and 12 new)
Success! 29 passed, 0 failed.
==> terraform test (envs/dev)
Success! 2 passed, 0 failed.
==> checkov
File association not found for extension .py
Passed checks: 33, Failed checks: 0, Skipped checks: 4

================ Summary ================
PASS  terraform fmt -check -recursive
PASS  terraform init (bootstrap)
PASS  terraform validate (bootstrap)
PASS  terraform test (bootstrap)
PASS  terraform init (modules/network)
PASS  terraform validate (modules/network)
PASS  terraform test (modules/network)
PASS  terraform init (modules/secure-bucket)
PASS  terraform validate (modules/secure-bucket)
PASS  terraform test (modules/secure-bucket)
PASS  terraform init (envs/dev)
PASS  terraform validate (envs/dev)
PASS  terraform test (envs/dev)
PASS  tflint --init
PASS  tflint --recursive
PASS  checkov
SKIP  node --test: no app/package.json yet

All checks passed.
(exit code 0)
```

At `906bd5c`, with the QA file committed, the same command printed the same Summary with exit code 0. `terraform test (modules/network)` reported `40 passed, 0 failed` (6 + 23 + 11). `terraform fmt -check -recursive -diff` printed nothing. The line `File association not found for extension .py` appears in both runs before the Checkov results; the Checkov step still passes, and QA did not look for its cause.

Plan size, `terraform test "-filter=tests\dev.tftest.hcl" -verbose -no-color` in `envs/dev`: `Plan: 20 to add, 0 to change, 0 to destroy.`, the private subnets with `cidr_block = "10.10.10.0/24"` and `"10.10.11.0/24"`, and the same 7 root outputs under "Changes to Outputs" as in round 1.

A run without `expect_failures` prints each error and the rule that raised it. Each excerpt below comes from its own temporary run in `subnet_cidr_edge_cases.tftest.hcl`, removed before the commit:

```text
# public 10.10.0.0/24, 10.10.2.0/23; private 10.10.3.0/24, 10.10.11.0/24
No two CIDR blocks in public_subnet_cidrs and private_subnet_cidrs may
overlap, not even partly; for example 10.10.2.0/23 overlaps 10.10.3.0/24.
This rule checks both lists, so it also reports an overlap between two public
blocks.
This was checked by the validation rule at variables.tf:100,3-13.

# public 10.10.0.0/15, 10.10.1.0/24
Every entry in public_subnet_cidrs must be inside vpc_cidr, for example
10.10.0.0/24 inside 10.10.0.0/16.
This was checked by the validation rule at variables.tf:52,3-13.

# public 10.10.0.0/24, 10.99.1.0/24; private 10.10.0.0/24 (one block for two AZs, and a duplicate)
(only the error above from variables.tf:52; no error for private_subnet_cidrs)

# private 10.10.10.0/24, 10.10.11.0 (prefix length missing)
Every entry in private_subnet_cidrs must be a valid IPv4 CIDR block written
with its network address, for example 10.10.10.0/24. ...
This was checked by the validation rule at variables.tf:79,3-13.
Every entry in private_subnet_cidrs must be inside vpc_cidr, for example
10.10.10.0/24 inside 10.10.0.0/16.
This was checked by the validation rule at variables.tf:88,3-13.

# vpc_cidr 10.0.0.0/8 (no input rule fails)
Error: expected "cidr_block" to contain a network Value with between 16 and 28 significant bits, got: 8
  with aws_vpc.this,
  on main.tf line 17, in resource "aws_vpc" "this":

# control: vpc_cidr 10.10.0.0/33 and duplicate AZs, expect_failures = [var.vpc_cidr] only
  run "qa_tmp_control_unexpected_failure"... fail
Each Availability Zone may appear only once.
This was checked by the validation rule at variables.tf:28,3-13.
```

The control shows that a run fails when an input that it does not list fails. A run that lists only `var.vpc_cidr` therefore also proves that no other input reported an error. With both inputs listed (`expect_failures = [var.vpc_cidr, var.azs]`), the same inputs passed.

R4-01, test-side check of the swap: two temporary runs at the end of `envs/dev/tests/nat_layout_wiring.tftest.hcl` passed the private CIDR list as `public_subnet_cidrs` and the public list as `private_subnet_cidrs`. The module outputs showed the swapped blocks, and the two asserts copied from `dev_network` failed:

```text
  run "qa_tmp_dev_asserts_catch_swap"... fail
Error: Test assertion failed
  on tests\nat_layout_wiring.tftest.hcl line 55, in run "qa_tmp_dev_asserts_catch_swap":
  55:     condition     = module.network.public_subnet_cidr_blocks == ["10.10.0.0/24", "10.10.1.0/24"]
    │ -   "10.10.10.0/24",
    │ -   "10.10.11.0/24"
    │ +   "10.10.0.0/24",
    │ +   "10.10.1.0/24"
(the private assert at line 60 failed the same way)
```

The file was then written back; `git status --short` showed it unchanged.

### 9.4 Status of the round 1 findings

| ID | Status | Fix (file and line at `ed57c66`) | Tests | QA check |
|---|---|---|---|---|
| R4-01 | Fixed (option A) | Outputs `public_subnet_cidr_blocks` (`modules/network/outputs.tf:19-22`) and `private_subnet_cidr_blocks` (`outputs.tf:29-32`) read `cidr_block` from the subnets, in the order of `azs` | `envs/dev/tests/dev.tftest.hcl`, run `dev_network`, asserts at lines 50-53 and 55-58. `modules/network/tests/network.tftest.hcl`: run `public_network`, assert at lines 97-100; run `private_subnets`, assert at lines 182-185; run `cidr_block_outputs_follow_azs_order` (lines 324-340, AZs reversed) | With the lists swapped at the module input, the root asserts fail (9.3). That is the effect of the swap in `envs/dev/main.tf` that the dev tried (`docs/learning/task-04.md:221`). QA could not repeat that edit: the tester may not edit `envs/dev/main.tf`. |
| R4-02 | Fixed, beyond the proposal | Containment rule for each subnet list: `variables.tf:52-67` (public) and `88-98` (private), with the expression from 6.1. Overlap rule on `private_subnet_cidrs`, `variables.tf:100-120`: every ordered pair of `concat(public, private)` with `i != j` is compared at the shorter prefix length of the pair | `network.tftest.hcl` runs `rejects_public_cidr_outside_vpc` (lines 476-485), `rejects_private_cidr_outside_vpc` (487-496), `rejects_private_cidr_equal_to_public` (498-507), `rejects_private_cidr_covering_public` (509-521), `rejects_overlapping_public_cidrs` (523-533) | 11 QA runs (9.5). The partial overlap is reported by the overlap rule, and a block larger than the VPC by the containment rule (9.3). New gap: R4-07. |
| R4-03 | Fixed | `can(cidrnetmask(x)) && try(cidrsubnet(x, 0, 0) == x, false)` for `vpc_cidr` (`variables.tf:14`), `public_subnet_cidrs` (`43-50`) and `private_subnet_cidrs` (`79-86`). `cidrnetmask` only accepts IPv4 [8]; `cidrsubnet(x, 0, 0)` returns the block written with its network address. The messages now say what the rule checks | `network.tftest.hcl` runs `rejects_ipv6_vpc_cidr` (409-417), `rejects_vpc_cidr_with_host_bits` (419-428), `rejects_ipv6_public_cidr` (430-438), `rejects_public_cidr_with_host_bits` (440-449), `rejects_ipv6_private_cidr` (451-459), `rejects_private_cidr_with_host_bits` (461-470) | Temporary runs: the same rule also rejects an IPv4-mapped IPv6 block (`vpc_cidr = "::ffff:10.10.0.0/112"`) and blocks with leading zeros (`010.010.000.000/16`, `10.10.010.0/24`). `cidrnetmask` reads leading zeros as decimal [8], so the comparison with the canonical form is what rejects them. The error now names the input and the rule (9.3), not `main.tf:80`. |
| R4-04 | Fixed | `modules/network/README.md:43` (`single_nat_gateway` row) and `docs/adr/0003-nat-gateway-layout.md:42` (Consequences): the first AZ holds the shared NAT gateway, and changing it replaces the NAT gateway and its Elastic IP. `README.md:90` lists `nat_layout_edge_cases.tftest.hcl` | QA runs `reordered_azs_single_nat` and `reordered_azs_nat_per_az` (round 1) | Read against the runs: the text matches |
| R4-05 | Fixed in the conventions | `docs/conventions.md:11` allows "a noun that names the purpose when it says more", with `aws_eip.nat` and `aws_vpc_endpoint.s3` as examples | None needed | `AGENTS.md:51` keeps the old wording (R4-11) |
| R4-06 | Closed, no change | Decision D-08 (`docs/plan.md` section 4): the S3 endpoint keeps the default policy | | `modules/network/main.tf` is unchanged since `1010485` |

### 9.5 Edge cases and QA runs

"Kept" runs are in `modules/network/tests/subnet_cidr_edge_cases.tftest.hcl` at `906bd5c`. "Temporary" runs were removed before the commit. Inputs list only the values that differ from the dev IP plan.

| Case | Input | Expected, with source | Observed | Run |
|---|---|---|---|---|
| Two adjacent blocks, no overlap | public `10.10.0.0/25`, `10.10.0.128/25`; private `10.10.1.0/24`, `10.10.2.0/23` | Accept. AWS splits a /24 into these two /25 blocks in its own example [6] | Accepted; both CIDR outputs equal the inputs | `accepts_adjacent_blocks` (lines 35-50), kept. A temporary copy with `10.10.0.192/26`, which is inside `10.10.0.128/25`, was rejected. |
| A /24 inside a /23, different first address | public `10.10.0.0/24`, `10.10.2.0/23`; private `10.10.3.0/24`, `10.10.11.0/24` | Reject: subnet blocks in a VPC cannot overlap [6] | Rejected, by the overlap rule only (9.3) | `rejects_private_block_inside_public_block` (55-64), kept. The dev's `rejects_private_cidr_covering_public` has the larger block in the other list. |
| The same, both blocks private | private `10.10.10.0/23`, `10.10.11.0/24` | Reject [6] | Rejected | `rejects_overlapping_private_blocks` (69-77), kept. No dev run has two overlapping private blocks. |
| Subnet equal to `vpc_cidr` | public `10.10.0.0/16`, `10.10.1.0/24` | Reject. A subnet may use the whole VPC block only as the single subnet of the VPC [6], and the module always has at least 4 subnets | The public rules accept it (equal counts as inside); the overlap rule on `private_subnet_cidrs` rejects it | `rejects_public_block_equal_to_vpc` (84-92), kept. Temporary: the same block as a private entry is rejected too. |
| Subnet larger than the VPC | public `10.10.0.0/15`, `10.10.1.0/24` | Reject | Rejected by the containment rule on `public_subnet_cidrs` (9.3) | `rejects_public_block_larger_than_vpc` (98-106), kept. No dev run depends on the prefix length comparison at `variables.tf:61`. If it were removed, the error would move to the overlap rule on the other input, and this run would fail. |
| Last block of the /16 | private `10.10.10.0/24`, `10.10.255.0/24` | Accept | Accepted. Temporary: the last /28, `10.10.255.240/28`, is accepted too | `accepts_last_block_of_vpc` (111-122), kept |
| First block after the /16 | private `10.10.10.0/24`, `10.11.0.0/24` | Reject | Rejected | `rejects_first_block_after_vpc` (124-132), kept |
| VPC prefix inside an octet | `vpc_cidr = "10.10.0.0/20"`; private `10.10.15.0/24`, then `10.10.16.0/24` | Accept the first, reject the second | As expected | Temporary |
| prod IP plan | `vpc_cidr = "10.20.0.0/16"`; public `10.20.0.0/24`, `10.20.1.0/24`; private `10.20.10.0/24`, `10.20.11.0/24`; `single_nat_gateway = false` | Accept (`docs/conventions.md`, "Environments and IP plan") | Accepted; 2 NAT gateways in the plan | `accepts_prod_ip_plan` (136-155), kept |
| 3 AZs, valid | `ap-southeast-1a` to `1c`, with `10.10.0.0/24` to `10.10.2.0/24` and `10.10.10.0/24` to `10.10.12.0/24` | Accept | Accepted | Temporary. `three_azs_single_nat` in `nat_layout_edge_cases.tftest.hcl` covers it too. |
| 3 AZs, only the third entries overlap | the same, with private `10.10.2.128/25` in the third AZ | Reject | Rejected | `rejects_overlap_in_third_az` (160-170), kept |
| `vpc_cidr` wrong, subnets outside it | `vpc_cidr = "10.20.0.5/16"` | Only the `vpc_cidr` error (`modules/network/README.md:45`) | As expected | `vpc_cidr_error_hides_subnet_errors` (178-188), kept |
| Both subnet lists wrong | public `10.10.0.0/24`, `10.99.1.0/24`; private `10.10.0.0/24` only | Only the public error (accepted point 3) | Only the containment error from `variables.tf:52` (9.3) | `public_error_hides_private_errors` (190-201), kept |
| Typo in a private block | private `10.10.10.0/24`, `10.10.11.0` | Two messages and no overlap message (accepted points 1 and 2) | The rules at `variables.tf:79` and `88` report it; the overlap rule does not (9.3) | Temporary. The rejection itself is the dev's `rejects_invalid_private_cidr`. |
| IPv4-mapped IPv6, leading zeros | see R4-03 in 9.4 | Reject | Rejected | Temporary |
| Subnet smaller than /28 | private `10.10.10.0/29`; then `10.10.10.10/32` | AWS allows IPv4 subnet blocks from /16 to /28 [6] | Both plans pass. No input rule and no provider check rejects them | Temporary; R4-07 |
| VPC larger than /16 | `vpc_cidr = "10.0.0.0/8"` | AWS allows IPv4 VPC blocks from /16 to /28 [7] | The module rules pass; the provider stops the plan at `main.tf:17` (9.3) | Temporary; R4-08 |

Why these runs are kept: the overlap and containment rules are index and prefix arithmetic. A later simplification, for example comparing only public blocks with private blocks, comparing only the first two indexes, or dropping the prefix length comparison, would pass every dev run but fail one of the kept runs.

The two runs at lines 178-201 pin the order that `modules/network/README.md:45` and the comments at `variables.tf:56-58` and `104-106` describe. Terraform checks the inputs in this order because the validation node of each input variable is referenceable as that variable, so everything that refers to the variable waits for its rules [9], and the graph walker skips every node whose dependency failed [10]. If a Terraform upgrade changes this, the two runs fail, and the README and the comments need an update; the rules still reject the wrong inputs.

Each reject run at lines 55-170 differs from an accepted input in one value, so a rule that stopped rejecting would make its run fail with a missing expected failure. QA could not edit `variables.tf` to watch the runs fail: the tester may not edit `.tf` files outside `tests/`.

- [6] Subnet CIDR blocks: https://docs.aws.amazon.com/vpc/latest/userguide/subnet-sizing.html (read 2026-12-22)
- [7] VPC CIDR blocks, "IPv4 VPC CIDR blocks": https://docs.aws.amazon.com/vpc/latest/userguide/vpc-cidr-blocks.html (read 2026-12-22)
- [8] Terraform `cidrnetmask` function: https://developer.hashicorp.com/terraform/language/functions/cidrnetmask (read 2026-12-22)
- [9] Terraform v1.17.3 source, `internal/terraform/node_variable_validation.go`, `ReferenceableAddrs` and `References`: https://raw.githubusercontent.com/hashicorp/terraform/v1.17.3/internal/terraform/node_variable_validation.go (read 2026-12-22)
- [10] Terraform v1.17.3 source, `internal/dag/walk.go`, `walkVertex`: https://raw.githubusercontent.com/hashicorp/terraform/v1.17.3/internal/dag/walk.go (read 2026-12-22)

### 9.6 Statements in sections 1 to 8 that no longer hold

- Section 6, R4-02, last sentence: "Partial overlaps, for example a `/23` that covers a `/24`, would still be caught only by AWS." The sentence described the validations proposed in 6.1. At `ed57c66` the overlap rule (`variables.tf:100-120`) rejects partial overlaps during the plan: runs `rejects_private_cidr_covering_public`, `rejects_private_block_inside_public_block`, `rejects_overlapping_private_blocks` and `rejects_overlap_in_third_az`. The sentence no longer holds.
- Section 6.1: the overlap rule replaced the proposed `distinct` check and also rejects duplicates. The containment check is the one proposed there.
- Summary and section 5.3: the rows "A private CIDR block equal to a public one", "Private CIDR blocks outside the VPC", "IPv6 CIDR block" and "Host bits set" are now stopped by the module input rules during the plan, not by AWS or by the provider at `main.tf:80`.
- Section 4: S-01 points to the old validity rule at `variables.tf:55-58`; it is now at `79-86`, and `private_subnet_cidrs` has 4 rules. S-13: the module now has 9 outputs; the root still has 7.
- Section 8 still holds; 9.9 lists what round 2 adds.

### 9.7 New findings

No blocker or major finding.

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R4-07 | minor | `modules/network/variables.tf:43-50`, `79-86` | Subnet blocks smaller than /28 pass every input rule. AWS allows IPv4 subnet blocks from /16 to /28 [6], and the AWS provider does not check the size of `aws_subnet.cidr_block`: temporary runs with `10.10.10.0/29` and `10.10.10.10/32` passed the plan. The mock still runs the provider's own checks; one of them stopped the /8 VPC in 9.3. The lower bound already holds, because a subnet must be inside the VPC and the provider requires a VPC block from /16 to /28 (R4-08). As in R4-02, AWS would reject such a subnet only while the change is made, when the Elastic IP (it depends on no subnet) and maybe the NAT gateway already exist and bill (Terraform behavior, not run against AWS). The IP plan uses /24 blocks only, so no current input is affected. | Cheap: add `tonumber(split("/", cidr)[1]) <= 28` to the IPv4 rule of both subnet lists, or a separate rule with its own message, and one `expect_failures` run with a /29 block. Under D-13, fix it at the start of the next task. |
| R4-08 | info | `modules/network/variables.tf:10-16`; `modules/network/main.tf:17` | A VPC block outside /16 to /28, for example `10.0.0.0/8`, passes the `vpc_cidr` rule. The AWS provider stops it during the plan ("between 16 and 28 significant bits"), so nothing is created, but the error points to `main.tf:17` instead of the input, as R4-03 did before the fix (9.3). | Optional: also check `16 <= prefix <= 28` in the `vpc_cidr` rule, so that the message names the input. |
| R4-09 | info | `modules/network/README.md:80-92`; `docs/learning/task-04.md:27` | The README test list and the learning note ("Tester thêm 2 file test") do not mention `subnet_cidr_edge_cases.tftest.hcl`, which QA adds in this round. | One line in each. The dev can add them with R4-07. |
| R4-10 | info | `docs/learning/task-04.md:206` | The heading "Các luật kiểm CIDR (QA vòng 3, R4-02 và R4-03)" names round 3. This review is round 2. | Write "QA vòng 2", or drop the round number. |
| R4-11 | info | `AGENTS.md:51`; `docs/plan.md` section 2 (local file) | After R4-05, `docs/conventions.md:11` allows a purpose noun for the only resource of a type, but `AGENTS.md:51` and the plan still say "dùng `this` hoặc `main` khi module chỉ có một resource cùng loại". `AGENTS.md` names the conventions as its source, so the code still follows a written rule, but the two texts now differ. | The tech lead may copy the new wording into `AGENTS.md:51` and the plan. |

### 9.8 Not checked, and why

- AWS behavior: the error for a /29 subnet at creation, and which resources exist when it fails (R4-07). No credentials, and the tester may not call AWS.
- The dev's four code mutations in `docs/learning/task-04.md:213` (`max` instead of `min`, containment rule off, network address part removed, `cidrhost` back in the private rule) and the swap in `envs/dev/main.tf` (line 221 of the note): repeating them needs edits outside `tests/`. 9.3 has the test-side equivalent of the swap.
- The CI `checks` job: the branch is not pushed yet.
- Line endings and ASCII by bytes: no allowed command reads bytes. `git diff --check f5682ed..HEAD` and `git diff --cached --check` before `906bd5c` printed nothing, and `.gitattributes:3` normalizes text files to LF.
- The cause of `File association not found for extension .py` in the Checkov step (9.3).

### 9.9 Manual checks for the PO

Section 8 still applies. Round 2 adds no resource and no root output, so the numbers there stay the same:

- [ ] `terraform plan -out=tfplan` in `envs/dev` prints `Plan: 20 to add, 0 to change, 0 to destroy.` from an empty state, or `11 to add` on top of the Task 3 resources (`main.tf` did not change since round 1). The private subnets show `10.10.10.0/24` and `10.10.11.0/24`.
- [ ] `terraform output` in `envs/dev` lists the same 7 outputs as before. `public_subnet_cidr_blocks` and `private_subnet_cidr_blocks` are outputs of the module only; the root tests read them.
- [ ] If a plan stops with `Invalid value for variable`, read the message and the rule line it names in `modules/network/variables.tf`, fix `terraform.tfvars` and plan again. When both subnet lists are wrong, the plan reports the public list first and the private list only after that fix (accepted point 3).
