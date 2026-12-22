# Task 07: App Node.js và bản release có version

## Mục tiêu

Sau task này dự án có:

- Một app Node.js 24 nhỏ trong `app/`, không dependency. App trả `GET /health` (cho health check của ALB), `GET /` (instance ID, AZ và version), 404 cho đường khác, và tắt êm khi nhận SIGTERM.
- Module `modules/release`: nén `app/` (trừ `app/test/`) thành zip, đặt tên theo hash nội dung, upload lên S3 với key `app/<env>/app-<version>.zip`.
- `bootstrap/` có thêm bucket `devop2-artifacts-<hex>` (cùng hậu tố với state bucket) và SSM parameter `/devop2/artifacts-bucket-name` chứa tên bucket.
- `envs/dev` đọc parameter đó và gọi module `release`.

Task này chưa có máy chạy app (Task 9). Nó chuẩn bị cho vấn đề 1 (ALB biết máy nào khỏe nhờ `/health`, `/` cho thấy AZ nào trả lời) và vấn đề 3 (deploy không downtime ở Task 10).

## Agent đã tạo những file nào

| File | Dùng để |
|---|---|
| `app/package.json` | `private: true`, `scripts.test = "node --test"`, `engines.node = ">=24"`. Có file này thì `scripts/check.ps1` tự chạy `node --test` |
| `app/server.js` | Entry point: đọc biến môi trường, gọi `startServer`, đăng ký SIGTERM và SIGINT. Chỉ chạy khi là chương trình chính (`require.main === module`) |
| `app/src/config.js` | Đọc `PORT` (mặc định 3000), `APP_VERSION` (mặc định `unknown`), `IMDS_ENDPOINT` (mặc định `http://169.254.169.254`), kiểm giá trị sai |
| `app/src/imds.js` | Đọc instance ID và AZ bằng IMDSv2, một hạn chót cho cả lần đọc, lỗi thì trả `"unknown"` |
| `app/src/handler.js` | Định tuyến và trả JSON |
| `app/src/server.js` | Tạo HTTP server (`keepAliveTimeout` 65000, `headersTimeout` 66000), hàm `shutdown` |
| `app/src/log.js` | Log JSON một dòng ra stdout |
| `app/test/*.test.js`, `app/test/fake-imds.js` | Test của app (số test ở cuối mục này); IMDS giả chạy trên `127.0.0.1` cổng ngẫu nhiên |
| `modules/release/*` | Module release, README, test (11 run lúc đầu), fixture |
| `bootstrap/main.tf`, `outputs.tf`, `tests/artifacts.tftest.hcl` | Artifacts bucket, SSM parameter, output `artifacts_bucket_name`, test |
| `envs/dev/main.tf`, `outputs.tf`, `terraform.tf`, `.terraform.lock.hcl` | `data "aws_ssm_parameter"`, `module "release"`, output `app_version` và `artifact_key`, provider `hashicorp/archive ~> 2.0` (khóa 2.8.1 cho `windows_amd64` và `linux_amd64`) |
| `envs/dev/tests/release_wiring.tftest.hcl` | Test nối module release với `override_data` cho SSM parameter |
| `docs/adr/0004-app-packaging-and-deployment.md` | ADR về cách đóng gói và deploy |
| `docs/adr/0007-checkov-exceptions.md` | Dòng mới cho `CKV2_AWS_34` |

Sửa từ QA Task 6 (commit `88927cc`): `deletion_protection` và `alb_deletion_protection` chặn `null` (R6-01), module `alb` có output `vpc_id` và test root so với VPC của dev (R6-02), lý do `CKV2_AWS_5` ghi đúng hành vi (R6-03), README của `alb` liệt kê file test QA (R6-05).

**Số test theo thời gian.** Lúc dev bàn giao Task 7: `node --test` có 26 test, `modules/release` có 11 run. QA Task 7 thêm 15 test app (`app/test/qa-edge-cases.test.js`) và 5 run (`modules/release/tests/release_edge_cases.tftest.hcl`), thành 41 và 16. Đầu Task 8, dev sửa các phát hiện của QA Task 7 trên branch `task-08-app-iam`: thêm 3 test IMDS (R7-01), 5 test dừng app (R7-06) và 8 run cho danh sách loại trừ của release (R7-02), thành 49 test app và 24 run. Vì vậy, trên branch Task 8 trở đi, `node --test` in `pass 49`, và version của app khác `6ec71de93b7b` (code app đổi); dùng số trong learning note của task đang làm.

**Sửa ở đầu Task 8 (R7-02).** Release không còn lấy mọi file ngoài `test/`. Biến `excludes` của `modules/release` có mặc định `test/**`, `node_modules/**`, `**/.*`, `**/.*/**`, `**/*.log`: bỏ test, thư viện cài bằng `npm install`, mọi file hoặc thư mục bắt đầu bằng dấu chấm (`.env`, `.git`) và file log. Cùng một danh sách lọc cả version lẫn zip. Version vẫn tính trên file có trong thư mục lúc plan, không phải file Git theo dõi, nên trước khi plan nên chạy `git status app` và thấy rỗng.

## Bạn cần làm

### Bước 1. Plan và apply

Điều kiện trước: đã đăng nhập AWS, có `bootstrap/backend.hcl` và `envs/dev/backend.hcl` (mỗi file một dòng `bucket = "<tên state bucket>"`, `docs/runbook.md`, mục "Backend configuration file"). Làm bootstrap trước, vì plan của dev đọc SSM parameter do bootstrap tạo; chưa có parameter thì plan dev báo lỗi không tìm thấy parameter.

**1a. Bootstrap: thêm bucket và parameter.**

```powershell
$env:AWS_PROFILE = "devop2"
aws sts get-caller-identity
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
$env:TF_VAR_budget_email = "<email của bạn>"
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

`Arn` phải kết thúc bằng `user/devop2-admin`; kết quả có account ID, che trước khi dán.

| State của bootstrap | Dòng `Plan:` mong đợi |
|---|---|
| Có 9 resource của Task 2 | `Plan: 8 to add, 0 to change, 0 to destroy.` |
| Rỗng | `Plan: 17 to add, 0 to change, 0 to destroy.` |

8 = 7 resource của artifacts bucket (bucket, versioning, mã hóa, chặn public, ownership, policy, lifecycle) + 1 SSM parameter. Agent đo cả hai số bằng `terraform test -verbose` với mock provider: run `plan` trên state rỗng ra `17 to add`; run `apply` có `target = [random_id.suffix, module.state_bucket, aws_budgets_budget.monthly]` rồi run `plan` ra `8 to add`.

Trong plan, kiểm tra: `module.artifacts_bucket.aws_s3_bucket.this` có `bucket = "devop2-artifacts-<hex>"` với `<hex>` giống state bucket; `aws_ssm_parameter.artifacts_bucket_name` có `name = "/devop2/artifacts-bucket-name"`, `type = "String"`, `insecure_value` là tên bucket (đọc được, không bị ẩn).

```powershell
terraform apply tfplan
terraform output artifacts_bucket_name
```

Bootstrap được giữ lại giữa các buổi; bucket mới và parameter gần như không tốn tiền (mục Chi phí bên dưới).

**1b. dev: thêm bản release.**

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

Phải chạy lại `init`, vì root có module mới (`modules/release`) và provider mới (`hashicorp/archive` 2.8.1, lấy theo lock file).

| State của dev | Dòng `Plan:` mong đợi |
|---|---|
| Rỗng (cuối buổi Task 6 bạn đã gỡ môi trường) | `Plan: 30 to add, 0 to change, 0 to destroy.` |
| Còn 29 resource của Task 3–6 | `Plan: 1 to add, 0 to change, 0 to destroy.` |

30 = 29 resource của Task 3–6 + 1 object S3. Data source (`aws_ssm_parameter`, `archive_file`) không tính vào số này. Agent đo bằng `terraform test -verbose` với mock provider, chia theo `target` vì output đầy đủ quá dài: `target = [module.network]` ra `20 to add`; `target = [module.security, module.alb, module.release]` ra `13 to add`, trong đó có 3 resource network mà các module kia phụ thuộc (VPC, 2 public subnet). 20 + 13 − 3 = 30. Run chỉ có module release thêm đúng 1 resource, nên trên state của Task 6 plan ra `1 to add`. Sửa từ QA Task 6 chỉ thêm output và validation, không đổi resource nào, nên không có `to change`.

Trong plan, kiểm tra `module.release.aws_s3_object.app`: `bucket = "devop2-artifacts-<hex>"`, `key = "app/dev/app-6ec71de93b7b.zip"`, `source = "./build/app-6ec71de93b7b.zip"`, `content_type = "application/zip"`. Version `6ec71de93b7b` là giá trị agent tính cho `app/` trên branch này (test của dev); đổi bất kỳ file nào trong `app/` ngoài `app/test/` thì version đổi. `Changes to Outputs` có `app_version` và `artifact_key` đã biết giá trị ngay lúc plan.

Plan cũng ghi file zip vào `envs/dev/build/` (Git bỏ qua thư mục này). Apply đọc zip từ đó, nên plan và apply phải chạy trên cùng máy.

```powershell
terraform apply tfplan
terraform output app_version
terraform output artifact_key
terraform plan
```

Kết quả mong đợi của lần `plan` thứ hai: `No changes.` Zip được tạo lại nhưng giống hệt từng byte, và version không đổi. Agent đã kiểm zip ổn định: 2 tiến trình `terraform test` riêng trên `envs/dev` cho cùng SHA-256 `5e587f95f7e7f7f7403f86197569f2c8715f3c0698ea1630889ac6cfa636d8ff`; trên AWS thì chưa chạy.

**1c. Kiểm object trong bucket.**

```powershell
$bucket = aws ssm get-parameter --region ap-southeast-1 --name /devop2/artifacts-bucket-name --query "Parameter.Value" --output text
$key = terraform output -raw artifact_key
aws s3api head-object --region ap-southeast-1 --bucket $bucket --key $key --query "[ContentLength,ServerSideEncryption]" --output text
```

Mong đợi: kích thước vài KB và `aws:kms` (bucket mặc định mã hóa SSE-KMS với key `aws/s3`). Không bỏ `--query`: output đầy đủ của `get-parameter` có ARN chứa account ID.

Xem nội dung zip trên máy:

```powershell
Add-Type -AssemblyName System.IO.Compression.FileSystem
$version = terraform output -raw app_version
$zip = [System.IO.Compression.ZipFile]::OpenRead((Resolve-Path ".\build\app-$version.zip").Path)
$zip.Entries.FullName
$zip.Dispose()
```

Mong đợi đúng 7 mục: `package.json`, `server.js`, `src/config.js`, `src/handler.js`, `src/imds.js`, `src/log.js`, `src/server.js`. Không có mục nào dưới `test/`.

**1d. Gỡ môi trường dev cuối buổi.** Chỉ gỡ `envs/dev`; `bootstrap/` giữ lại.

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform destroy
```

Mong đợi: `Destroy complete! Resources: 30 destroyed.` Lệnh này xóa cả object zip, vì Terraform quản lý nó trong `envs/dev`; lần apply sau upload lại. Bucket có versioning, nên S3 giữ bản cũ dưới dạng noncurrent version và một delete marker; lifecycle của `modules/secure-bucket` xóa bản cũ sau 90 ngày. Kiểm tra: không còn `devop2-dev-alb`, không còn NAT gateway Available, state bucket và artifacts bucket vẫn còn.

### Bước 2. Chạy app trên máy

Không cần AWS. Mở một cửa sổ PowerShell:

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\app"
node --test
$env:APP_VERSION = "local-test"
node server.js
```

`node --test` mong đợi `fail 0` (trên branch Task 7 là `pass 41` khi có test của QA; từ branch Task 8 là `pass 49`). Khi chạy `node server.js`, máy bạn không có IMDS, nên app chờ tối đa khoảng 2 giây rồi in một dòng log JSON có `"event":"started"`, `"port":3000`, `"instanceId":"unknown"` và `metadataError`. App vẫn chạy bình thường.

Mở cửa sổ PowerShell thứ hai:

```powershell
curl.exe -i http://localhost:3000/health
curl.exe -i http://localhost:3000/
curl.exe -i http://localhost:3000/khong-co
```

Mong đợi lần lượt: `200` với `{"status":"ok"}`; `200` với `{"instanceId":"unknown","availabilityZone":"unknown","version":"local-test"}`; `404` với `{"error":"not found"}`. Header có `Content-Type: application/json; charset=utf-8`. `curl.exe` dùng HTTP/1.1 và không xin đóng kết nối, nên header còn có `Keep-Alive: timeout=65` (agent kiểm bằng client keep-alive của Node trong test `a keep-alive client is told the 65-second timeout`, chưa kiểm bằng `curl.exe`).

Quay lại cửa sổ đầu, bấm Ctrl+C. App in `{"event":"stopping","signal":"SIGINT"}` rồi `{"event":"stopped","forced":false}` và thoát. Agent chưa chạy `curl.exe` (không có trong danh sách lệnh của agent); các kết quả trên lấy từ test.

### Bước 3. Pull request

Branch `task-07-app-release` đã có commit của agent. Push theo thứ tự ở `docs/team.md` mục 4, mở PR có `Closes #<số issue của Task 7>`, job `checks` phải xanh (lần đầu có dòng `PASS  node --test (app)`), merge bằng **Create a merge commit**.

## Khái niệm chính

**Version theo nội dung (content hash).** Version là 12 ký tự đầu của SHA-256 tính trên danh sách `<đường dẫn>:<SHA-256 của file>`, sắp theo đường dẫn. Cùng nội dung thì cùng version, trên Windows hay Linux, hôm nay hay tuần sau. Đổi một byte thì version đổi, key S3 đổi, và Task 10 thấy có bản mới để thay máy. Không cần ai nhớ tăng số version. Từ version, bạn tìm lại được commit: checkout commit nào cho ra đúng version đó thì đó là code đang chạy.

**Vì sao hash nội dung file, không hash file zip.** Zip là sản phẩm của công cụ nén. Nâng phiên bản provider `archive` có thể đổi cách nén, làm zip khác byte dù code không đổi, và mọi máy bị thay vô ích. Hash file nguồn chỉ đổi khi code đổi. Agent vẫn kiểm zip ổn định (provider đặt thời gian sửa đổi của mọi file trong zip về 0, `output_file_mode = "0644"` đặt quyền file), vì plan thứ hai phải ra `No changes`.

**Vì sao không dùng `etag`.** `etag` của `aws_s3_object` là cách cũ để Terraform biết file đổi. Tài liệu provider v6.75.0 ghi `etag` không dùng được với SSE-KMS, mà bucket của dự án mã hóa SSE-KMS. `source_hash` thì làm Terraform upload lại cùng một key. Ở đây key đổi theo nội dung, nên bản mới luôn là object mới; không cần cả hai.

**SSM Parameter Store làm "danh bạ".** Tên bucket có hậu tố ngẫu nhiên, chỉ biết sau khi apply bootstrap. Thay vì chép tên vào `terraform.tfvars`, bootstrap ghi tên vào parameter `/devop2/artifacts-bucket-name`, và dev đọc bằng data source. Dùng `insecure_value` vì `value` luôn bị đánh dấu sensitive, làm plan ẩn tên bucket. Kiểu `String` vì tên bucket không bí mật; Checkov `CKV2_AWS_34` đòi mã hóa nên được skip có lý do.

**IMDSv2.** Mỗi máy EC2 có dịch vụ metadata ở `169.254.169.254`. IMDSv2 bắt buộc lấy token trước: `PUT /latest/api/token` kèm header `X-aws-ec2-metadata-token-ttl-seconds`, rồi mỗi lần đọc gửi header `X-aws-ec2-metadata-token`. Kẻ tấn công lợi dụng lỗi SSRF (bắt server gửi GET tới địa chỉ do họ chọn) khó lấy được token, vì cần PUT với header riêng. Task 9 sẽ bắt buộc IMDSv2 ở launch template. App đọc metadata một lần lúc khởi động, có hạn chót 2 giây; lỗi thì trả `"unknown"`, để `/health` không bao giờ phụ thuộc metadata.

**Keep-alive và lỗi 502.** ALB giữ kết nối tới app để dùng lại, và đóng kết nối rảnh sau 60 giây. Nếu app đóng kết nối rảnh sớm hơn (mặc định của Node.js là 5 giây), có lúc ALB gửi request đúng lúc app vừa đóng, và khách nhận 502. App đặt `keepAliveTimeout` 65 giây, lâu hơn ALB, nên phía đóng luôn là ALB. `headersTimeout` (66 giây) lớn hơn `keepAliveTimeout`, để giới hạn thời gian nhận header không bao giờ cắt kết nối sớm hơn keep-alive.

**Tắt êm (graceful shutdown).** Khi systemd dừng hoặc khởi động lại service, nó gửi SIGTERM. App gọi `server.close()`: ngừng nhận kết nối mới và đóng kết nối rảnh. Request đang chạy được trả lời xong, kèm `Connection: close` để kết nối đó cũng đóng. Server đóng hẳn thì app thoát. Sau 10 giây mà còn kết nối thì app đóng hết (`closeAllConnections`) và thoát. Từ Task 8 (R7-06) còn một hẹn giờ dự phòng ở `app/src/stop.js`: 15 giây sau SIGTERM mà shutdown vẫn chưa xong thì app đóng hết kết nối lần nữa và thoát, trước hạn 90 giây mà systemd chờ rồi mới giết tiến trình. Kết hợp với deregistration delay 30 giây của ALB (Task 6), máy cũ được rút ra mà không cắt request nào.

## Giải thích code

`app/src/server.js`:

- `startServer(options)` đọc metadata trước, rồi mới tạo server và `listen`. Trả về `{ server, port, metadata, shutdown }`, để test gọi đúng hàm `shutdown` mà `app/server.js` gọi khi có SIGTERM.
- `shutdown()` đặt cờ `closing`, gọi `server.close()` và `server.closeIdleConnections()`, hẹn giờ hạn chót, và trả về cùng một Promise nếu gọi nhiều lần.
- Thử phá cho thấy vì sao cần `Connection: close`: tắt dòng đặt header đó thì kết nối keep-alive của request đang chạy vẫn mở, server không đóng được, và shutdown chỉ xong khi hết hạn chót (`forced: true` sau 5 giây trong test).

`app/src/imds.js`: một `AbortController` cho cả 3 request (PUT token, 2 GET), nên tổng thời gian không quá `timeoutMs`. Mỗi request dùng `agent: false` để không giữ kết nối tới IMDS. Câu trả lời dài quá 1024 byte hoặc rỗng cho ra `"unknown"` (từ Task 8, R7-01; trước đó câu trả lời quá dài cho ra chuỗi rỗng).

`app/test/fake-imds.js`: IMDS giả chỉ trả token cho `PUT /latest/api/token` có header TTL hợp lệ, và trả 401 cho request metadata thiếu token, giống IMDSv2 khi bắt buộc token. App bỏ qua bước token thì test fail.

`app/test/server.test.js`, test shutdown: tạo một kết nối keep-alive rảnh và một request chậm 300 ms (handler bọc handler thật), gọi `shutdown()`, rồi kiểm: kết nối mới bị từ chối (`ECONNREFUSED`), kết nối rảnh bị đóng, request chậm vẫn nhận 200 kèm `Connection: close`, kết nối của nó cũng đóng, `forced` là `false`. Một test khác cho request không bao giờ trả lời: sau hạn chót 300 ms, client nhận `ECONNRESET` và `forced` là `true`.

`modules/release/main.tf`:

- `local.files = sort([for f in fileset(var.source_dir, "**") : f if !startswith(f, "test/")])`. `fileset` trả đường dẫn tương đối với dấu `/` trên mọi hệ điều hành.
- `local.version = substr(sha256(join("\n", [for f in local.files : "${f}:${filesha256(...)}"])), 0, 12)`.
- `data "archive_file"` dùng `excludes` cùng điều kiện với `local.files` (từ Task 8: chính danh sách file bị loại, xem R7-02 ở trên). Test so sánh fixture `app_a` và `app_b` (chỉ khác trong `test/`): cùng version và cùng SHA-256 của zip, nên zip không chứa `test/`.
- `aws_s3_object.app` có `lifecycle { create_before_destroy = true }`: object mới được upload trước khi object cũ bị xóa.

`modules/release/tests/release.tftest.hcl`: mock provider AWS, nhưng provider `archive` chạy thật và ghi zip vào `modules/release/tests/build/`. Run `version_formula` tự tính lại version từ 3 file của fixture, nên đổi công thức là test fail. Run `no_etag_and_no_source_hash` dùng `command = apply` và `mock_resource` đặt `etag = "mock-etag-not-configured"`: nếu module tự đặt `etag`, giá trị đó thắng giá trị mock và assert fail.

`envs/dev/tests/release_wiring.tftest.hcl`: `override_data` thay SSM parameter bằng `insecure_value = "devop2-artifacts-abc123"`, nên test không gọi AWS. Run `dev_release` kiểm bucket, key, và danh sách file có `src/server.js` (chỉ có trong `app/` thật) mà không có `test/`.

**Thử phá** (mỗi lần một chỗ, chạy test, rồi trả lại):

| Sửa tạm | Kết quả |
|---|---|
| `imds.js`: đổi tên header token thành `X-aws-ec2-metadata-token-x` | 4 test fail; IMDS giả trả 401, app báo `"unknown"` |
| `handler.js`: bỏ `Connection: close` khi đang tắt | Test shutdown fail (`keep-alive` khác `close`); bỏ luôn assert đó thì test vẫn fail vì `forced` là `true` sau 5 giây |
| `server.js`: `KEEP_ALIVE_TIMEOUT_MS = 5_000` | Test keep-alive fail (`5000 !== 65000`) |
| `modules/release/main.tf`: `excludes = []` | Run `test_folder_changes_nothing` fail (SHA-256 của zip khác) |
| `envs/dev/main.tf`: module `alb` nhận `vpc_id = "vpc-0wrong000"` (R6-02) | Run `security_groups_use_the_dev_vpc` fail |

**Checkov.** Quét ở gốc repo: `Passed checks: 79, Failed checks: 0, Skipped checks: 18` (trước task là 63, 0, 14). Skip mới duy nhất là `CKV2_AWS_34` trên SSM parameter: gỡ skip thì Checkov báo `FAILED for resource: aws_ssm_parameter.artifacts_bucket_name`. Artifacts bucket thêm 3 skip có sẵn của `modules/secure-bucket`. Lời giao việc cho phép skip `CKV_AWS_186` cho object S3, nhưng gỡ skip rồi quét thì check này không báo trên `aws_s3_object`, nên agent không thêm skip.

**`nullable = false` và R6-01.** QA đề xuất `nullable = false`. Agent thử: biến không có default mà nhận `null` thì Terraform báo `required variable may not be set to null`, nhưng lỗi này không phải "checkable object", nên `expect_failures` trong `terraform test` không bắt được và run luôn fail. Agent dùng `validation { condition = var.deletion_protection != null }`: plan vẫn dừng, và test kiểm được.

## Câu hỏi phỏng vấn

1. **Bạn đặt version cho bản release thế nào, và vì sao không dùng số tăng dần hay timestamp?**
   Gợi ý: hash nội dung các file nguồn. Cùng code cho cùng version ở mọi máy, nên plan không đổi khi code không đổi, và dev với prod chạy đúng cùng bản. Timestamp đổi mỗi lần build nên mọi plan đều thay máy; số tăng dần cần người hoặc CI nhớ tăng và không chứng minh nội dung.

2. **Vì sao app phải giữ kết nối rảnh lâu hơn idle timeout của ALB?**
   Gợi ý: nếu app đóng trước, có khoảnh khắc ALB gửi request trên kết nối app vừa đóng, ALB nhận lỗi TCP và trả 502. App giữ lâu hơn (65 so với 60 giây) thì ALB luôn là phía đóng, ALB biết trước nên không dùng kết nối đó nữa.

3. **Graceful shutdown gồm những bước nào, và nó phối hợp với ALB thế nào khi deploy?**
   Gợi ý: ASG đưa máy vào trạng thái draining, ALB ngừng gửi request mới và chờ deregistration delay; khi máy bị dừng, systemd gửi SIGTERM; app ngừng nhận kết nối, trả xong request đang chạy, đóng kết nối, thoát; có hạn chót để không treo mãi.

4. **IMDSv2 khác IMDSv1 thế nào, chống được loại tấn công nào?**
   Gợi ý: v2 cần token lấy bằng PUT có header TTL, mỗi request gửi kèm token; hop limit 1 (Task 9) làm token không ra khỏi máy. Chống SSRF kiểu bắt server GET `http://169.254.169.254/latest/meta-data/iam/...` để lấy credential của role.

## Bài tự làm

1. Thêm một dòng comment vào `app/src/log.js`, chạy `terraform test` trong `envs/dev` với `-verbose` (hoặc `terraform plan` sau khi apply). Version đổi chưa? Thêm một file vào `app/test/` rồi chạy lại: version có đổi không? Giải thích. Trả lại như cũ.
2. Viết một test mới trong `app/test/server.test.js`: `HEAD /health` trả 200 và body rỗng. Làm theo TDD: chạy trước, xem pass sẵn hay fail, giải thích.
3. Đọc `modules/release/tests/release.tftest.hcl`, run `version_formula`. Nếu bỏ `sort()` trong `local.files`, test có bắt được không? Thử và giải thích (gợi ý: `fileset` trả về set).

## Báo lại cho agent

Dán vào chat (và vào `docs/evidence/task-07.md`), nhớ che account ID:

- Dòng `Plan: ...` và `Apply complete! ...` của bootstrap, giá trị `artifacts_bucket_name`.
- Dòng `Plan: ...`, `Apply complete! ...` của dev, giá trị `app_version` và `artifact_key`, và dòng `No changes.` của lần plan thứ hai.
- Output của `head-object` và danh sách mục trong zip.
- Kết quả 3 lệnh `curl.exe` và các dòng log khi bấm Ctrl+C (Bước 2).
- Dòng `Destroy complete! ...`.
- Link PR có job `checks` xanh.

## Chi phí

Theo `docs/cost-estimate.md`, mục 1 (`ap-southeast-1`, on-demand, tra ngày 2026-12-17): S3 Standard 0.025 USD mỗi GB-tháng; zip vài KB nên phí lưu trữ không đáng kể. Giá request S3 và giá SSM parameter loại Standard chưa có trong `docs/cost-estimate.md` (cần kiểm chứng trên trang giá S3 và Systems Manager). Object mã hóa bằng key `aws/s3`; KMS có 20.000 request miễn phí mỗi tháng, và Bucket Key giảm số request. Khi dev chạy, NAT gateway và ALB tính 0.0992 USD/giờ như Task 6; gỡ dev cuối buổi.
