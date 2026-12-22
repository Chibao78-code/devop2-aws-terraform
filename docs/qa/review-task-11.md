# QA review: Task 11 (prod environment from the same modules), the compare step and the Task 10 fixes

| Item | Value |
|---|---|
| Reviewer | Tester agent (`tester`) |
| Date | 2026-12-22 |
| Branch | `task-11-prod`, compared with `4ec61d5` |
| Commits reviewed | `git diff 4ec61d5..HEAD`: `fb797ba` (tech lead, compare step in `scripts/check.ps1`), `b4fc99c` (BA, evidence of Task 10), `da44fd0` (R10-01), `2d23aaf` (R10-03), `4643c1c` (R10-06), `b7ca4c9` (skip `CKV2_AWS_19`), `a024edc` (`envs/prod`), `d8f9e98` (runbook, prod teardown), `e17e2f3` (learning note). HEAD was `e17e2f3`; `git status --short` was empty before QA started. |
| Reviewed against | `docs/backlog/task-11.md` (Scope, Acceptance criteria); issue "Task 11" in `scripts/create-task-issues.ps1` (3 criteria); `docs/evidence/task-11.md`; `docs/conventions.md`, "Environments and IP plan"; `docs/qa/review-task-10.md`, section 6; `docs/team.md`, section 5.2 |
| Tools | Terraform v1.17.3 on windows_amd64; AWS provider 6.75.0 (mocked); archive provider 2.8.1 (real); TFLint 0.66.0 with ruleset AWS 0.50.0; Checkov 3.4.15; Node.js v26.15.1; Windows PowerShell 5.1. `pwsh` 7 was not run (not on the tester's command list). |

Line numbers refer to the files at `e17e2f3`, and to the QA test file at the QA commit.

Severity scale, as in `docs/qa/review-task-02.md`:

- **blocker**: wrong or insecure behavior, or a broken quality gate. Fix before the pull request merges or before anything is deployed.
- **major**: a requirement from the backlog, the plan or the conventions is missing or unproven. Fix before Task 11 is marked done.
- **minor**: a gap in code, tests, validation or documentation with low risk. Fix at the start of the next task.
- **info**: an observation or a question. No change required.

## Summary

- No blocker and no major finding. Two minor findings on the compare step (R11-01, R11-02) and five info findings (section 6).
- Each of the 3 issue criteria and each of the 15 backlog criteria has a passing test, a reading check or a step in the PO checklist (section 3).
- `scripts/check.ps1` exits 0 on `e17e2f3`; every Summary line is PASS, including `compare envs (dev, prod)` and `terraform init/validate/test (envs/prod)`. Checkov at the repository root: 101 passed, 0 failed, 25 skipped.
- Every value in `envs/prod/terraform.tfvars` matches `docs/conventions.md`. The prod test catches each wrong value QA tried through `-var`: shared NAT, `t3.micro`, min 3, max 4, target 60, protection off, `environment = "dev"` (2.3).
- Plan size measured with the mock provider: `Plan: 41 to add, 0 to change, 0 to destroy.` from an empty state, as the learning note says. The teardown override plans `Plan: 0 to add, 1 to change, 0 to destroy.` on a mocked deployed prod, with the single change `enable_deletion_protection = true -> false` on `module.alb.aws_lb.this`, as the runbook says (2.4).
- The compare step is correct for what the backlog asks, and it runs on Windows PowerShell 5.1. It does not check the value of the backend key (R11-01) and does not see `*.tf.json` files (R11-02).
- R10-01, R10-03 and R10-06 are fixed (section 4).
- QA added 5 runs in `envs/prod/tests/qa_prod_teardown.tftest.hcl`, all passing (section 5).

## 1. Commits and files

### 1.1 Commits

From `git log --oneline 4ec61d5..HEAD` and `git diff --stat 4ec61d5..HEAD` (22 files, 1336 insertions, 66 deletions):

| Commit | Message | Main files |
|---|---|---|
| `fb797ba` | ci(check): fail when the dev and prod roots differ (task 11) | `scripts/check.ps1` |
| `b4fc99c` | docs(evidence): offer CLI and console as equal ways to run the instance failure drill (task 10) | `docs/evidence/task-10.md` |
| `da44fd0` | fix(compute): validate the instance refresh percentages, minimum 0 to 100 and maximum 100 to 200, with tests (task 10) | `modules/compute/main.tf`, `variables.tf`, `README.md`, `tests/refresh_percentages.tftest.hcl` |
| `2d23aaf` | fix(scripts): accept only a whole number above 0 for RATE in the k6 load test, with tests (task 10) | `scripts/loadtest.js`, `app/test/qa-task10-loadtest.test.js` |
| `4643c1c` | docs(runbook): pass the Region to every drill command and describe the CLI and the console as two equal ways to fail an instance (task 10) | `docs/runbook.md` |
| `b7ca4c9` | chore(network): record the Elastic IP check as a false positive with one NAT gateway per AZ (task 11) | `modules/network/main.tf`, `README.md`, `docs/adr/0007-checkov-exceptions.md` |
| `a024edc` | feat(prod): add the prod root from the same root files as dev, with the prod inputs, lock file and tests (task 11) | `envs/prod/*`, `envs/dev/main.tf` (comments only) |
| `d8f9e98` | docs(runbook): turn off deletion protection with a command-line override, then tear prod down and check that nothing is left (task 11) | `docs/runbook.md` |
| `e17e2f3` | docs(learning): explain one set of root files with two input files, the compare step, two NAT gateways and the prod teardown (task 11) | `docs/learning/task-11.md`, `docs/runbook.md` |

### 1.2 Files

| File | How reviewed |
|---|---|
| `scripts/check.ps1:141-201` (compare step) | Line by line; run on Windows PowerShell 5.1; edge cases by reading (2.5) |
| `envs/prod/main.tf`, `variables.tf`, `outputs.tf`, `providers.tf`, `terraform.tf` | `git diff --no-index --stat envs/dev envs/prod`: only `terraform.tf` (1 line) and `terraform.tfvars` differ among the top-level files; read for hard-coded `dev` |
| `envs/prod/terraform.tfvars` | Each value against `docs/conventions.md` (2.3) |
| `envs/prod/.terraform.lock.hcl` | Read; identical to `envs/dev/.terraform.lock.hcl` (no line in the `--no-index` diff) |
| `envs/prod/tests/prod.tftest.hcl` | Read, run, mutated through `-var` (2.3) |
| `envs/dev/main.tf` | Diff: comments only |
| `modules/network/main.tf`, `README.md`, ADR 0007 | Diff; Checkov per root; [check definition](https://github.com/bridgecrewio/checkov/blob/main/checkov/terraform/checks/graph_checks/aws/EIPAllocatedToVPCAttachedEC2.yaml) (read 2026-12-22) (2.6) |
| `modules/compute/*` (R10-01), `scripts/loadtest.js`, `app/test/qa-task10-loadtest.test.js` (R10-03) | Diff, run |
| `docs/runbook.md` (R10-06, "Tear down prod (Task 11)"), `docs/learning/task-11.md`, `docs/evidence/task-10.md`, `docs/evidence/task-11.md` | Commands and claims (2.4, 5.2); checklist (section 8) |

## 2. Commands and main output

### 2.1 Quality gate

From the repository root, on `e17e2f3`:

```text
PS> $env:TF_PLUGIN_CACHE_DIR = 'C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\plugin-cache'; powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
==> compare envs (dev, prod)
...
PASS  terraform init (envs/dev)
PASS  terraform validate (envs/dev)
PASS  terraform test (envs/dev)
PASS  terraform init (envs/prod)
PASS  terraform validate (envs/prod)
PASS  terraform test (envs/prod)
PASS  tflint --init
PASS  tflint --recursive
PASS  checkov
PASS  node --test (app)

All checks passed.
(exit code 0)

PS> checkov --config-file .checkov.yaml
Passed checks: 101, Failed checks: 0, Skipped checks: 25
```

Per folder:

```text
envs/prod (before QA)                  Success! 6 passed, 0 failed.
envs/prod, qa_prod_teardown.tftest.hcl Success! 5 passed, 0 failed.
modules/compute, refresh_percentages   Success! 7 passed, 0 failed.
app (node --test)                      tests 70, pass 70, fail 0
```

### 2.2 dev and prod top-level files

```text
PS> git diff --no-index --stat envs/dev envs/prod
 envs/{dev => prod}/terraform.tf      |   2 +-
 envs/{dev => prod}/terraform.tfvars  |  32 +--
 (plus tests/ and the ignored build/ folder)
```

`envs/prod/terraform.tf:23` is `key = "prod/terraform.tfstate"`; dev has `dev/terraform.tfstate`. `main.tf`, `variables.tf`, `outputs.tf`, `providers.tf` and `.terraform.lock.hcl` are identical.

Hard-coded `dev` in the root files, by reading: none as a value. `main.tf:10` builds names from `var.environment`; `main.tf:68-69` builds paths from `path.root` (R11-05). `variables.tf:10-13` lists `"dev"` in the validation of `environment`, which is a rule, not a value.

### 2.3 Prod values and mutations

| Input | `envs/prod/terraform.tfvars` | `docs/conventions.md` | Test (file `envs/prod/tests/prod.tftest.hcl`) | Mutation (`terraform test -no-color "-var=..."`) |
|---|---|---|---|---|
| `vpc_cidr` | `10.20.0.0/16` (line 11) | 10.20.0.0/16 | `prod_network`, line 100 | `10.10.0.0/16`: fails (module validation: subnets outside the VPC) |
| `public_subnet_cidrs` | `10.20.0.0/24`, `10.20.1.0/24` | same | `prod_network`, line 107 | not mutated (list on the command line); exact list compare |
| `private_subnet_cidrs` | `10.20.10.0/24`, `10.20.11.0/24` | same | `prod_network`, line 112 | not mutated; exact list compare |
| `single_nat_gateway` | `false` (line 19) | 1 NAT per AZ | `prod_network`, lines 118 and 123; `prod_nat_gateways_are_two_different_gateways`, line 140 | `true`: 2 runs fail (lines 118, 123, 140) |
| `instance_type` | `t3.small` (line 29) | t3.small | `prod_compute`, line 171 | `t3.micro`: fails |
| `asg_min_size`, `asg_max_size` | 2, 6 (lines 30-31) | 2 / 6 | `prod_compute`, line 176 | min 3: fails; max 4: fails |
| `requests_per_target` | 500 (line 34) | 500 | `prod_compute`, line 181 | 60: fails |
| `alb_deletion_protection` | `true` (line 26) | on | `prod_alb`, lines 149 and 155 | `false`: fails |
| `app_port` | 3000 (line 22) | 3000 | `prod_alb`, line 160 | not mutated |
| `environment` | `prod` (line 6) | prod | `prod_network`, line 91; key `prod_release_and_role`, line 190; role `app/prod/*`, line 195; names, line 215 | `dev`: 3 runs fail, including the artifact key (`app/dev/...`) and the role (`arn:aws:s3:::devop2-artifacts-abc123/app/dev/*`) |
| `region`, `azs`, `owner`, `repository_url` | same as dev | same | `prod_network`, line 96 (region, AZs) | not mutated |

The `-var` mutations work because a command-line value overrides `terraform.tfvars` in `terraform test`, as it does in `plan`. No file was edited.

### 2.4 Plan sizes (mock provider)

A temporary test file with one `command = plan` run, run with `-no-color -verbose` and the output written to `envs/prod/build/`:

```text
Plan: 41 to add, 0 to change, 0 to destroy.
```

This matches `docs/learning/task-11.md`, step 1 (41 = 39 of dev + 1 Elastic IP + 1 NAT gateway). The same file with a first run that creates prod (mock) and a second plan run with `alb_deletion_protection = false`:

```text
  # module.alb.aws_lb.this will be updated in-place
  ~ resource "aws_lb" "this" {
      ~ enable_deletion_protection = true -> false
Plan: 0 to add, 1 to change, 0 to destroy.
```

This matches the runbook, "Tear down prod (Task 11)", step 2. The teardown count `41 to destroy` is derived from the 41 above. A real plan also reads the data sources; the counts above are managed resources only, like a real plan.

### 2.5 Compare step (`scripts/check.ps1:141-201`)

What it does, by reading:

- `Get-RootFileText` (lines 144-152) reads with `[System.IO.File]::ReadAllText`, removes every CR, splits on LF; for `terraform.tf` it drops every line that matches `^\s*key\s*=`.
- `Compare-EnvironmentRoot` (lines 154-183) lists the files with `Get-ChildItem -File` whose `Extension` is `.tf`, reports names that exist on one side only, and compares the text of the common files with `-cne` (case-sensitive).
- Lines 185-201: runs only when both `envs/dev` and `envs/prod` exist, prints each difference, and stops with `Stop-WithFailure`.

Checks:

| Question | Result | How |
|---|---|---|
| Runs on Windows PowerShell 5.1 | Yes | The full run in 2.1 used `powershell` 5.1; `return , $problems`, `-cne`, `ReadAllText` and nested `Join-Path` are 5.1 features |
| ASCII only | Yes | `git diff 4ec61d5..HEAD --stat "-G[^ -~]" -- scripts/check.ps1` lists nothing |
| CRLF against LF | Ignored, as the backlog asks | `.Replace("`r", '')` before the compare; a BOM is also ignored, because `ReadAllText` strips it |
| Trailing newline missing on one side | Detected | The split gives one more empty element on the side with the newline |
| A comment change in `envs/prod/main.tf` | Detected | Shown by the tech lead (FAIL with `main.tf differs between envs/dev and envs/prod`); consistent with `-cne` |
| File name case on Linux | Partly | `-notcontains` and `-eq '.tf'` ignore case. With `main.tf` in dev and only `Main.tf` in prod on Linux, the name check passes and `ReadAllText` then throws `FileNotFoundException`, so the script stops with an exception instead of the step's message (R11-03). On Windows the file system ignores case, so the content is compared |
| Value of the backend key | Not checked | Every `key =` line of `terraform.tf` is dropped, so `key = "dev/terraform.tfstate"` in prod passes (R11-01) |
| `*.tf.json` files | Not compared | Their `Extension` is `.json` (R11-02) |
| `terraform.tfvars`, `tests/`, lock file, `backend.hcl` | Not compared, as the backlog asks | `terraform.tfvars` is covered by the prod tests (2.3); the lock files are identical today (R11-04) |
| Hidden files on Windows | Not listed | `Get-ChildItem` without `-Force` skips files with the Hidden attribute; Terraform still loads them (R11-04) |

### 2.6 Checkov `CKV2_AWS_19`

```text
PS> checkov -d envs/prod --framework terraform --check CKV2_AWS_19 --compact
Passed checks: 0, Failed checks: 0, Skipped checks: 2
PS> checkov -d envs/dev --framework terraform --check CKV2_AWS_19 --compact
Passed checks: 0, Failed checks: 0, Skipped checks: 1
```

The skip covers both Elastic IPs of prod and the one of dev. The check definition accepts an `aws_eip` that is connected to an `aws_nat_gateway`, and each `aws_eip.nat` is the `allocation_id` of the NAT gateway with the same key (`modules/network/main.tf:91-118`), so the reason in ADR 0007 is consistent with the definition. QA could not see the result without the skip: Checkov has no switch that ignores inline skips, and the tester may not edit `modules/`. The claim that the failing Elastic IP changes between runs is not reproduced (R11-05).

## 3. Acceptance criteria and their checks

### 3.1 Issue "Task 11" in `scripts/create-task-issues.ps1`

| Criterion | Check |
|---|---|
| envs/prod has no logic that envs/dev does not have | Compare step, `scripts/check.ps1:185-201` (PASS in 2.1); `git diff --no-index` (2.2) |
| prod has two NAT gateways, t3.small instances, CIDR 10.20.0.0/16 and ALB deletion protection | `envs/prod/tests/prod.tftest.hcl`: runs `prod_network` (lines 100, 123), `prod_nat_gateways_are_two_different_gateways` (line 140), `prod_compute` (line 171), `prod_alb` (lines 149, 155); PO checklist |
| The runbook explains how to tear down prod | `docs/runbook.md`, "Tear down prod (Task 11)"; QA run `qa_teardown_override_changes_only_protection`; PO checklist |

### 3.2 Backlog `docs/backlog/task-11.md`

| # | Criterion | Check | Result |
|---|---|---|---|
| 1 | Compare step passes; files identical; `terraform.tf` differs only in the key | 2.1, 2.2 | Pass |
| 2 | Compare step fails on a difference, shown by the tech lead | Tech lead run (comment in `envs/prod/main.tf`, FAIL with the file name, reverted); `git status` empty at QA start | Pass (shown by the tech lead, not re-run by QA, who may not edit `envs/prod/main.tf`) |
| 3 | `vpc_cidr` and subnet blocks of prod | `prod_network`, lines 100, 107, 112 | Pass; mutation of `vpc_cidr` fails |
| 4 | 2 NAT gateways | `prod_network`, line 123; `prod_nat_gateways_are_two_different_gateways`, line 140 | Pass; mutation fails |
| 5 | `instance_type`, `min_size`, `max_size`, `requests_per_target` are `t3.small`, 2, 6, 500 | `prod_compute`, lines 171, 176, 181 | Pass; mutations fail |
| 6 | `module.alb.deletion_protection` is `true` | `prod_alb`, line 155 | Pass; mutation fails |
| 7 | Group `devop2-prod-app`; key starts with `app/prod/app-` | `prod_names_and_tags`, line 215; `prod_release_and_role`, line 190 | Pass; mutation of `environment` fails |
| 8 | dev still passes and checks `t3.micro`, 2, 4, 60 | `envs/dev/tests/compute_wiring.tftest.hcl`, run `dev_compute` (line 74), asserts at lines 93-106 | Pass |
| 9 | Lock file with both platforms, same versions as dev | `envs/prod/.terraform.lock.hcl`: `archive` 2.8.1 and `aws` 6.75.0, two `h1:` hashes each; identical to dev (2.2) | Pass |
| 10 | No value contains `dev`; names from `var.environment`, paths from `path.module` | Reading (2.2) | Pass; `path.root` is used, which is the same folder in a root module (R11-05) |
| 11 | Runbook section with the steps | `docs/runbook.md`, "Tear down prod (Task 11)", steps 1-5 | Pass: order init, plan with the override, check, teardown with the same override, read-only check of load balancer, NAT gateways, Elastic IPs and instances |
| 12 | Engineer saves the prod "Plan:" line | PO checklist; expected 41 measured (2.4) | PO |
| 13 | Short deployment, console checks | PO checklist | PO |
| 14 | Teardown with the runbook, `0 to add, 1 to change, 0 to destroy`, nothing left | PO checklist; mock plan in 2.4 | PO |
| 15 | Checkov reports no failed check; prod adds no new skip | 2.1: 0 failed. A new skip `CKV2_AWS_19` was added in `modules/network` | Pass for "no failed check"; the "no new skip" part is not met as written, with a reason in ADR 0007 (R11-05) |

## 4. Fixes from the Task 10 review

| ID | Fix | Check | Result |
|---|---|---|---|
| R10-01 | `modules/compute/variables.tf:134-166`: two inputs with validation 0-100 and 100-200; `main.tf:226-235`: precondition adds `min <= 100` and keeps the gap check | `modules/compute/tests/refresh_percentages.tftest.hcl`, 7 runs, including `rejects_min_healthy_percentage_above_100` and `rejects_gap_above_100` | Fixed. The roots do not pass the inputs, so dev and prod keep 100/200 |
| R10-03 | `scripts/loadtest.js:46-57`: `positiveInteger` accepts `^[1-9][0-9]*$` only | `app/test/qa-task10-loadtest.test.js`, 3 new tests (`2.5`, `0`, `-3`, `+3`, `''`, `' '`, `1e2`, `abc`, `03`, `Infinity` rejected) | Fixed. The dev added tests to a QA file and changed no existing assertion (diff shows additions only) |
| R10-06 | `docs/runbook.md`, "Incident drills": every `aws` command has `--region ap-southeast-1`; drill 1 has method A (CLI) and method B (console) with separate expected results; `docs/evidence/task-10.md` asks which method was used | Reading | Fixed |

## 5. QA tests and claims

### 5.1 Gaps found and covered

| Case | Before QA | QA run in `envs/prod/tests/qa_prod_teardown.tftest.hcl` |
|---|---|---|
| The teardown override turns protection off on a deployed prod and changes no other prod input | Not tested | `qa_prod_deployed_with_protection_on` (`command = apply`, mock), then `qa_teardown_override_changes_only_protection` |
| `alb_deletion_protection = null` in prod | Tested in dev only | `qa_rejects_null_deletion_protection` |
| An unknown environment name | Not tested in prod | `qa_rejects_unknown_environment` (`staging`) |
| `asg_min_size = 1` in prod | Tested in dev only | `qa_rejects_min_size_below_two` |

All 5 runs pass on the current code; none needed a code change.

### 5.2 Claims checked in the learning note and the runbook

| Claim | Where | Result |
|---|---|---|
| `Plan: 41 to add` from an empty state | `task-11.md`, step 1 | Confirmed, measured (2.4) |
| `0 to add, 1 to change, 0 to destroy` for the override | runbook step 2; `task-11.md`, step 2 | Confirmed with the mock provider (2.4) |
| `41 to destroy`, `Resources: 41 destroyed` | runbook step 4 | Derived from 41; consistent |
| `envs/prod` 6 passed, `envs/dev` 20 passed, `modules/compute` 82 passed | `task-11.md`, file table | prod 6 confirmed; dev and compute pass in `check.ps1` (2.1), counts not re-counted |
| Checkov 101 / 0 / 25 | `task-11.md`, "Checkov" | Confirmed (2.1) |
| A `-var` on the command line comes after `terraform.tfvars` | runbook, `task-11.md` | Consistent with the cited Terraform page and with the `-var` mutations in 2.3 |
| `describe-nat-gateways --filter` (singular) | runbook step 5 | Correct: this command uses `--filter`, unlike `describe-addresses --filters` |
| Elastic IPs and instances carry `Environment = prod` | runbook step 5 | Consistent: `default_tags` reach `aws_eip`; instances get the tags from the launch template (`prod_names_and_tags`, line 225) |

No internal decision code and no reference to files outside Git: `git diff 4ec61d5..HEAD --stat` with `-G` for `D-` followed by a digit, `plan.md`, `handoff.md` and the Vietnamese word for "decision" followed by a number lists nothing. The QA IDs (`R4-01`, `R6-01`, `R10-0x`) point to committed files in `docs/qa/`.

## 6. Findings

No blocker or major finding.

| ID | Severity | File and line | Finding | Recommendation |
|---|---|---|---|---|
| R11-01 | minor | `scripts/check.ps1:148-150` | The compare step drops every `key =` line of `terraform.tf` before the compare, so it never checks the value. `key = "dev/terraform.tfstate"` in `envs/prod/terraform.tf` would pass the step and every test (a test cannot read the backend), and prod would then plan against the dev state. Today the value is right (`envs/prod/terraform.tf:23`). | Tech lead: in the compare step, also require that the key line of each root is `key = "<folder name>/terraform.tfstate"`. |
| R11-02 | minor | `scripts/check.ps1:157-158` | Only files with the extension `.tf` are listed. Terraform also loads `*.tf.json` (and `*_override.tf.json`), whose `Extension` is `.json`, so a prod-only `extra.tf.json` adds logic without a failure. | Tech lead: list names that end with `.tf` or `.tf.json`. |
| R11-03 | info | `scripts/check.ps1:162`, `:167`, `:172`, `:176-177` | Name checks ignore case (`-notcontains`), but Linux file names are case-sensitive. A `Main.tf` against `main.tf` on the CI runner stops the script with a `FileNotFoundException` from `ReadAllText` instead of the step's message. It still fails, so nothing slips through. | Optional: compare names with `-cnotcontains` or a case-sensitive set. |
| R11-04 | info | `scripts/check.ps1:157-158`; backlog, Scope | Not compared, as the backlog asks: the lock files (identical today, 2.2) and files with the Windows Hidden attribute (`Get-ChildItem` without `-Force`). Terraform loads a hidden `.tf` file on Windows. | Optional: compare `.terraform.lock.hcl` too, so the two roots cannot lock different provider versions; add `-Force`. |
| R11-05 | info | `docs/backlog/task-11.md`, criteria 10 and 15; `modules/network/main.tf:92`; `docs/adr/0007-checkov-exceptions.md` (`CKV2_AWS_19` row); `envs/prod/main.tf:68-69` | (a) The backlog says "prod adds no new skip"; this branch adds `CKV2_AWS_19`. The reason is consistent with the check definition (2.6), but the claim that the failing Elastic IP changes between runs is not reproduced by QA. The skip must be listed for the PO with the other new skips. (b) The backlog says `path.module`; the roots use `path.root`, which is the same folder in a root module. | Tech lead: list the skip in the report to the PO; no code change. |
| R11-06 | info | `envs/prod/build/tmp-plan-count.txt` (ignored by Git) | A scratch file from the tech lead's plan count is left in the ignored `build/` folder. | Tech lead: delete it with the QA scratch files (section 7). |
| R11-07 | info | `docs/learning/task-11.md`, "Quota" | The note says that 4 vCPU are enough because the session needs no instance refresh. If the AMI parameter changes between the deployment and the teardown, the protection-off plan also changes the launch template and starts a refresh to 4 instances (8 vCPU); the runbook step 2 tells the PO to stop in that case. | PO: stop at step 2 if the plan shows more than 1 change, as the runbook says. |

## 7. Not checked, and why

- Anything that needs AWS: the prod plan with real data sources, the deployment, the console checks, the teardown, the read-only checks after it. No credentials, and the tester may not call AWS. They are in the PO checklist.
- The compare step on `pwsh` 7 on Linux: `pwsh` is not on the tester's command list. Checked by reading (2.5).
- The tech lead's mutation of `envs/prod/main.tf`: the tester may not edit files outside `tests/`. Consistent with the code (2.5).
- `CKV2_AWS_19` without the skip: Checkov cannot ignore inline skips, and the tester may not edit `modules/network` (2.6).
- t3.small vCPU count: needs AWS (`aws ec2 describe-instance-types`); left to the PO.

Scratch files left by QA (the tester cannot delete files; please delete them before the next run of `check.ps1`, because the first one is a test file that `terraform test` runs):

- `envs/prod/tests/tmp_qa_plan_count.tftest.hcl`
- `envs/prod/build/tmp-qa-plan-count.txt`
- `envs/prod/build/tmp-qa-override-plan.txt`

## 8. Manual checks for the PO after the deployment

These follow `docs/evidence/task-11.md`, `docs/runbook.md` ("Tear down prod (Task 11)") and `docs/learning/task-11.md`. Every `aws` command here only reads, except the steps marked **changes AWS**. Do not paste the account ID: the ARNs of the load balancer, the target group and the group contain it; VPC, subnet, NAT gateway and instance IDs and the DNS name of the load balancer do not.

Local checks:

- [ ] `scripts/check.ps1` (no `-Skip*`): the Summary has PASS for `compare envs (dev, prod)`, `terraform init (envs/prod)`, `terraform validate (envs/prod)`, `terraform test (envs/prod)` and `terraform test (envs/dev)`.
- [ ] `git status app` prints nothing before the plan (a change in `app/` changes the version and the plan).

Before the plan, in `envs/prod`:

- [ ] `aws sts get-caller-identity`: `Arn` ends with `user/devop2-admin`.
- [ ] `aws ec2 describe-instance-types --instance-types t3.small --query "InstanceTypes[0].VCpuInfo.DefaultVCpus" --region ap-southeast-1` prints the vCPU count (expected 2); the quota `L-1216C47A` covers at least 2 instances, and 4 if an instance refresh could start.
- [ ] `envs/prod/backend.hcl` has one line, `bucket = "<state bucket name>"`, and `git status` does not list it.
- [ ] `terraform init -backend-config=backend.hcl` prints `Terraform has been successfully initialized!`.

Plan and deployment:

- [ ] `terraform plan -out=tfplan` prints `Plan: 41 to add, 0 to change, 0 to destroy.` from an empty prod state. Any other number: stop and send the plan to the team.
- [ ] In the plan: `module.network.aws_vpc.this` with `cidr_block = "10.20.0.0/16"`; `module.network.aws_nat_gateway.this["ap-southeast-1a"]` and `["ap-southeast-1b"]`; `module.alb.aws_lb.this` with `name = "devop2-prod-alb"` and `enable_deletion_protection = true`; `module.compute.aws_launch_template.this` with `instance_type = "t3.small"`; the group with `min_size = 2`, `max_size = 6`; the policy with `target_value = 500`; output `artifact_key = "app/prod/app-<12 hex>.zip"`.
- [ ] **changes AWS**: `terraform apply tfplan` prints `Apply complete! Resources: 41 added, 0 changed, 0 destroyed.`
- [ ] The state bucket contains the object `prod/terraform.tfstate`, and `dev/terraform.tfstate` is unchanged (R11-01).

Console checks:

- [ ] VPC `devop2-prod-vpc`: CIDR `10.20.0.0/16`; public subnets `10.20.0.0/24` and `10.20.1.0/24`, private `10.20.10.0/24` and `10.20.11.0/24`, one of each in `ap-southeast-1a` and `ap-southeast-1b`.
- [ ] NAT gateways: 2 in the Available state, one in each public subnet. CLI: `aws ec2 describe-nat-gateways --region ap-southeast-1 --filter "Name=tag:Environment,Values=prod" "Name=state,Values=available" --query "NatGateways[].[NatGatewayId,SubnetId]" --output table` shows 2 rows with different subnets.
- [ ] Each private route table sends `0.0.0.0/0` to the NAT gateway of its own AZ (`...-private-ap-southeast-1a` to the NAT gateway in the `1a` public subnet, the same for `1b`), and the S3 prefix list to `vpce-...`.
- [ ] EC2: 2 instances of type `t3.small` in the private subnets, without public IPv4 addresses (the `describe-instances` command of the evidence prints an empty last column).
- [ ] Load balancer `devop2-prod-alb`: active, internet-facing, tab **Attributes**, "Deletion protection" on.
- [ ] Tags include `Environment = prod` on the VPC, the NAT gateways, the Elastic IPs and the instances.
- [ ] `1..10 | ForEach-Object { curl.exe -s "http://$alb/" }` (with `$alb = terraform output -raw alb_dns_name`): every answer is JSON with `instanceId`, `availabilityZone` and `version`; `availabilityZone` shows both `ap-southeast-1a` and `ap-southeast-1b`.

Teardown (runbook "Tear down prod (Task 11)"):

- [ ] `terraform plan -var="alb_deletion_protection=false" -out=tfplan` prints `Plan: 0 to add, 1 to change, 0 to destroy.`, only `module.alb.aws_lb.this` with `enable_deletion_protection = true -> false`. Anything else (for example a new AMI in the launch template): stop and tear down without the refresh as the runbook says, or ask the team.
- [ ] **changes AWS**: run the saved plan; `Apply complete! Resources: 0 added, 1 changed, 0 destroyed.`
- [ ] Deletion protection of `devop2-prod-alb` is off (console, or the read-only `describe-load-balancer-attributes` command of the runbook prints `false`).
- [ ] **changes AWS**: the teardown command of runbook step 4 with the same `-var="alb_deletion_protection=false"` shows `Plan: 0 to add, 0 to change, 41 to destroy.` and ends with `Resources: 41 destroyed.`
- [ ] The 4 read-only commands of runbook step 5: the first fails with `LoadBalancerNotFound`, the other 3 print nothing.
- [ ] Console: no `devop2-prod-alb`; no NAT gateway of prod except in the `Deleted` state; no Elastic IP with `Environment = prod`; no running instance with `Environment = prod`.
- [ ] `git status` shows no change in `envs/prod/terraform.tfvars`, which still sets `alb_deletion_protection = true`.
- [ ] Note the session start and end in the evidence, and check the real cost in Cost Explorer the next day (expected about 0.22 USD per hour).

Pull request:

- [ ] Job `checks` green; the description has `Closes #<issue of Task 11>`.
