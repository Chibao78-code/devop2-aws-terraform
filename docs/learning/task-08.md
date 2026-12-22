# Task 08: IAM role cho EC2

## Mục tiêu

Sau task này dự án có:

- Module `modules/app-iam`: một IAM role `devop2-<env>-app` mà chỉ dịch vụ EC2 được assume, gắn policy AWS `AmazonSSMManagedInstanceCore` (để vào máy bằng Session Manager thay cho SSH) và một inline policy chỉ cho `s3:GetObject` trên `app/<env>/*` của artifacts bucket; một instance profile cùng tên chứa role đó.
- `envs/dev` gọi module, lấy tên artifacts bucket từ SSM parameter `/devop2/artifacts-bucket-name` (Task 7), có output `app_role_name` và `app_instance_profile_name`.

Task này chưa có máy nào dùng role (Task 9). Nó giải quyết vấn đề 4 trong README: máy không giữ access key nào, không cần mở SSH, và máy dev không đọc được bản release của prod.

## Agent đã tạo những file nào

| File | Dùng để |
|---|---|
| `modules/app-iam/main.tf` | `data "aws_partition"`, `aws_iam_role.this`, `aws_iam_role_policy_attachment.ssm`, `aws_iam_role_policy.artifacts`, `aws_iam_instance_profile.this` |
| `modules/app-iam/variables.tf` | `name_prefix`, `environment`, `artifacts_bucket_name`, `permissions_boundary_arn`, đều có validation |
| `modules/app-iam/outputs.tf` | `role_name`, `role_arn`, `instance_profile_name`, `instance_profile_arn`, và `artifacts_read_arn` cho test của root |
| `modules/app-iam/versions.tf`, `README.md` | Ràng buộc phiên bản; mô tả, input, output, quyền không cấp và hệ quả |
| `modules/app-iam/tests/app_iam.tftest.hcl` | 19 run với mock provider |
| `modules/app-iam/tests/app_iam_edge_cases.tftest.hcl` (QA viết) | 11 run trường hợp biên, nên `terraform test` trong `modules/app-iam` ra `30 passed` trên branch Task 8. Branch Task 9 thêm 5 run vào `app_iam.tftest.hcl` (danh sách policy độc quyền, boundary có `*`), tổng `35 passed` |
| `app/test/qa-task08-edge-cases.test.js` (QA viết) | 6 test; cả app có `tests 55`, `pass 55` khi chạy `node --test` |
| `envs/dev/main.tf`, `outputs.tf` | `module "app_iam"`, 2 output mới |
| `envs/dev/tests/app_iam_wiring.tftest.hcl` | 2 run kiểm root truyền đúng bucket, prefix và môi trường |
| `envs/dev/tests/*.tftest.hcl` (4 file có sẵn) | Thêm `mock_data "aws_partition"`, vì provider từ chối ARN có partition ngẫu nhiên của mock |

Sửa từ QA Task 7 ở đầu task này (commit có `(task 07)`):

- R7-01: câu trả lời IMDS dài quá 1024 byte hoặc rỗng giờ cho ra `"unknown"` (`app/src/imds.js`), có 3 test mới.
- R7-06: `app/src/stop.js` có hẹn giờ dự phòng 15 giây sau SIGTERM: shutdown chưa xong thì đóng hết kết nối (`closeAllConnections()`, có từ Node.js 18.2) và thoát. 5 test mới.
- R7-02: `modules/release` có biến `excludes`, mặc định `test/**`, `node_modules/**`, `**/.*`, `**/.*/**`, `**/*.log`. Cùng một danh sách file bị loại lọc cả version lẫn zip. 8 run mới với fixture `app_h` và `app_i`.
- R7-03: code, test và ADR không còn mã quyết định nội bộ; chỗ cũ ghi thẳng lý do.
- R7-04, R7-05: README của release ghi lý do tên `artifact_version` và liệt kê file test của QA; learning note Task 7 có số test mới.

Vì code app đổi, version của app trên branch này là `1e359c14033f` (trên branch Task 7 là `6ec71de93b7b`).

## Bạn cần làm

### Bước 1. Plan và apply

Điều kiện trước: đã đăng nhập AWS (`aws sts get-caller-identity`, `Arn` kết thúc bằng `user/devop2-admin`); `bootstrap/` đã được apply với code Task 7, nên SSM parameter `/devop2/artifacts-bucket-name` đã có; có `envs/dev/backend.hcl` (một dòng `bucket = "<tên state bucket>"`). Trước khi plan, `git status app` phải không in gì, để không có file lạ trong `app/` làm đổi version.

```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
git status app
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

Phải chạy lại `init`, vì root có module mới (`modules/app-iam`).

| State của dev | Dòng `Plan:` mong đợi |
|---|---|
| Rỗng (cuối buổi trước bạn đã gỡ môi trường) | `Plan: 34 to add, 0 to change, 0 to destroy.` |
| Còn 30 resource của Task 7 | `Plan: 5 to add, 0 to change, 1 to destroy.` |

Cách agent đo bằng `terraform test -verbose` với mock provider: run có `target = [module.app_iam]` ra `Plan: 4 to add, 0 to change, 0 to destroy.` (role, policy attachment, inline policy, instance profile; data source `aws_partition` không tính); run có `target = [module.release, module.app_iam]` ra `5 to add`, với key `app/dev/app-1e359c14033f.zip`. 34 = 30 resource của Task 7 (QA Task 7 đã đo) + 4. Số ở dòng thứ hai là suy ra, agent chưa đo: code app đổi nên key của zip đổi, mà đổi `key` thì Terraform thay object (`create_before_destroy`: tạo object mới trước, xóa object cũ sau), nên ra 4 + 1 tạo mới và 1 xóa. Thấy số khác thì dừng và gửi plan cho team.

Trong plan, kiểm tra 4 resource của `module.app_iam`:

- `aws_iam_role.this`: `name = "devop2-dev-app"`, `assume_role_policy` có một statement `Effect = "Allow"`, `Action = "sts:AssumeRole"`, `Principal = { Service = "ec2.amazonaws.com" }`; không có dòng `permissions_boundary`. Điều này chỉ đúng trên branch Task 8. Trên code cuối của `main`, role có boundary `devop2-workload-boundary` (thêm từ Task 14), nên plan có dòng `permissions_boundary` chứa ARN của policy đó; ARN có account ID, che khi dán. Xem `docs/learning/task-14.md` và `docs/evidence/task-08.md`.
- `aws_iam_role_policy_attachment.ssm`: `policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"`.
- `aws_iam_role_policy.artifacts`: `name = "read-app-releases"`, một statement `Action = "s3:GetObject"`, `Resource = "arn:aws:s3:::devop2-artifacts-<hex>/app/dev/*"`.
- `aws_iam_instance_profile.this`: `name = "devop2-dev-app"`, `role = "devop2-dev-app"`.

```powershell
terraform apply tfplan
terraform output app_role_name
terraform output app_instance_profile_name
```

Mong đợi: cả hai output là `"devop2-dev-app"`. Root không có output ARN của role, vì ARN chứa account ID.

### Bước 2. Kiểm tra trên IAM console

IAM console, **Roles**, `devop2-dev-app`:

- **Trust relationships**: một statement, principal `ec2.amazonaws.com`, action `sts:AssumeRole`.
- **Permissions**: `AmazonSSMManagedInstanceCore` (AWS managed) và inline policy `read-app-releases`, không có gì khác.
- **Permissions boundary**: không đặt (trên branch Task 8). Trên code cuối của `main`, console hiện boundary `devop2-workload-boundary`, thêm từ Task 14 (xem `docs/learning/task-14.md` và `docs/evidence/task-08.md`).
- Tab **Tags**: có `Project = devop2`, `Environment = dev`, `ManagedBy = terraform`, `Name = devop2-dev-app`.
- Phần Summary có **Instance profile ARN** (che account ID nếu chụp màn hình).

### Bước 3. Mô phỏng policy

Policy simulator của IAM chỉ đọc và không tính tiền. Nó đánh giá policy của role, không cần object có thật.

```powershell
$roleArn = aws iam get-role --role-name devop2-dev-app --query "Role.Arn" --output text
$bucket = aws ssm get-parameter --region ap-southeast-1 --name /devop2/artifacts-bucket-name --query "Parameter.Value" --output text
aws iam simulate-principal-policy --policy-source-arn $roleArn --action-names s3:GetObject --resource-arns "arn:aws:s3:::$bucket/app/dev/app-test.zip" "arn:aws:s3:::$bucket/app/prod/app-test.zip" --query "EvaluationResults[].ResourceSpecificResults[].[EvalResourceName,EvalResourceDecision]" --output table
aws iam simulate-principal-policy --policy-source-arn $roleArn --action-names s3:PutObject --resource-arns "arn:aws:s3:::$bucket/app/dev/app-test.zip" --query "EvaluationResults[].ResourceSpecificResults[].[EvalResourceName,EvalResourceDecision]" --output table
```

Mong đợi:

| Action | Resource | Kết quả |
|---|---|---|
| `s3:GetObject` | `.../app/dev/app-test.zip` | `allowed` |
| `s3:GetObject` | `.../app/prod/app-test.zip` | `implicitDeny` |
| `s3:PutObject` | `.../app/dev/app-test.zip` | `implicitDeny` |

Không dán `$roleArn` hay toàn bộ dòng lệnh: ARN có account ID. `--query` ở trên chỉ chọn tên resource (có tên bucket, không có account ID) và kết quả.

Đọc kết quả: simulator trả một kết quả cho mỗi action. `EvalDecision` ở cấp trên là kết quả chặt nhất trên mọi resource trong lệnh, nên lệnh đầu có `EvalDecision = implicitDeny` dù `app/dev/` được phép. Kết quả của từng resource nằm trong `ResourceSpecificResults` ([AWS CLI reference, simulate-principal-policy](https://docs.aws.amazon.com/cli/latest/reference/iam/simulate-principal-policy.html)). `implicitDeny` nghĩa là không policy nào cho phép; `explicitDeny` nghĩa là có một statement `Deny` khớp.

Agent cũng được chạy lệnh này (chỉ đọc) khi AWS CLI đã đăng nhập; lần này agent không có credential nên chưa chạy.

### Bước 4. Gỡ môi trường cuối buổi

Role không tính tiền, nhưng `envs/dev` còn NAT gateway và ALB tính theo giờ.

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform destroy
```

Mong đợi: `Destroy complete! Resources: 34 destroyed.` Kiểm tra: IAM không còn role `devop2-dev-app`; không còn `devop2-dev-alb`; không còn NAT gateway ở trạng thái Available; không còn Elastic IP có tag `Project = devop2`. `bootstrap/` giữ lại.

### Bước 5. Pull request

Branch `task-08-app-iam` đã có commit của agent. Push theo thứ tự ở `docs/team.md` mục 4, mở PR có `Closes #<số issue của Task 8>`, job `checks` phải xanh, merge bằng **Create a merge commit**.

## Khái niệm chính

**Role, trust policy và permissions policy.** IAM role là một danh tính không có mật khẩu hay access key cố định. Role có hai loại policy. Trust policy trả lời câu "ai được đội role này": ở đây chỉ dịch vụ EC2 (`ec2.amazonaws.com`) với action `sts:AssumeRole`. Permissions policy trả lời "đội role rồi thì làm được gì": ở đây là Session Manager và `s3:GetObject` trên `app/dev/*`.

**Instance profile.** EC2 không gắn role trực tiếp vào máy, mà gắn một instance profile, là cái hộp chứa đúng một role. Launch template ở Task 9 trỏ tới instance profile `devop2-dev-app`. Trên console, khi tạo role cho EC2 thì console tự tạo instance profile cùng tên; với Terraform phải tạo riêng.

**Credential tạm qua IMDS.** Máy có instance profile thì EC2 assume role thay cho máy và đưa credential tạm vào instance metadata service, ở `http://169.254.169.254/latest/meta-data/iam/security-credentials/devop2-dev-app`. AWS CLI và SDK trên máy tự đọc từ đó và tự lấy credential mới trước khi credential cũ hết hạn. Không có access key nào nằm trên đĩa. Vì vậy Task 9 bắt buộc IMDSv2 (cần token) và hop limit 1, để chống lỗi SSRF lấy credential này.

**Quyền tối thiểu (least privilege).** Mỗi quyền thêm vào là thêm một cách để máy bị chiếm gây hại. Role này không có `s3:PutObject` (máy không thay được bản release), không có `s3:ListBucket` (máy không liệt kê được bucket), và chỉ đọc `app/dev/*`, nên máy dev không đọc được `app/prod/*`. Resource chỉ có một dấu `*` ở cuối, sau `app/dev/`.

**Không có `s3:ListBucket` thì 403 thay cho 404.** Khi object không tồn tại, S3 chỉ trả `404 Not Found` cho ai có quyền `s3:ListBucket`; người không có quyền đó nhận `403 Access Denied`, để không lộ object nào có, object nào không ([S3 API, GetObject](https://docs.aws.amazon.com/AmazonS3/latest/API/API_GetObject.html)). Ở Task 9, nếu máy tải zip bị 403, kiểm key có đúng không trước, rồi mới kiểm quyền.

**Vì sao chưa cấp `kms:Decrypt`.** Bucket mã hóa bằng key AWS managed `aws/s3`. Key policy của mọi AWS managed key cho mọi principal trong account dùng key, với điều kiện request đi qua đúng dịch vụ đã tạo key (`kms:CallerAccount` và `kms:ViaService`, [tài liệu KMS](https://docs.aws.amazon.com/kms/latest/developerguide/conditions-kms.html)). Máy tải qua S3 nên thỏa cả hai. Tài liệu GetObject lại ghi cần `kms:Decrypt` trong identity-based policy, nên điều này chưa chắc; lần tải thật ở Task 9 sẽ kiểm. Thiếu thì thêm `kms:Decrypt` có điều kiện `kms:ViaService`.

**Permissions boundary.** Boundary là một managed policy đặt "trần" cho role: role chỉ làm được những gì vừa có trong policy của nó vừa có trong boundary. Task 14 tạo boundary `devop2-workload-boundary` và bắt role CI chỉ được tạo role có boundary, để CI không tự tạo một role mạnh hơn chính nó. Module đã có input `permissions_boundary_arn` (mặc định `null`) để lúc đó không phải sửa module.

**Partition.** ARN có dạng `arn:<partition>:...`. Partition là `aws` ở các Region thường, `aws-cn` ở Trung Quốc, `aws-us-gov` ở GovCloud. Module đọc partition bằng `data "aws_partition"` thay cho ghi cứng `aws`.

## Giải thích code

`modules/app-iam/main.tf`:

- `assume_role_policy = jsonencode({...})` có một statement với `Sid`, `Effect`, `Principal`, `Action`. Viết bằng `jsonencode()` nên test đọc lại được bằng `jsondecode()`.
- `permissions_boundary = var.permissions_boundary_arn`: `null` thì Terraform không đặt boundary.
- `policy_arn = "arn:${local.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"`. Account `aws` trong ARN nghĩa là policy do AWS quản lý.
- `local.artifacts_read_arn = "arn:${local.partition}:s3:::${var.artifacts_bucket_name}/app/${var.environment}/*"`. ARN của S3 không có Region và account ID.
- Validation của `artifacts_bucket_name` chỉ nhận tên bucket hợp lệ, nên không ai truyền được `*` hay `bucket/app` để nới rộng resource.

`modules/app-iam/tests/app_iam.tftest.hcl`: mock provider có `mock_data "aws_partition"` trả `aws`, vì mock mặc định trả chuỗi ngẫu nhiên. Run `role_name_and_trust_policy` so cả danh sách khóa của statement (`keys(...) == ["Action", "Effect", "Principal", "Sid"]`), nên thêm `Condition` hay `NotPrincipal` là test fail. Run `arns_follow_the_partition` dùng `override_data` trong run để đổi partition thành `aws-cn` và kiểm hai ARN đổi theo. Run `outputs` dùng `command = apply` vì ARN chỉ có sau apply (mock tự điền).

`envs/dev/tests/app_iam_wiring.tftest.hcl`: run `dev_app_iam` kiểm hai output và `module.app_iam.artifacts_read_arn` có đúng bucket trong SSM parameter; run `root_passes_environment_to_app_iam_module` đổi `environment = "prod"` để chứng minh root truyền biến, không ghi cứng.

**Thử phá** (mỗi lần một chỗ, chạy test, rồi trả lại):

| Sửa tạm | Kết quả |
|---|---|
| Resource thành `.../app/*` | 3 assert fail: `artifacts_inline_policy_dev` (2) và `no_wildcards` |
| Principal thành `["ec2.amazonaws.com", "ssm.amazonaws.com"]` | `role_name_and_trust_policy` fail; `no_wildcards` báo lỗi vì `Service` không còn là chuỗi |
| `permissions_boundary = null` | `permissions_boundary_when_set` fail (`null` khác ARN) |
| Root truyền `artifacts_bucket_name = "devop2-artifacts-wrong1"` | Cả 2 run của `app_iam_wiring.tftest.hcl` fail |

**Checkov.** Quét riêng `modules/app-iam`: `Passed checks: 14, Failed checks: 0, Skipped checks: 0`. Quét ở gốc repo (trong `scripts/check.ps1`): `Passed checks: 94, Failed checks: 0, Skipped checks: 18` (sau Task 7 là 79, 0, 18). Không có skip mới.

## Câu hỏi phỏng vấn

1. **Trust policy và permissions policy của một IAM role khác nhau thế nào?**
   Gợi ý: trust policy là resource-based policy gắn trên role, nói ai được `sts:AssumeRole` (ở đây chỉ `ec2.amazonaws.com`). Permissions policy là identity-based policy, nói role làm được gì sau khi được assume. Sai trust policy thì người lạ đội được role; sai permissions policy thì role làm được quá nhiều.

2. **Vì sao dùng instance profile thay cho access key trên máy EC2?**
   Gợi ý: credential tạm do EC2 cấp qua IMDS, tự xoay vòng, không nằm trên đĩa hay trong code, không ai phải nhớ đổi. Access key dài hạn có thể lộ qua log, image hay repo, và dùng được từ bất cứ đâu cho tới khi bị thu hồi.

3. **Máy tải object từ S3 bị 403. Bạn kiểm tra theo thứ tự nào?**
   Gợi ý: key có tồn tại không (thiếu `s3:ListBucket` thì object thiếu cũng ra 403); policy của role có đúng tiền tố không (`aws iam simulate-principal-policy`); bucket policy có `Deny` nào khớp không (ví dụ chỉ nhận HTTPS); object mã hóa KMS thì role có dùng được key không; policy của VPC endpoint. CloudTrail ghi lỗi `AccessDenied` kèm lý do.

## Bài tự làm

1. Thêm `"s3:ListBucket"` vào `Action` của inline policy (thành danh sách) và chạy `terraform test` trong `modules/app-iam`. Run nào fail, vì sao? `s3:ListBucket` có dùng được với resource `.../app/dev/*` không? (Gợi ý: action này áp lên bucket, `arn:aws:s3:::<bucket>`, không áp lên object.) Trả lại như cũ.
2. Sau khi apply, chạy thêm một lần simulator với `--action-names s3:GetObject` và resource `arn:aws:s3:::$bucket/app/devx/app-test.zip`. Kết quả là gì? Vì sao dấu `/` sau `dev` trong `app/dev/*` quan trọng?
3. Đọc nội dung `AmazonSSMManagedInstanceCore` trên trang tài liệu AWS. Các action có `Resource = "*"`. Vì sao AWS viết như vậy, và có nên viết policy riêng hẹp hơn không?

## Báo lại cho agent

Dán vào chat (và vào `docs/evidence/task-08.md`), nhớ che account ID:

- Dòng `Plan: ...` và `Apply complete! ...`, giá trị `app_role_name` và `app_instance_profile_name`.
- Ảnh hoặc ghi chú phần kiểm tra trên IAM console.
- 2 bảng của `simulate-principal-policy`.
- Dòng `Destroy complete! ...`.
- Link PR có job `checks` xanh.

## Chi phí

IAM role, policy, instance profile và policy simulator không tính tiền (cần kiểm chứng trên trang IAM; agent chưa tra trang giá). Khi `envs/dev` chạy, NAT gateway, Elastic IP của nó, ALB và 2 địa chỉ của ALB tính 0.0992 USD/giờ, cộng LCU và phí dữ liệu của NAT (`docs/cost-estimate.md`, mục 1, `ap-southeast-1`, tra ngày 2026-12-17). Gỡ dev cuối buổi.
