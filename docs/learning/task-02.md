# Task 02: Module `secure-bucket` và tầng bootstrap (remote state, budget)

## Mục tiêu

Sau task này bạn có:

- Một S3 bucket chứa Terraform state: có versioning, mã hóa, chặn public, chỉ nhận HTTPS, không xóa nhầm được.
- State của mọi tầng nằm trên S3 và có khóa: hai người (hoặc bạn và CI) không apply chồng lên nhau được.
- AWS Budgets $20/tháng gửi email khi chi phí thật vượt 80% và vượt 100%, hoặc dự báo vượt 100%.
- CI chạy `scripts/check.ps1` cho mọi pull request vào `main`.

## Agent đã tạo những file nào

| File | Dùng để |
|---|---|
| `modules/secure-bucket/` | Module bucket an toàn, dùng cho state (Task 2) và artifact (Task 7) |
| `modules/secure-bucket/tests/secure_bucket.tftest.hcl` | Test bằng mock provider: không cần credential AWS |
| `bootstrap/terraform.tf` | Phiên bản Terraform, provider, và khối `backend "s3"` đang comment, không có dòng `bucket` (mở ra sau lần apply đầu; tên bucket nằm trong `backend.hcl`) |
| `bootstrap/providers.tf` | Region và `default_tags` với `Environment = "bootstrap"` |
| `bootstrap/main.tf` | Hậu tố ngẫu nhiên, state bucket, budget |
| `bootstrap/variables.tf`, `outputs.tf`, `terraform.tfvars` | Biến (email không nằm ở đây), output `state_bucket_name` |
| `bootstrap/.terraform.lock.hcl` | Khóa phiên bản provider, có hash cho Windows và Linux (CI chạy Linux) |
| `bootstrap/tests/bootstrap.tftest.hcl` | Test tên bucket và cấu hình budget |
| `.github/workflows/ci.yml` | Job `checks`: chạy `scripts/check.ps1` trên mỗi pull request |
| `.github/dependabot.yml` | Mỗi tuần mở PR cập nhật các GitHub Action |
| `.github/pull_request_template.md` | Mẫu mô tả PR: thay đổi gì, vì sao, test thế nào, plan, rủi ro, rollback |
| `scripts/create-task-issues.ps1` | Tạo 16 issue cho Task 2-17 bằng `gh` |
| `docs/adr/0002-...md` | Quyết định dùng S3 backend với `use_lockfile` |
| `docs/adr/0007-checkov-exceptions.md` | Danh sách check Checkov được bỏ qua, kèm lý do |
| `docs/runbook.md` | Thêm mục migrate state, kiểm tra lock, xử lý lỗi tải provider |

## Bạn cần làm

### Bước 1. Điền thông tin và apply bootstrap

1. Mở `bootstrap/terraform.tfvars`, kiểm tra `repository_url` là địa chỉ repo của bạn: `https://github.com/Chibao78-code/devop2-aws-terraform`.
2. Đăng nhập AWS (xem `docs/runbook.md`), rồi đặt email nhận cảnh báo. Email chỉ nằm trong biến môi trường của cửa sổ PowerShell này, không ghi vào file nào:

   ```powershell
   $env:AWS_PROFILE = "devop2"
   $env:TF_VAR_budget_email = "<email của bạn>"
   Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
   terraform init
   terraform plan -out=tfplan
   ```

3. Đọc plan. Kết quả mong đợi: `Plan: 9 to add, 0 to change, 0 to destroy` (1 `random_id`, 7 resource của bucket, 1 budget). Email hiện là `(sensitive value)` vì biến được đánh dấu `sensitive`.
4. Apply đúng file plan vừa đọc, rồi lấy tên bucket:

   ```powershell
   terraform apply tfplan
   terraform output -raw state_bucket_name
   ```

5. Trên console S3, mở bucket và kiểm tra tab **Properties** (Bucket Versioning: Enabled; Default encryption: SSE-KMS, Bucket Key: Enabled) và tab **Permissions** (Block all public access: On; Object Ownership: Bucket owner enforced; bucket policy có `DenyInsecureTransport` và `DenyAccessPoints`).
6. Vào **Billing and Cost Management, Budgets**: thấy `devop2-bootstrap-monthly-budget`, $20, 3 cảnh báo (ACTUAL 80%, ACTUAL 100%, FORECASTED 100%; cảnh báo ACTUAL 100% có từ rà soát ngày 2026-12-24). Tên theo quy ước `devop2-<env>-<thành phần>` với môi trường `bootstrap` (QA R2-02). Tên mới còn tránh lỗi trùng tên nếu máy cũ từng tạo budget `devop2-monthly-cost`: budget đó vẫn còn trên AWS dù state đã mất. Nếu còn thấy budget cũ đó, nó không có trong state, và bạn sẽ nhận email cảnh báo hai lần; báo TL trước khi xóa nó trên console.

Nếu `terraform init` báo `wsarecv: An established connection was aborted`, chạy `$env:GODEBUG = "http2client=0"` rồi init lại (xem runbook).

### Bước 2. Migrate state lên S3

Làm theo mục "Bootstrap and state migration" trong `docs/runbook.md`. Tóm tắt:

1. Tạo file `bootstrap/backend.hcl` chỉ có một dòng `bucket = "<tên state bucket>"` (cách tạo bằng PowerShell ở mục "Backend configuration file" của runbook). File này nằm trong `.gitignore`, không bị commit.
2. Mở comment khối `backend "s3"` trong `bootstrap/terraform.tf`. Khối này không có dòng `bucket`, nên không phải điền tên bucket vào code.
3. Chạy `terraform init -migrate-state -backend-config=backend.hcl` và trả lời `yes`.

Làm thêm `envs/dev/backend.hcl` với cùng nội dung; Task 3 dùng file này. Bạn cũng có thể bảo agent mở comment khối backend; agent không cần biết tên bucket.

**Vì sao tên bucket không nằm trong code.** Khối `backend` không đọc được biến. Cách cũ là ghi thẳng tên bucket vào `terraform.tf`, nên code có placeholder cho tới khi bạn apply bootstrap, và mỗi branch phải sửa lại. Terraform cho phép bỏ trống một số thiết lập của backend rồi truyền lúc `init` (partial configuration): trên máy bạn bằng file `backend.hcl`, trên CI bằng `-backend-config="bucket=..."` (Task 13). Terraform lưu thiết lập đã gộp trong thư mục `.terraform/`, nên các lệnh `plan` sau đó không cần thêm cờ.

### Bước 3. Demo khóa state

Làm theo mục "Verify state locking" trong runbook. Chụp màn hình lỗi `Error acquiring the state lock` ở terminal 2 và object `.tflock` trong bucket.

### Bước 4. GitHub: issue, ruleset, pull request

1. Sau khi repo đã có trên GitHub và bạn đã `gh auth login`:

   ```powershell
   .\scripts\create-task-issues.ps1 -WhatIf     # xem trước, không gọi GitHub
   .\scripts\create-task-issues.ps1             # tạo 16 issue
   ```

2. Tạo ruleset cho `main`: **Settings, Rules, Rulesets, New branch ruleset**. Target: default branch. Bật **Restrict deletions**, **Require a pull request before merging**, **Require status checks to pass** (thêm check `checks`, check này chỉ hiện ra sau khi CI chạy ít nhất một lần), **Block force pushes**.
3. Tạo branch, commit, push, mở PR có dòng `Closes #<số issue của Task 2>`. Job `checks` phải xanh.

## Khái niệm chính

**State là gì.** File JSON ghi lại mỗi resource trong code ứng với object thật nào trên AWS (ID, ARN, thuộc tính). Terraform dùng state để biết lần chạy tới cần tạo, sửa hay xóa gì. State chứa giá trị dạng chữ thường, có thể có cả secret, nên phải mã hóa và không bao giờ commit.

**Vì sao cần remote state.** State trên laptop thì CI không đọc được, người khác không dùng được, mất máy là mất state. Khi mất state, Terraform tưởng chưa có gì và sẽ tạo trùng toàn bộ hạ tầng.

**Locking.** Khi hai lần `apply` chạy cùng lúc, cả hai đọc cùng một state cũ, rồi lần ghi sau đè lên lần ghi trước. Với `use_lockfile = true`, Terraform tạo object `<key>.tflock` bằng conditional write của S3: chỉ một bên tạo được, bên kia nhận lỗi `Error acquiring the state lock`. Cách khóa bằng DynamoDB cũ đã bị HashiCorp đánh dấu deprecated.

**Versioning.** Mỗi lần ghi state, S3 giữ bản cũ thành noncurrent version. Apply hỏng hay state bị ghi sai thì khôi phục bản trước. Lifecycle xóa bản cũ sau 90 ngày để chi phí không tăng mãi.

**Bài toán con gà và quả trứng.** Bucket chứa state được tạo bằng Terraform, nhưng trước khi bucket tồn tại thì state của chính nó không có chỗ để lưu. Cách giải: apply bootstrap bằng local state một lần, rồi `terraform init -migrate-state -backend-config=backend.hcl` để chép state lên bucket vừa tạo.

**`prevent_destroy`.** Terraform từ chối mọi plan có xóa bucket này. Muốn xóa thật phải sửa code qua PR, nên không xóa nhầm được bằng một lệnh `destroy`.

**Chặn HTTP bằng bucket policy.** Điều kiện `aws:SecureTransport = "false"` đúng khi request đi qua HTTP thường. Statement `Deny` với điều kiện này làm mọi request không mã hóa đường truyền bị từ chối, kể cả từ admin.

**Chặn access point (thêm sau rà soát ngày 2026-12-24).** S3 access point là một "cửa" khác vào cùng bucket, có ARN và policy riêng. Các role CI bị `Deny` trên `<state bucket>/bootstrap/*` bằng ARN của bucket; một request đi qua access point dùng ARN của access point, nên có thể không khớp `Deny` đó. Dự án không dùng access point, nên bucket policy có thêm statement `DenyAccessPoints`: `Deny` mọi `s3:*` khi điều kiện `Null` của `s3:DataAccessPointArn` là `false`, tức là khi request có khóa này, chỉ xảy ra khi request đi qua access point ([Service Authorization Reference cho S3](https://docs.aws.amazon.com/service-authorization/latest/reference/list_amazons3.html), mục condition keys, tra ngày 2026-12-24). Toán tử `Null` kiểm một khóa có mặt hay không: `"false"` nghĩa là "khóa có mặt".

**SSE-KMS với key `aws/s3` và Bucket Key.** Object được mã hóa bằng KMS key do AWS quản lý, không tốn phí key. Bucket Key giảm số lần gọi KMS (mỗi lần gọi đều tính tiền) bằng cách dùng một key trung gian ở mức bucket. Cập nhật sau rà soát ngày 2026-12-24: khối `backend "s3"` không đặt `encrypt = true`, vì khi không có `kms_key_id`, Terraform gửi header `AES256` với file state và file lock, và header đó ghi đè cách mã hóa mặc định của bucket bằng SSE-S3. Không có header, S3 dùng SSE-KMS mặc định của bucket cho cả state (ADR 0002, mục "Update 2026-12-24").

**Budget và credit.** Mặc định AWS Budgets trừ credit vào chi phí. Bạn còn $200 credit nên chi phí hiện gần $0, và budget sẽ không bao giờ báo. `cost_types { include_credit = false }` làm budget tính trên chi phí thật trước khi trừ credit. ACTUAL 80% báo khi đã tiêu $16; ACTUAL 100% báo khi đã tiêu quá $20; FORECASTED 100% báo khi AWS dự đoán cả tháng sẽ vượt $20. AWS cần khoảng 5 tuần dữ liệu sử dụng mới tính được dự báo, nên ở tài khoản mới cảnh báo FORECASTED chưa bắn được; mỗi cảnh báo ACTUAL chỉ gửi một lần mỗi kỳ ([AWS Budgets best practices](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-best-practices.html), mục "Setting budget alerts", tra ngày 2026-12-24). Vì vậy có thêm cảnh báo ACTUAL 100%: thiếu nó, những tuần đầu bạn chỉ nhận một email ở $16 và không có email nào khi chi phí vượt $20.

**Test với mock provider.** `mock_provider "aws" {}` thay AWS bằng provider giả: Terraform plan và apply như thật nhưng không gọi API nào. Thuộc tính computed (ARN, ID) là chuỗi ngẫu nhiên 8 ký tự. Vì vậy output `id` của module lấy từ `bucket` (giá trị bạn đặt), thay vì `id` do AWS sinh ra; ngoài đời hai giá trị này giống nhau. Provider `random` chạy thật nên test kiểm tra được hậu tố là 6 ký tự hex.

**Pin GitHub Action theo commit SHA.** Tag như `v4` có thể bị kẻ chiếm repo trỏ sang code độc (sự cố Trivy 3/2026, HashiCorp CI 12/2026). Commit SHA không đổi được. Comment `# v4.0.1` để người đọc biết phiên bản, và Dependabot cập nhật cả SHA lẫn comment.

## Giải thích code

`modules/secure-bucket/main.tf`:

- Từ AWS provider v4, cấu hình bucket được tách thành nhiều resource (`aws_s3_bucket_versioning`, `..._server_side_encryption_configuration`, ...). Mỗi resource quản lý một phần, nên plan cho biết chính xác phần nào đổi.
- `depends_on = [aws_s3_bucket_public_access_block.this]` trong bucket policy: S3 từ chối hai thay đổi đồng thời lên cùng cấu hình truy cập của một bucket, nên ta bắt chúng chạy lần lượt.
- `filter {}` rỗng trong lifecycle nghĩa là áp dụng cho mọi object.
- Ba dòng `# checkov:skip=...` nằm ngay trong resource bucket, lý do chi tiết ở ADR 0007.

`modules/secure-bucket/variables.tf`: hai `validation` chặn tên bucket sai quy tắc S3 ngay lúc plan, trước khi gọi AWS. Tên có dấu chấm bị cấm vì dấu chấm làm hỏng chứng chỉ HTTPS khi truy cập kiểu `bucket.s3.amazonaws.com`.

`bootstrap/variables.tf`: `budget_email` có `sensitive = true` nên không hiện trong plan và log. `monthly_budget_usd` là string vì API của AWS Budgets nhận số tiền dạng chuỗi. `validation` đòi hai điều: chuỗi khớp mẫu `^([0-9]*\.)?[0-9]+$` của Budgets API, và giá trị lớn hơn 0. Chỉ dùng `tonumber()` là chưa đủ: hàm này nhận cả `"1e3"`, `"+20"`, `"20."` và `"Inf"`, mà API sẽ từ chối, nhưng chỉ lúc apply (QA R2-13). Mẫu một mình lại nhận `"0"` và `"0.0"`, nên cần thêm điều kiện `> 0`.

`bootstrap/tests/bootstrap.tftest.hcl`: `command = apply` để random sinh hậu tố thật; `expect_failures = [var.monthly_budget_usd]` kiểm tra validation thật sự chặn giá trị `"twenty"`.

### Bổ sung test sau QA review

QA review (`docs/qa/review-task-02.md`, R2-06 và R2-07) chỉ ra vài quy tắc chưa có test. Test đã bổ sung:

- `modules/secure-bucket/tests/secure_bucket.tftest.hcl`: mỗi quy tắc đặt tên còn thiếu có một run riêng, gồm tên 64 ký tự, tên kết thúc bằng gạch ngang, tiền tố `sthree-` và `amzn-s3-demo-`, các hậu tố `--ol-s3`, `--x-s3`, `--table-s3` và `-an`. Hai run `accepts_name_with_3_characters` và `accepts_name_with_63_characters` kiểm chiều ngược lại: tên hợp lệ dài đúng 3 và đúng 63 ký tự phải được chấp nhận. Hai run này còn assert `length(var.name)`, để chắc chuỗi trong test dài đúng như tên run nói.
- `bootstrap/tests/bootstrap.tftest.hcl`: hai assert về notification kiểm thêm `comparison_operator == "GREATER_THAN"` và danh sách người nhận có đúng 1 địa chỉ là `var.budget_email`. Hai run mới chứng minh validation từ chối `"0"` và `"-5"`.
- Sau QA Task 4 (đổi tên budget thành `devop2-bootstrap-monthly-budget` cho đúng quy ước đặt tên và để không trùng với budget cũ, R2-02; kiểm số tiền theo đúng dạng mà Budgets API nhận, R2-13): run `creates_state_bucket_and_budget` assert tên budget là `devop2-bootstrap-monthly-budget`; các run `rejects_exponent_budget`, `rejects_plus_sign_budget`, `rejects_trailing_dot_budget`, `rejects_infinite_budget` và `rejects_zero_decimal_budget` chặn `"1e3"`, `"+20"`, `"20."`, `"Inf"` và `"0.0"`; run `accepts_leading_dot_budget` nhận `".5"`, vì mẫu của API cho phép. Thử phá: bỏ điều kiện `> 0` thì run `rejects_zero_budget` fail với `Missing expected failure`.

**Vì sao test cả đầu vào sai.** Validation cũng là code. Một regex sửa nhầm vẫn chạy bình thường, và không ai biết nó đã ngừng chặn tên sai. Run có `expect_failures` chứng minh validation chặn đúng thứ cần chặn, ngay lúc plan, trước khi gọi AWS. Giá trị ở biên (3, 63 và 64 ký tự) là chỗ hay sai lệch một đơn vị, nên mỗi biên có test riêng. Test cho tên hợp lệ ở biên cũng cần, vì validation quá chặt sẽ từ chối tên đúng.

**Biến sensitive trong assert.** `budget_email` là biến sensitive, nên Terraform đánh dấu sensitive cho cả tập `notification` của budget. Assert so sánh thẳng với `var.budget_email` vẫn chạy, không cần `nonsensitive()`. Khi assert fail, Terraform chỉ in `(sensitive value)` thay cho giá trị, nên `error_message` phải tự nói rõ điều gì sai.

**Thử phá.** Tạm sửa code, chạy `terraform test`, rồi trả lại như cũ:

| Sửa tạm | Kết quả |
|---|---|
| `bootstrap/main.tf`: notification ACTUAL dùng `LESS_THAN` thay cho `GREATER_THAN` | Assert về notification ACTUAL fail: `3 passed, 1 failed` |
| `bootstrap/main.tf`: notification ACTUAL gửi tới `other@example.com` | Cùng assert đó fail |
| `modules/secure-bucket/variables.tf`: bỏ `-an` khỏi regex hậu tố | Run `rejects_reserved_suffix_an` fail với lỗi `Missing expected failure` |
| `modules/secure-bucket/variables.tf`: cho phép tên 64 ký tự (`{1,61}` thành `{1,62}`) | Run `rejects_name_that_is_too_long` fail với lỗi `Missing expected failure` |

Ở lần thử cuối, AWS provider cũng báo `expected length of bucket to be in the range (0 - 63)`: mock provider chỉ thay phần gọi API, phần kiểm tra cấu hình của provider vẫn chạy. Run vẫn fail, vì `expect_failures = [var.name]` đòi lỗi phải đến từ validation của `var.name`. Ở hai lần thử với `variables.tf`, các run đứng sau run lỗi hiện `skip`: Terraform không chạy tiếp các run còn lại trong file sau lỗi đó.

## Câu hỏi phỏng vấn

1. **State chứa gì, vì sao phải mã hóa?**
   Gợi ý: ánh xạ từ resource trong code sang ID thật, cùng toàn bộ thuộc tính, có thể gồm mật khẩu database hay private key ở dạng chữ thường. Ai đọc được state là đọc được các giá trị đó, nên phải mã hóa, chặn public và giới hạn quyền đọc.

2. **Locking giải quyết vấn đề gì?**
   Gợi ý: hai lần apply đồng thời cùng đọc một state, lần ghi sau làm mất thay đổi của lần trước, state lệch với hạ tầng thật. Lock bảo đảm tại một thời điểm chỉ một tiến trình được ghi.

3. **Vì sao cần versioning cho state bucket?**
   Gợi ý: để khôi phục state khi bị ghi hỏng, bị xóa, hoặc sau một apply sai. Không có versioning thì mất state gần như là mất khả năng quản lý hạ tầng bằng Terraform.

4. **Vì sao bootstrap phải apply trước bằng local state?**
   Gợi ý: backend phải tồn tại trước khi Terraform lưu state vào đó. Bootstrap tạo backend, nên lần đầu dùng local state, sau đó migrate.

5. **Vì sao budget không tính credit?**
   Gợi ý: credit làm chi phí hiển thị gần 0, nên cảnh báo không bao giờ bắn. Tính trên chi phí thật cho biết sớm khi có tài nguyên quên xóa, trước khi credit cạn.

6. **Test Terraform không cần credential bằng cách nào?**
   Gợi ý: mock provider. Terraform chạy plan và apply với provider giả, kiểm tra cấu hình (tên, cờ bảo mật, policy) mà không tạo tài nguyên thật. Không thay được test tích hợp, nhưng chạy nhanh và miễn phí trên mọi PR.

## Bài tự làm

1. Đổi `monthly_budget_usd` thành `"25"` trong `terraform.tfvars`, chạy `terraform plan`, đọc dòng `~ limit_amount` để thấy đây là update in-place. Trả lại `"20"` (xóa dòng) và plan lại để thấy `No changes`.
2. Trong `modules/secure-bucket/main.tf`, tạm đổi `status = "Enabled"` thành `"Suspended"`, chạy `terraform test` trong thư mục module và đọc thông báo lỗi. Trả lại như cũ.
3. Mở `bootstrap/.terraform.lock.hcl`: vì sao mỗi provider có nhiều dòng `h1:` và `zh:`? (Gợi ý: `h1:` là hash của gói cho từng nền tảng đã khóa, `zh:` là hash của các file zip do registry công bố.)

## Báo lại cho agent

Dán vào chat (và vào `docs/evidence/task-02.md`), nhớ che account ID:

- Dòng `Plan: ...` và `Apply complete! ...` của bootstrap.
- Output `state_bucket_name` (tên bucket không chứa account ID, dán được).
- Output của `terraform init -migrate-state` và `terraform state list`.
- Lỗi lock ở terminal 2.
- Link PR có job `checks` xanh.
