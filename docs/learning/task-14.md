# Task 14: CD có duyệt production

## Mục tiêu

Sau task này:

- `bootstrap/` có **permissions boundary** `devop2-workload-boundary` và hai role triển khai cho CI: **`devop2-ci-apply-dev`** và **`devop2-ci-apply-prod`**.
- Mỗi role chỉ tin đúng một `sub`: `<prefix>:environment:dev` hoặc `<prefix>:environment:prod`. Job phải chạy trong GitHub environment cùng tên mới lấy được role.
- Role triển khai có `PowerUserAccess`, cộng quyền IAM chỉ cho tên `devop2-<env>-*`. Role mới tạo ra bắt buộc mang boundary, nên CI không tự nâng quyền được.
- Role triển khai có thêm inline policy **`protect-bootstrap`**: chỉ gồm `Deny`, chặn mọi thay đổi lên tài nguyên của bootstrap (cài đặt của 2 bucket, key KMS và topic cảnh báo, SSM parameter, budget, các role `devop2-ci-*`, OIDC provider) và 2 cài đặt cấp tài khoản (S3 Block Public Access của account, trạng thái cost allocation tag).
- `envs/dev` và `envs/prod` tìm boundary theo tên và gắn nó vào role của app (`module.app_iam`).
- `.github/workflows/cd.yml` mới, có 3 job:
  - `deploy-dev`: tự deploy dev sau mỗi lần merge, chỉ khi biến `DEV_AUTO_APPLY` là `true`;
  - `plan-prod`: plan prod bằng role chỉ đọc, mã hóa file plan rồi upload, giữ 1 ngày;
  - `deploy-prod`: chờ bạn duyệt trong environment `prod`, rồi chạy đúng file plan đã duyệt.
- ADR 0006 ghi lý do và các phương án đã cân nhắc.

Task này giải quyết vấn đề 8 trong `README.md`: mọi thay đổi tới prod đi qua review và một đường duy nhất, không ai apply từ laptop. Nó cũng xử lý vấn đề 4 (quyền quá rộng) cho CI và vấn đề 10 (chi phí) bằng công tắc `DEV_AUTO_APPLY`.

## Agent đã tạo những file nào

| File | Dùng để |
|---|---|
| `bootstrap/main.tf` | Mục "CI deployments (Task 14)": `aws_iam_policy.workload_boundary`, `aws_iam_role.ci_apply` (`for_each` theo dev, prod), `PowerUserAccess`, inline policy `manage-workload-roles`, `terraform-state` và `protect-bootstrap`, hai resource exclusive |
| `bootstrap/outputs.tf` | `ci_apply_dev_role_arn`, `ci_apply_prod_role_arn`, `workload_boundary_policy_arn` (sensitive), `workload_boundary_policy_name` |
| `bootstrap/tests/ci_apply.tftest.hcl` | 16 run: nội dung boundary, trust policy, prod không nhận `sub` của dev, điều kiện boundary, Deny gỡ boundary, `PassRole` chỉ cho EC2, tiền tố tên, quyền state, 6 run cho `protect-bootstrap`, output |
| `modules/app-iam/outputs.tf`, `README.md`, `tests/app_iam.tftest.hcl` | Output mới `permissions_boundary_arn`, đọc từ role |
| `envs/dev/main.tf`, `envs/prod/main.tf` | `data "aws_iam_policy" "workload_boundary"` và `permissions_boundary_arn` của `module "app_iam"` (hai file giống hệt nhau) |
| `envs/dev/tests/*.tftest.hcl`, `envs/prod/tests/*.tftest.hcl` | `override_data` cho boundary trong mọi file test; run mới `boundary_follows_the_policy_found_by_name` |
| `.github/workflows/cd.yml` | Workflow CD |
| `app/test/cd-workflow.test.js` | 21 test đọc `cd.yml` như văn bản; 5 test trong đó tính điều kiện `if` của 3 job theo luật của GitHub, từng trường hợp |
| `docs/adr/0006-ci-apply-roles-and-plan-encryption.md` | Quyết định |
| `docs/adr/0007-checkov-exceptions.md` | 3 skip mới (mục "Checkov" bên dưới) |
| `docs/runbook.md` | Mục mới "CD deployments (Task 14)" |

Sửa từ QA Task 13 (commit ghi `task 13`):

| ID | Sửa |
|---|---|
| R13-05 | Role `devop2-ci-plan` có thêm inline policy `deny-bootstrap-state`: `Deny` đọc, ghi, xóa `bootstrap/*` trong bucket state, kể cả bản cũ (`s3:GetObjectVersion`). Run mới `plan_role_cannot_read_the_bootstrap_state`. ADR 0005 cập nhật |
| R13-09 | `sed` trong `ci.yml` che cả dạng `1234-5678-9012`: biểu thức `[0-9]{4}-?[0-9]{4}-?[0-9]{4}`. Test QA cập nhật, thêm 1 test |
| R13-04 | Comment trong `ci.yml` và ADR 0005: `github.actor` là người kích hoạt run, không phải người mở PR |
| R13-06 | `docs/runbook.md`, mục "Backend configuration file": bỏ `${{ }}` nằm thẳng trong lệnh |

Kết quả test trên máy: `bootstrap` ra `Success! 82 passed, 0 failed.` (66 sau QA Task 13, cộng 1 run của R13-05 và 15 run của Task 14); `envs/dev` 26 passed (25 + 1); `envs/prod` 12 passed; `modules/app-iam` 38 passed; `node --test` 101 passed (84 + 1 + 16).

Sửa từ QA Task 14 (`docs/qa/review-task-14.md`, vòng 2):

| ID | Sửa |
|---|---|
| R14-01 | `if` của `plan-prod` và `deploy-prod` bắt đầu bằng `!cancelled()` và kiểm `needs.<job>.result`. Trước đó `deploy-prod` bị bỏ qua mỗi khi `deploy-dev` bị bỏ qua (mục "Hàm kiểm trạng thái" bên dưới). 5 test JS mới |
| R14-02 | ADR 0006 và câu hỏi phỏng vấn 3 nói đúng phạm vi: role dev không đọc, ghi được state và release của prod, nhưng vẫn sửa, xóa được VPC, ALB, ASG của prod |
| R14-04 | `protect-bootstrap` thêm `iam:UpdateOpenIDConnectProvider`, 3 action grant của KMS, và 2 statement trên `"*"`: `s3:PutAccountPublicAccessBlock`, `ce:UpdateCostAllocationTagsStatus`. Run mới `protect_bootstrap_denies_the_account_level_settings` |
| R14-03, R14-05, R14-06 | Ghi vào Consequences của ADR 0006; runbook ghi hạn duyệt 1 ngày |
| R14-07 | ADR 0005 mô tả đúng `sed`: che 12 chữ số liền và dạng `1234-5678-9012` |

Sau vòng 2: `bootstrap` 89 passed (82, cộng 6 run QA, cộng 1 run mới); `node --test` 112 passed (101, cộng 6 test QA, cộng 5 test mới). Tester thêm 7 test ở vòng 2 (`app/test/qa-task14-cd-conditions.test.js`), nên tổng là 119.

## Bạn cần làm

Điều kiện trước: đăng nhập AWS (`aws login --profile devop2`); làm trên branch `task-14-cd`; bootstrap đã deploy tới Task 13 và state đã ở S3 (có `bootstrap/backend.hcl`); repository secret `AWS_PLAN_ROLE_ARN` và repository variable `TF_STATE_BUCKET` đã có (Task 13).

### Bước 1. Plan và apply

```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
$env:TF_VAR_budget_email = "<email của bạn>"
$env:TF_VAR_alert_email = "<email của bạn>"
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

| State của bootstrap | Dòng `Plan:` mong đợi |
|---|---|
| Đã deploy tới Task 13 (27 resource) | `Plan: 16 to add, 1 to change, 0 to destroy.` |
| Rỗng | `Plan: 43 to add, 0 to change, 0 to destroy.` |

Agent đo số 43 bằng mock provider ngày 2026-12-22: file test nháp `bootstrap/build/tests/plan_count.tftest.hcl` (thư mục `build/` không vào Git) có 1 run `command = plan`, chạy bằng `terraform test -verbose -no-color -test-directory=build/tests`; output in `Plan: 43 to add, 0 to change, 0 to destroy.` Số 16 và 1 là suy ra, chưa đo: 43 trừ 27 của Task 13 là 16 resource mới (boundary, 2 role, 2 attachment `PowerUserAccess`, 6 inline policy, 4 resource exclusive, policy `deny-bootstrap-state` của role plan). Thay đổi tại chỗ (`~`) duy nhất là `aws_iam_role_policies_exclusive.ci_plan`, vì danh sách policy của role plan có thêm `deny-bootstrap-state`; thuộc tính `policy_names` không buộc thay mới (provider v6.75.0, `role_policies_exclusive.go`). Nếu ở Task 12 bạn đã bật cost allocation tag, thêm đúng `-var="activate_cost_allocation_tags=true"`.

Kiểm trong plan:

- `aws_iam_policy.workload_boundary`: `name = "devop2-workload-boundary"`. Nội dung `policy` hiện `(known after apply)` khi state rỗng, vì nó chứa tên bucket artifacts.
- `aws_iam_role.ci_apply["dev"]` và `["prod"]`: tên `devop2-ci-apply-dev`, `devop2-ci-apply-prod`, `max_session_duration = 3600`.
- `aws_iam_role_policy_attachment.ci_apply_power_user[...]`: `policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"`.
- Inline policy `manage-workload-roles`, `terraform-state` và `protect-bootstrap` cho mỗi role; `deny-bootstrap-state` cho `devop2-ci-plan`.
- Output `ci_apply_dev_role_arn`, `ci_apply_prod_role_arn`, `workload_boundary_policy_arn` hiện `(sensitive value)`.

```powershell
terraform apply tfplan
```

Mong đợi: `Apply complete! Resources: 16 added, 1 changed, 0 destroyed.` (hoặc `43 added, 0 changed` nếu state rỗng).

Kiểm trên AWS (các lệnh chỉ đọc):

```powershell
aws iam get-role --role-name devop2-ci-apply-dev --query "Role.AssumeRolePolicyDocument.Statement[].Condition" --output json
aws iam get-role --role-name devop2-ci-apply-prod --query "Role.AssumeRolePolicyDocument.Statement[].Condition" --output json
aws iam list-attached-role-policies --role-name devop2-ci-apply-dev --query "AttachedPolicies[].PolicyName" --output text
aws iam list-role-policies --role-name devop2-ci-apply-dev --query "PolicyNames" --output text
aws iam list-role-policies --role-name devop2-ci-plan --query "PolicyNames" --output text
```

Mong đợi: hai lệnh đầu mỗi lệnh in một khối `StringEquals` với `aud` là `sts.amazonaws.com` và đúng một `sub`, kết thúc bằng `:environment:dev` hoặc `:environment:prod`; lệnh ba in `PowerUserAccess`; lệnh bốn in `manage-workload-roles protect-bootstrap terraform-state`; lệnh năm in `deny-bootstrap-state terraform-state-lock`.

Kiểm boundary bằng policy simulator (chỉ tính toán, không tạo gì):

```powershell
$dev = terraform output -raw ci_apply_dev_role_arn
$plan = terraform output -raw ci_plan_role_arn
$boundary = terraform output -raw workload_boundary_policy_arn
$bucket = terraform output -raw state_bucket_name
$artifacts = terraform output -raw artifacts_bucket_name
$account = aws sts get-caller-identity --query Account --output text
aws iam simulate-principal-policy --policy-source-arn $dev --action-names iam:CreateRole --resource-arns "arn:aws:iam::${account}:role/devop2-dev-test" --context-entries "ContextKeyName=iam:PermissionsBoundary,ContextKeyValues=$boundary,ContextKeyType=string" --query "EvaluationResults[].EvalDecision" --output text
aws iam simulate-principal-policy --policy-source-arn $dev --action-names iam:CreateRole --resource-arns "arn:aws:iam::${account}:role/devop2-dev-test" --query "EvaluationResults[].EvalDecision" --output text
aws iam simulate-principal-policy --policy-source-arn $dev --action-names iam:CreateRole --resource-arns "arn:aws:iam::${account}:role/devop2-prod-test" --context-entries "ContextKeyName=iam:PermissionsBoundary,ContextKeyValues=$boundary,ContextKeyType=string" --query "EvaluationResults[].EvalDecision" --output text
aws iam simulate-principal-policy --policy-source-arn $plan --action-names s3:GetObject --resource-arns "arn:aws:s3:::$bucket/bootstrap/terraform.tfstate" --query "EvaluationResults[].EvalDecision" --output text
aws iam simulate-principal-policy --policy-source-arn $dev --action-names s3:PutBucketPolicy --resource-arns "arn:aws:s3:::$bucket" --query "EvaluationResults[].EvalDecision" --output text
aws iam simulate-principal-policy --policy-source-arn $dev --action-names s3:PutObject --resource-arns "arn:aws:s3:::$artifacts/app/dev/app-test.zip" --query "EvaluationResults[].EvalDecision" --output text
aws iam simulate-principal-policy --policy-source-arn $dev --action-names budgets:ModifyBudget --resource-arns "arn:aws:budgets::${account}:budget/devop2-bootstrap-monthly-budget" --query "EvaluationResults[].EvalDecision" --output text
aws iam simulate-principal-policy --policy-source-arn $dev --action-names sns:Unsubscribe --resource-arns "arn:aws:sns:ap-southeast-1:${account}:devop2-alerts" --query "EvaluationResults[].EvalDecision" --output text
```

Mong đợi, theo thứ tự: `allowed` (có boundary), `implicitDeny` (không có boundary), `implicitDeny` (tên của prod), `explicitDeny` (role plan đọc state bootstrap), `explicitDeny` (sửa bucket policy của bucket state), `allowed` (upload release của dev), `explicitDeny` (sửa budget), `explicitDeny` (hủy đăng ký email của topic cảnh báo). Cú pháp `--context-entries` lấy từ AWS CLI reference của `simulate-principal-policy` (tra ngày 2026-12-22); việc simulator nhận ARN với `ContextKeyType=string` cho khóa kiểu ARN thì cần kiểm chứng ở lần chạy đầu. Dòng cuối cũng là chỗ kiểm chứng `sns:Unsubscribe` được xét trên ARN của topic, như Service Authorization Reference ghi. `$dev`, `$plan`, `$boundary`, `$account` chứa account ID: đừng dán chúng.

### Bước 2. Tạo environment `dev` và `prod` trên GitHub

GitHub, repo, **Settings**, **Environments**:

1. **New environment**, tên `dev`. Mục **Deployment branches and tags**: chọn **Selected branches and tags**, **Add deployment branch or tag rule**, nhập `main`. Không thêm reviewer.
2. **New environment**, tên `prod`. Bật **Required reviewers**, thêm chính bạn. Để trống ô **Prevent self-review**: bạn làm một mình, nếu bật thì không ai duyệt được. Thêm rule branch `main` như `dev`. Bấm **Save protection rules**.

Repo này public, nên gói Free của GitHub dùng được environment và required reviewers (tài liệu GitHub "Managing environments for deployment").

### Bước 3. Tạo secret `PLAN_ENCRYPTION_KEY`

Key mã hóa file plan prod. Tạo trên máy, chép thẳng vào clipboard, không hiện ra màn hình, không ghi file, không dán vào chat:

```powershell
$bytes = New-Object byte[] 32
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$rng.GetBytes($bytes)
$rng.Dispose()
[Convert]::ToBase64String($bytes) | Set-Clipboard
```

**Settings**, **Secrets and variables**, **Actions**, tab **Secrets**, **New repository secret**: tên `PLAN_ENCRYPTION_KEY`, dán giá trị, **Add secret**. Rồi xóa clipboard: `Set-Clipboard -Value " "`.

Vì sao không dùng `Get-Random`: tài liệu của `Get-Random` (PowerShell 5.1) ghi rõ cmdlet này không bảo đảm ngẫu nhiên an toàn về mật mã, và seed của nó có thể bị code khác trong cùng phiên đặt trước. `RandomNumberGenerator` của .NET là bộ sinh số ngẫu nhiên dùng cho mật mã; `Create()` và `GetBytes(byte[])` có trong .NET Framework 4.8, nên chạy được trên PowerShell 5.1. 32 byte là 256 bit, bằng độ dài khóa AES-256.

### Bước 4. Lưu repository secret của 2 role và variable `DEV_AUTO_APPLY`

Mở tab **Secrets**, **New repository secret**, mỗi role một secret:

| Tên | Giá trị |
|---|---|
| `AWS_APPLY_DEV_ROLE_ARN` | `terraform output -raw ci_apply_dev_role_arn` trong `bootstrap/` |
| `AWS_APPLY_PROD_ROLE_ARN` | `terraform output -raw ci_apply_prod_role_arn` trong `bootstrap/` |

Rồi mở tab **Variables**, **New repository variable**:

| Tên | Giá trị |
|---|---|
| `DEV_AUTO_APPLY` | `true` khi bạn bắt đầu buổi làm; `false` lúc khác |

Chép ARN thẳng từ terminal vào ô, không lưu vào file. ARN là secret, không phải variable, vì cùng lý do ở Task 13: runner in input của bước ở đầu log công khai, và chỉ secret được che (`docs/learning/task-13.md`, mục "Vì sao ARN của role là secret"). `if` của job không đọc được secret, nên job chỉ chờ variable `TF_STATE_BUCKET` (và `DEV_AUTO_APPLY` cho `deploy-dev`); thiếu secret thì job lỗi ở bước **Configure AWS credentials** thay vì bị bỏ qua. Chụp tab Secrets (chỉ hiện tên) và tab Variables cho evidence.

### Bước 5. Merge một PR thử để xem `deploy-dev`

Đặt `DEV_AUTO_APPLY` là `true`. Push branch theo thứ tự task (`docs/team.md` mục 4), mở PR của Task 14, đợi `checks` xanh, merge bằng **Create a merge commit**. Push vào `main` chạy `cd.yml`. Mở run ở tab **Actions**, workflow **CD**:

- `deploy-dev`: trang run hiện deployment tới `dev`. Log bước **Deploy the saved plan** kết thúc bằng dòng `Apply complete!`. Khi state dev rỗng, plan là `Plan: 43 to add, 0 to change, 0 to destroy.` (đo bằng mock ở Task 12, Task 14 không đổi số resource của `envs/`).
- `plan-prod`: xanh, summary ghi `skipped: prod state is empty`, không có artifact.
- `deploy-prod`: Skipped, không hỏi duyệt.
- Tìm account ID (Ctrl+F) trong summary và log: không thấy.

### Bước 6. Chạy tay để dựng prod, duyệt, rồi gỡ prod

1. Đặt `DEV_AUTO_APPLY` là `false` (trường hợp thường gặp giữa các buổi, và là trường hợp lỗi R14-01 trước đây). **Actions**, **CD**, **Run workflow**, branch `main`, **Run workflow**. Workflow không có ô nào để đánh dấu: chính việc chạy tay là yêu cầu plan prod.
2. `deploy-dev` bị bỏ qua. `plan-prod` vẫn chạy và plan toàn bộ prod. Mong đợi khi state prod rỗng: `Plan: 45 to add, 0 to change, 0 to destroy.` (đo bằng mock ở Task 12). Nếu `deploy-prod` hiện **Skipped** thay vì **Waiting**, điều kiện `if` sai: dừng và báo agent.
3. Kiểm file plan đã mã hóa: ở trang run, phần **Artifacts**, tải `prod-plan` (GitHub giao file zip), giải nén, xem 8 byte đầu:

   ```powershell
   Expand-Archive -Path "$HOME\Downloads\prod-plan.zip" -DestinationPath .\plan-artifact
   Get-ChildItem .\plan-artifact | Select-Object Name, Length
   [System.Text.Encoding]::ASCII.GetString((Get-Content -Path .\plan-artifact\prod-plan.tar.gz.enc -Encoding Byte -TotalCount 8))
   ```

   Mong đợi: một file `prod-plan.tar.gz.enc`; dòng cuối in `Salted__`, phần đầu mà `openssl enc -salt` ghi vào. Xóa thư mục `plan-artifact` và file zip sau khi kiểm.
4. `deploy-prod` hiện **Waiting**. Chụp ảnh. Đọc summary của `plan-prod`, rồi **Review deployments**, đánh dấu `prod`, **Approve and deploy**. Duyệt trong vòng 1 ngày: artifact hết hạn sau 1 ngày, duyệt muộn hơn thì bước tải artifact lỗi và phải chạy tay lại workflow.
5. Log của `deploy-prod`: tải artifact, giải mã, `terraform init`, rồi deploy file `tfplan`; không có bước plan nào. Dòng `Apply complete! Resources: 45 added, 0 changed, 0 destroyed.` phải khớp dòng `Plan:` ở bước 2.
6. Thử merge khi `DEV_AUTO_APPLY` là `false`: đặt biến về `false`, merge một thay đổi nhỏ chỉ sửa tài liệu. Mong đợi: `deploy-dev` bị bỏ qua; `plan-prod` báo `No changes.`; `deploy-prod` bị bỏ qua, không hỏi duyệt. Nếu plan prod có thay đổi (ví dụ AMI mới), đó không phải lỗi: từ chối deployment đó.
7. Gỡ prod theo runbook, mục "Tear down prod (Task 11)", rồi gỡ dev theo "End-of-session checklist". `DEV_AUTO_APPLY` phải là `false` trước khi gỡ dev, nếu không lần merge sau dựng lại dev.

Nếu job lỗi, xem runbook mục "CD deployments (Task 14)", phần "If a job fails".

## Khái niệm chính

**GitHub environment và required reviewers.** Environment là một tên (`dev`, `prod`) gắn với luật bảo vệ. Job khai báo `environment: prod` sẽ dừng ở trạng thái **Waiting** cho tới khi một reviewer bấm duyệt. Environment còn giới hạn branch được deploy: ở đây chỉ `main`. Như vậy một branch khác, kể cả khi chạy tay, không vào được environment.

**`sub` của environment.** Khi job chạy trong environment, OIDC token của nó có `sub` dạng `<prefix>:environment:prod` thay cho `ref:refs/heads/main`. Role `devop2-ci-apply-prod` chỉ tin đúng giá trị đó. Token chỉ được cấp sau khi có người duyệt, nên credential của prod chỉ tồn tại cho một deployment đã duyệt. Job `plan-prod` không khai báo environment, nên nó có `sub` của `main` và chỉ lấy được role plan chỉ đọc.

**Saved plan.** `terraform plan -out=tfplan` ghi kế hoạch vào file. `terraform apply tfplan` thực hiện đúng file đó, không tính lại. Vì vậy thứ bạn đọc trong summary là thứ chạy trên prod. Nếu state đổi sau khi plan (ai đó deploy, hoặc sửa tay), Terraform từ chối file plan cũ (stale plan) và job dừng.

**Vì sao mã hóa plan.** File plan chứa giá trị nhạy cảm ở dạng chữ thường (tài liệu `terraform plan`). Artifact của repo public có thể bị người khác tải (cần kiểm chứng theo cài đặt của repo). Job mã hóa bằng `openssl enc -aes-256-cbc -pbkdf2 -salt`: AES-256 là thuật toán, PBKDF2 biến key thành khóa mã hóa, `-salt` thêm muối ngẫu nhiên nên hai lần mã hóa cùng nội dung ra hai file khác nhau. Key đi qua biến môi trường (`-pass env:PLAN_ENCRYPTION_KEY`), không nằm trên dòng lệnh, nên không lộ qua danh sách tiến trình. Artifact chỉ giữ 1 ngày.

**State rỗng và lần chạy tay.** Khi prod đã gỡ, state rỗng, plan nào cũng là "tạo toàn bộ prod". Nếu không chặn, mỗi lần merge sẽ hỏi duyệt một lần dựng prod. Job `plan-prod` chạy `terraform state list` trước. Run do push mà state không có resource thì ghi "skipped: prod state is empty" và dừng. Run chạy tay (`github.event_name` là `workflow_dispatch`) thì luôn plan, kể cả khi state rỗng: muốn dựng prod lần đầu, bạn chạy tay workflow. Bản trước có input boolean `create_prod` cho việc này; input đó bị bỏ vì không ai chạy tay workflow CD với mục đích khác, và Checkov (`CKV_GHA_7`) coi mọi input của `workflow_dispatch` là tham số người dùng, nên phải skip. Không có input thì không cần skip.

**Deny bảo vệ bootstrap.** `PowerUserAccess` cho mọi quyền ngoài IAM, kể cả trên tài nguyên của bootstrap: role dev có thể tắt versioning của bucket state, sửa bucket policy, xóa key KMS của cảnh báo, hủy đăng ký email, trỏ SSM parameter sang bucket khác hay xóa budget. Môi trường không bao giờ cần làm những việc đó: `envs/` chỉ đọc bootstrap qua data source. Inline policy `protect-bootstrap` có 9 statement `Deny`: 7 statement cho 7 nhóm tài nguyên của bootstrap, và 2 statement cho cài đặt cấp tài khoản. Các điểm cần chú ý:

- Deny cấp bucket dùng ARN của bucket (`arn:aws:s3:::devop2-tfstate-...`), không có `/*`. Action cấp bucket (`s3:PutBucketPolicy`, `s3:PutBucketVersioning`...) được xét trên ARN bucket; action cấp object (`s3:PutObject`) được xét trên ARN object (`.../app/dev/app-<hash>.zip`). Vì vậy Deny chặn cài đặt của bucket mà release và state vẫn ghi được.
- Một số API dùng chung một action: xóa lifecycle cần `s3:PutLifecycleConfiguration`, gỡ public access block cần `s3:PutBucketPublicAccessBlock` (Service Authorization Reference của S3). Chặn đúng tên action thì chặn được cả việc xóa. Ở cấp tài khoản cũng vậy: gỡ S3 Block Public Access của account cần `s3:PutAccountPublicAccessBlock`; S3 không có action xóa riêng.
- Có action không gắn với resource nào: `s3:PutAccountPublicAccessBlock` (cài đặt của cả account) và `ce:UpdateCostAllocationTagsStatus` (bật, tắt cost allocation tag). Service Authorization Reference không ghi resource type cho chúng, nên `Resource` phải là `"*"`. Đặt chúng trong statement riêng, chỉ có đúng action đó, để `"*"` không lan sang action khác; test kiểm điều này. Statement của cost allocation tag có thêm `aws-portal:ModifyBilling`, action billing đời cũ mà AWS ghi cùng `ce:UpdateCostAllocationTagsStatus` cho lời gọi API này (R14-11, sửa ở đầu Task 15).
- Grant của KMS (`kms:CreateGrant`) cho một principal khác dùng key mà không cần sửa key policy. Vì vậy chặn `PutKeyPolicy` thôi chưa đủ; Deny có cả `CreateGrant`, `RetireGrant`, `RevokeGrant`.

**Dev và prod chung một account.** Deny trên `prod/*` và `app/prod/*` giữ role dev xa state và release của prod; tiền tố tên giữ nó xa role IAM của prod. Nhưng `PowerUserAccess` vẫn cho role dev sửa hay xóa VPC, ALB (kể cả tắt deletion protection), ASG, launch template và alarm của prod. Hiện tại thứ giới hạn việc này là: trust policy chỉ cho job trong environment `dev` lấy role dev, environment `dev` chỉ nhận branch `main`, và mọi thay đổi vào `main` qua PR có review. Muốn chặt hơn: tách dev và prod ra 2 account bằng AWS Organizations (cách doanh nghiệp hay dùng), hoặc thêm Deny cho role dev trên tài nguyên có tag `Environment = prod` (khóa điều kiện `aws:ResourceTag/Environment`). Cách thứ hai phải kiểm từng dịch vụ xem action nào hỗ trợ khóa đó, và không chặn được action tạo mới. Chưa làm ở task này (ADR 0006).

**Hàm kiểm trạng thái và chuỗi `needs`.** GitHub có 4 hàm kiểm trạng thái: `success()`, `failure()`, `cancelled()`, `always()`. Nếu `if` của một job không có hàm nào, GitHub tự thêm `success()`. Với job, `success()` chỉ đúng khi mọi job phía trước trong chuỗi `needs` đều xanh. Tài liệu GitHub ghi: bỏ qua hay lỗi "áp dụng cho mọi job trong chuỗi phụ thuộc, từ điểm lỗi hay bỏ qua trở đi". Chuỗi ở đây là `deploy-dev` -> `plan-prod` -> `deploy-prod`. Bản trước, `deploy-prod` không có hàm nào, nên khi `DEV_AUTO_APPLY` tắt (`deploy-dev` bị bỏ qua), `deploy-prod` cũng bị bỏ qua dù `plan-prod` xanh và có thay đổi: prod không bao giờ được dựng hay cập nhật khi dev tắt (R14-01). Cách sửa: `if` bắt đầu bằng `!cancelled()` (là hàm kiểm trạng thái, nên GitHub không thêm `success()`), rồi kiểm kết quả của job ngay trước bằng `needs.<job>.result`. Lỗi này không gây hại (không deploy gì sai), nhưng làm mất tính năng, và bước kiểm tay cũ không thấy được vì chạy với `DEV_AUTO_APPLY` bật.

**Permissions boundary.** Boundary là một managed policy gắn vào role như "trần quyền". Quyền thật của role là phần giao giữa policy của role và boundary. Boundary không cấp quyền gì, chỉ cắt bớt. Role triển khai được tạo role, nhưng IAM chỉ cho `CreateRole` khi request có boundary `devop2-workload-boundary` (khóa điều kiện `iam:PermissionsBoundary`). Boundary không có action IAM nào, nên role mới không tạo được role khác. Không có boundary, CI có thể tạo `devop2-dev-x` gắn `AdministratorAccess`, gắn nó vào một EC2 và lấy toàn quyền tài khoản: đó là leo thang đặc quyền (privilege escalation).

**Explicit Deny.** Trong IAM, một `Deny` thắng mọi `Allow`. Role triển khai có `Deny` gỡ boundary khỏi role (`iam:DeleteRolePermissionsBoundary`) và `Deny` sửa chính boundary. Dù sau này ai đó gắn thêm policy rộng cho role, hai việc này vẫn bị chặn. Cũng vậy, `PowerUserAccess` cho mọi quyền S3, nên chỉ `Allow` thì không giữ được role dev xa state của prod; `Deny` trên `prod/*` mới giữ được.

**`concurrency`.** Mỗi environment một nhóm (`cd-dev`, `cd-prod`). Trong một nhóm chỉ một job chạy tại một thời điểm; `cancel-in-progress: false` nghĩa là run mới không hủy job đang chạy. Nếu có job mới khi một job khác đang chờ trong nhóm, job đang chờ bị thay bằng job mới (tài liệu GitHub "Control the concurrency of workflows and jobs"). `plan-prod` và `deploy-prod` cùng nhóm `cd-prod`, nên plan không tranh khóa state với một deployment đang chạy. Nhưng nút **Cancel workflow** và `timeout-minutes` (60 phút) vẫn hủy được một deployment đang chạy. Khi đó runner gửi `SIGINT` cho `bash`, `SIGTERM` sau 7,5 giây, rồi giết cả cây tiến trình 2,5 giây sau (tài liệu GitHub "Workflow cancellation reference", tra ngày 2026-12-24): Terraform không kịp làm xong các lời gọi AWS đang dở và ghi state cuối. Khóa state nằm lại, và tài nguyên tạo sau lần ghi state cuối có thể không có trong state. Vì vậy đừng bao giờ hủy `deploy-dev` hay `deploy-prod` đang chạy; nếu đã lỡ, làm theo runbook, mục "A deployment job was cancelled or timed out (Task 16)".

**Công tắc chi phí.** `DEV_AUTO_APPLY` là repository variable. Chỉ khi nó là `true`, merge mới dựng dev (NAT gateway và load balancer tính tiền theo giờ, khoảng 0,128 USD/giờ). Cuối buổi đặt lại `false` trước khi gỡ dev.

## Giải thích code

`bootstrap/main.tf`, điều kiện boundary cho các action đổi quyền:

```hcl
{
  Sid    = "ChangeRolesThatHaveTheBoundary"
  Effect = "Allow"
  Action = ["iam:CreateRole", "iam:PutRolePermissionsBoundary", "iam:PutRolePolicy",
            "iam:DeleteRolePolicy", "iam:DetachRolePolicy", "iam:UpdateAssumeRolePolicy"]
  Resource = "${local.iam_arn_prefix}:role/devop2-${each.key}-*"
  Condition = {
    StringEquals = { "iam:PermissionsBoundary" = aws_iam_policy.workload_boundary.arn }
  }
}
```

Theo Service Authorization Reference của IAM, cả 6 action này nhận khóa `iam:PermissionsBoundary`. Với `CreateRole` và `PutRolePermissionsBoundary`, khóa là boundary trong request; với 4 action còn lại, khóa là boundary role đang có. Kết quả: không tạo được role thiếu boundary, và không đổi quyền hay trust của role nào thiếu boundary. `iam:AttachRolePolicy` nằm riêng, thêm điều kiện `iam:PolicyARN` chỉ cho `AmazonSSMManagedInstanceCore`.

`iam:PassRole` có điều kiện `iam:PassedToService = ec2.amazonaws.com`: role của app chỉ được trao cho EC2 (qua instance profile và launch template), không cho Lambda hay dịch vụ khác.

Trust policy của mỗi role: `sub` là một chuỗi, không phải danh sách: `"${var.github_oidc_subject_prefix}:environment:${each.key}"`.

`.github/workflows/cd.yml`, điều kiện của `plan-prod` và `deploy-prod`:

```yaml
plan-prod:
  needs: deploy-dev
  if: >-
    !cancelled() &&
    (needs.deploy-dev.result == 'success' || needs.deploy-dev.result == 'skipped') &&
    github.ref == 'refs/heads/main' && ...

deploy-prod:
  needs: plan-prod
  if: >-
    !cancelled() &&
    needs.plan-prod.result == 'success' &&
    needs.plan-prod.outputs.has_changes == 'true' &&
    github.ref == 'refs/heads/main' && ...
```

`!cancelled()` là hàm kiểm trạng thái, nên GitHub không tự thêm `success()` (tài liệu GitHub, `jobs.<job_id>.needs` và "Status check functions"). Sau đó mỗi job tự kiểm kết quả của job ngay trước nó:

- `plan-prod` chạy khi `deploy-dev` xanh hoặc bị bỏ qua (`DEV_AUTO_APPLY` tắt). Khi `deploy-dev` đỏ hay run bị hủy thì không plan prod: thay đổi phải chạy được ở dev trước.
- `deploy-prod` chạy khi `plan-prod` xanh và có thay đổi, kể cả khi `deploy-dev` bị bỏ qua.

Bản trước của `plan-prod` dùng `!failure() && !cancelled()`. Theo tài liệu GitHub, `failure()` đúng khi một job tổ tiên lỗi, nên bản đó cũng không plan prod khi `deploy-dev` đỏ; bản mới viết thẳng điều kiện bằng kết quả của `deploy-dev`, dễ đọc hơn và không phụ thuộc vào quy tắc tổ tiên.

Test JS không chạy được GitHub, nên nó có một bộ tính biểu thức nhỏ (`evaluate` trong `app/test/cd-workflow.test.js`): đọc `if` của từng job trong `cd.yml`, thêm `success()` khi `if` không có hàm kiểm trạng thái, rồi chạy 3 job theo thứ tự cho từng trường hợp (push hay chạy tay, `DEV_AUTO_APPLY` bật hay tắt, prod có thay đổi hay không, `deploy-dev` đỏ hay bị hủy). Test "the simulation reproduces the skip ..." chạy điều kiện cũ của `deploy-prod` và thấy nó bị bỏ qua, tức là mô hình tái hiện đúng lỗi R14-01.

Bước plan của prod giữ mã thoát, không giấu lỗi:

```bash
exit_code=0
terraform plan ... -detailed-exitcode -out=tfplan | tee plan.txt || exit_code=$?
case "${exit_code}" in
  0) echo "has_changes=false" >> "${GITHUB_OUTPUT}" ;;
  2) echo "has_changes=true" >> "${GITHUB_OUTPUT}" ;;
  *) exit "${exit_code}" ;;
esac
```

`shell: bash` làm GitHub chạy `bash -eo pipefail`, nên mã thoát của cả ống `|` là của `terraform`. `|| exit_code=$?` bắt mã đó thay vì để `-e` dừng script ở mã 2; mã 1 vẫn làm job đỏ.

Kiểm state rỗng: `terraform state list` in ra không gì khi state không có resource, và báo lỗi `No state file was found!` khi chưa có object state (mã nguồn Terraform v1.17.3, `internal/command/state_list.go`). Bước này coi cả hai là "chưa deploy"; lỗi khác làm job đỏ.

Mọi giá trị từ `vars`, `secrets`, `github` vào script qua `env:`; không có `${{ }}` trong `run:` (test JS kiểm điều này). ARN của role chỉ vào input `role-to-assume` của action, dạng `${{ secrets.AWS_APPLY_DEV_ROLE_ARN }}`. Ở Task 16, các bước plan và deploy còn tắt workflow command trong lúc `terraform` in ra log, rồi bật lại trước khi bước kết thúc (giải thích ở `docs/learning/task-13.md`, mục "Tắt workflow command khi in plan").

Action mới, pin theo commit (tra GitHub API ngày 2026-12-22, cả hai tag trỏ thẳng tới commit):

| Action | Commit | Version |
|---|---|---|
| `actions/upload-artifact` | `cf430e030ddbb5b0abf93d22962f4752f3646cd9` | `v7.0.2` |
| `actions/download-artifact` | `9000827ccba6bdab643e8b6fd33ac0654aef8333` | `v8.0.2` |

**Thử phá** (rồi trả lại như cũ):

| Sửa tạm | Kết quả |
|---|---|
| `bootstrap/main.tf`: `sub` của mọi role thành `:environment:dev` | Run `apply_roles_trust_only_their_own_environment` và `prod_role_refuses_the_dev_subject` fail |
| `bootstrap/main.tf`: bỏ điều kiện boundary của statement `CreateRole` | Run `create_role_and_permission_changes_require_the_boundary` fail |
| `envs/dev/main.tf`: ghi cứng ARN boundary thay cho data source | Run `boundary_follows_the_policy_found_by_name` fail |
| `cd.yml`: `retention-days: 7` và bỏ `environment: prod` | 2 test JS fail: "encrypted ... one day" và "deploy-prod waits in the prod environment" |
| `cd.yml`: điều kiện chạy tay đổi từ `workflow_dispatch` thành `push` | Test JS "plan-prod skips the plan on an empty prod state, except in a manual run" fail |
| `bootstrap/main.tf`: Deny cấp bucket đổi thành `<bucket>/*` | Run `protect_bootstrap_denies_the_settings_of_both_buckets` fail (2 assert) |
| `bootstrap/main.tf`: thêm `s3:PutObject*` vào Deny cấp bucket | Run `deploy_roles_still_write_their_release_and_state` fail |
| `bootstrap/main.tf`: Deny IAM đổi từ `role/devop2-ci-*` thành `role/devop2-*` | Run `protect_bootstrap_denies_changes_to_the_ci_roles_and_the_oidc_provider` fail (2 assert: sai resource, và chặn cả `devop2-<env>-app`) |
| `cd.yml` (vòng 2, viết test trước): điều kiện cũ của `plan-prod` và `deploy-prod` | 4 test JS fail, trong đó trường hợp "push, prod changes, DEV_AUTO_APPLY false": `deploy-prod` ra `skipped` thay vì `success` |
| `cd.yml`: `plan-prod` nhận `needs.deploy-dev.result == 'failure'` thay cho `'skipped'` | 3 test JS fail, trong đó "a failed or cancelled deploy-dev stops plan-prod" |
| `bootstrap/main.tf` (vòng 2, viết test trước): chưa có các Deny mới | `Failure! 85 passed, 4 failed.`, đúng bằng số run đã sửa hoặc thêm (output dài, tên từng run fail không được ghi lại) |

**Checkov.** Quét Terraform ở gốc repo: 179 passed, 0 failed, 28 skipped (trước task này 122, 0, 25). Lần đầu, boundary viết bằng biểu thức `for` và Checkov báo pass; khi viết các statement ra từng dòng, Checkov đọc được và báo 3 check trên boundary: `CKV_AWS_288`, `CKV_AWS_290`, `CKV_AWS_355`. Cả ba coi mọi `aws_iam_policy` là policy cấp quyền, trong khi boundary không cấp quyền gì; các action đó chép từ `AmazonSSMManagedInstanceCore`. Agent skip có lý do (ADR 0007). Checkov không báo gì về `PowerUserAccess`, quyền IAM của role triển khai hay `protect-bootstrap`: các inline policy qua mọi check IAM. Quét GitHub Actions (`checkov -d .github --framework github_actions`): 196 passed, 0 failed, 0 skipped; `CKV_GHA_7` pass vì lần chạy tay không có input. Bước quét này không nằm trong `scripts/check.ps1`.

**Chi phí.** IAM role, policy, lời gọi STS và GitHub environment: không tính phí (cần kiểm chứng trong tài liệu IAM và trang billing của GitHub). Artifact: một file nén nhỏ, giữ 1 ngày, nằm trong dung lượng miễn phí của repo public (cần kiểm chứng). Rủi ro chi phí thật là thứ pipeline dựng: dev khoảng 0,128 USD/giờ, prod khoảng 0,218 USD/giờ khi chạy (`docs/cost-estimate.md`, tra ngày 2026-12-17).

## Câu hỏi phỏng vấn

1. **Role CI được tạo IAM role. Làm sao chặn nó tự nâng quyền?**
   Gợi ý: permissions boundary. Cho `iam:CreateRole` chỉ khi có điều kiện `iam:PermissionsBoundary` bằng ARN của boundary; boundary không có action IAM; giới hạn tên (`devop2-<env>-*`); `AttachRolePolicy` chỉ cho một policy (`iam:PolicyARN`); `PassRole` chỉ cho EC2; `Deny` gỡ boundary và `Deny` sửa boundary. Role CI không sửa được chính nó vì tên `devop2-ci-*` nằm ngoài tiền tố.

2. **Làm sao bảo đảm thứ chạy trên prod đúng là thứ reviewer đã duyệt?**
   Gợi ý: plan một lần, lưu file plan, reviewer đọc plan trong summary; job deploy chờ duyệt trong GitHub environment rồi chạy đúng file đó, không plan lại. Terraform từ chối file plan cũ nếu state đã đổi. File plan có dữ liệu nhạy cảm nên mã hóa trước khi upload và giữ ngắn ngày.

3. **Vì sao tách role plan (chỉ đọc) và role deploy theo từng environment?**
   Gợi ý: plan chạy trên mọi PR, nên chỉ được đọc. Role deploy chỉ lấy được trong environment có luật bảo vệ (branch `main`, reviewer cho prod). Role dev không đọc, ghi được state và release của prod (`Deny` trên `prod/*` và `app/prod/*`) và không tạo, sửa được role IAM của prod (tiền tố tên). Nhưng hãy nói rõ giới hạn: dev và prod chung một account, nên `PowerUserAccess` vẫn cho role dev sửa hay xóa VPC, ALB, ASG của prod. Một token dev bị lộ vẫn có thể phá prod; thứ giảm rủi ro là trust policy, environment `dev` chỉ cho `main`, và review PR. Cách doanh nghiệp làm chặt hơn: mỗi environment một account trong AWS Organizations, hoặc Deny theo tag `Environment` (`aws:ResourceTag/Environment`).

4. **Role CI có `PowerUserAccess`. Làm sao giữ nó xa các tài nguyên nền tảng (bucket state, key KMS, budget) mà không viết lại cả policy?**
   Gợi ý: thêm explicit `Deny` trên đúng ARN của các tài nguyên đó; `Deny` thắng mọi `Allow`. Với S3, Deny cấp bucket đặt trên ARN bucket không có `/*`, nên object vẫn ghi được. Viết test kiểm cả hai chiều: action bị chặn có mặt, và action cần cho deploy không bị chặn. Ngoài ra có thể dùng resource policy hoặc SCP (cần AWS Organizations).

5. **Job C cần job B, job B cần job A. Job A bị bỏ qua, job B chạy xanh, nhưng job C cũng bị bỏ qua. Vì sao, và sửa thế nào?**
   Gợi ý: `if` của C không có hàm kiểm trạng thái, nên GitHub thêm `success()`, mà `success()` sai khi một job trong chuỗi phía trước bị bỏ qua hay lỗi. Sửa: bắt đầu `if` bằng `!cancelled()` và kiểm thẳng `needs.B.result == 'success'`. Tránh `always()`, vì nó chạy cả khi run bị hủy. Kiểm bằng test cho từng trường hợp, kể cả trường hợp công tắc tắt.

## Bài tự làm

1. Đọc `bootstrap/main.tf`, inline policy `manage-workload-roles`. Giả sử Task sau thêm một role thứ hai tên `devop2-dev-worker` cần policy `AmazonS3ReadOnlyAccess`. Deployment sẽ lỗi ở bước nào, với thông báo gì? Phải sửa chỗ nào, và vì sao không được thêm `IAMFullAccess`?
2. Bạn merge hai PR cách nhau 2 phút khi prod đang chạy. Cả hai run đều có `deploy-prod` chờ duyệt. Điều gì xảy ra nếu bạn duyệt run cũ trước rồi run mới? Và nếu duyệt run mới trước rồi run cũ?
3. Viết một run test mới trong `bootstrap/tests/` kiểm rằng boundary không cho `s3:PutObject` trên bucket artifacts, rồi chạy `terraform test` trong `bootstrap/`.

## Báo lại cho agent

Dán vào chat (và vào `docs/evidence/task-14.md`), nhớ che account ID:

- Dòng `Plan: ...` và `Apply complete! ...` của bootstrap (để so với `16 to add, 1 to change` hoặc `43 to add`).
- Kết quả hai lệnh `aws iam get-role ... Condition` và 8 dòng của `simulate-principal-policy` (`allowed`, `implicitDeny`, `implicitDeny`, `explicitDeny`, `explicitDeny`, `allowed`, `explicitDeny`, `explicitDeny`).
- Ảnh trang Environments (`dev`, `prod` với rule branch `main`; `prod` có Required reviewers), tab Secrets có `AWS_APPLY_DEV_ROLE_ARN`, `AWS_APPLY_PROD_ROLE_ARN`, `PLAN_ENCRYPTION_KEY` (chỉ hiện tên), tab Variables có `DEV_AUTO_APPLY`.
- Link run của lần merge với `DEV_AUTO_APPLY = true`: dòng `Apply complete!` của `deploy-dev`, summary `skipped: prod state is empty` của `plan-prod`.
- Link run chạy tay: dòng `Plan:` của `plan-prod`, 8 byte đầu của artifact (`Salted__`), ảnh **Waiting**, dòng `Apply complete!` của `deploy-prod`.
- Link run của lần merge với `DEV_AUTO_APPLY = false`.
- Nếu có lỗi `AccessDenied`: tên action và job; agent sẽ bổ sung vào `manage-workload-roles`. Nếu lỗi ghi `explicit deny` trên tài nguyên của bootstrap, đó là `protect-bootstrap` chặn có chủ đích (runbook, mục "If a job fails").
