# Task 06: Application Load Balancer

## Mục tiêu

Sau task này dev có một Application Load Balancer (ALB) công khai tên `devop2-dev-alb`:

- ALB nằm ở 2 public subnet (`ap-southeast-1a`, `ap-southeast-1b`), chỉ dùng SG `devop2-dev-alb` của Task 5.
- Listener HTTP cổng 80 chuyển (forward) mọi request tới target group `devop2-dev-app` (HTTP cổng 3000, health check `/health`).
- Target group còn rỗng: máy chạy app có ở Task 9. Vì vậy gọi ALB lúc này nhận `503`, và đó là kết quả đúng.

Đây là phần "một địa chỉ ổn định chia request cho 2 AZ" của vấn đề 1 trong README. Task 9 và 10 thêm máy và chứng minh khả năng chịu lỗi.

## Agent đã tạo những file nào

| File | Dùng để |
|---|---|
| `modules/alb/main.tf` | `aws_lb.this`, `aws_lb_target_group.app`, `aws_lb_listener.http`, kèm 7 skip Checkov có lý do |
| `modules/alb/variables.tf` | `name_prefix` (tối đa 28 ký tự, chỉ chữ, số, gạch nối, không bắt đầu bằng `internal-`), `vpc_id`, `subnet_ids` (ít nhất 2 subnet khác nhau), `security_group_id`, `app_port` (mặc định 3000), `deletion_protection` (không có default), `deregistration_delay_seconds` (mặc định 30, từ 0 đến 3600) |
| `modules/alb/outputs.tf` | `alb_dns_name`, `alb_arn`, `alb_arn_suffix`, `alb_zone_id`, `target_group_arn`, `target_group_arn_suffix`, `deletion_protection`, và `subnet_ids`, `security_group_ids`, `app_port` (đọc từ resource, để test của root kiểm) |
| `modules/alb/versions.tf`, `README.md` | Phiên bản Terraform và provider; mô tả module |
| `modules/alb/tests/alb.tftest.hcl` | 18 run: 8 run cấu hình đúng và 10 run đầu vào sai phải bị chặn |
| `envs/dev/main.tf`, `variables.tf`, `terraform.tfvars`, `outputs.tf` | Gọi module `alb`; biến `alb_deletion_protection` không default, `false` trong tfvars; output `alb_dns_name` |
| `envs/dev/tests/dev.tftest.hcl` | Run `dev_alb`, `root_passes_inputs_to_alb_module`, `alb_uses_public_subnets_and_alb_security_group`; run `security_groups_use_the_dev_vpc` (sửa R5-02 của QA Task 5) |
| `modules/security/outputs.tf` | Output mới `vpc_id` (R5-02) |
| `docs/adr/0007-checkov-exceptions.md` | 7 dòng mới cho ALB; sửa lý do của `CKV2_AWS_5` (R5-05) |

Khung bằng chứng `docs/evidence/task-06.md` do BA viết.

## Bạn cần làm

### Bước 1. Plan và apply

Điều kiện trước: có file `envs/dev/backend.hcl` chứa `bucket = "<tên state bucket>"` (`docs/runbook.md`, mục "Backend configuration file"), và đã đăng nhập AWS.

```powershell
$env:AWS_PROFILE = "devop2"
aws sts get-caller-identity
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

`Arn` phải kết thúc bằng `user/devop2-admin`. Kết quả có account ID, đừng dán khi chưa che. Phải chạy lại `terraform init` vì root có module mới (`modules/alb`).

Kết quả mong đợi của `plan`:

| State của dev | Dòng `Plan:` mong đợi |
|---|---|
| Rỗng (cuối buổi Task 5 bạn đã gỡ môi trường) | `Plan: 29 to add, 0 to change, 0 to destroy.` |
| Còn 26 resource của Task 3–5 | `Plan: 3 to add, 0 to change, 0 to destroy.` |

29 = 26 resource của Task 3–5 + 3 resource mới: load balancer, target group, listener. Agent đo cả hai số bằng `terraform test -verbose` với mock provider: một run `plan` trên state rỗng ra `29 to add`; một run `apply` có `target = [module.network, module.security]` rồi một run `plan` trên state đó ra `3 to add`. Task này chỉ sửa comment trong `modules/security`, nên plan không có `to change`.

Trong plan, kiểm tra:

- `module.alb.aws_lb.this`: `name = "devop2-dev-alb"`, `load_balancer_type = "application"`, `internal = false`, `drop_invalid_header_fields = true`, `enable_deletion_protection = false`, `subnets` có 2 phần tử, `security_groups` có 1 phần tử.
- `module.alb.aws_lb_target_group.app`: `name = "devop2-dev-app"`, `port = 3000`, `protocol = "HTTP"`, `target_type = "instance"`, `deregistration_delay = "30"`, và khối `health_check` có `path = "/health"`, `matcher = "200"`, `port = "traffic-port"`.
- `module.alb.aws_lb_listener.http`: `port = 80`, `protocol = "HTTP"`, `default_action` có `type = "forward"`.
- `Changes to Outputs` có `alb_dns_name = (known after apply)`.

Đọc xong thì apply đúng file plan. Từ lúc này ALB, 2 địa chỉ IPv4 công khai của nó và NAT gateway của Task 4 tính tiền theo giờ (Bước 4):

```powershell
terraform apply tfplan
terraform output alb_dns_name
```

Tạo ALB mất vài phút. `alb_dns_name` có dạng `devop2-dev-alb-<số>.ap-southeast-1.elb.amazonaws.com` và không chứa account ID.

### Bước 2. Gọi ALB, mong đợi 503

```powershell
$alb = terraform output -raw alb_dns_name
curl.exe -i "http://$alb/"
```

Kết quả mong đợi: mã trạng thái `503`; dòng đầu thường là `HTTP/1.1 503 Service Temporarily Unavailable` và có header `Server: awselb/2.0` (agent chưa chạy thật, cần kiểm chứng khi bạn apply). Target group chưa có máy nào, nên ALB không có chỗ chuyển request và tự trả 503 ([ALB troubleshooting](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html), "HTTP 503"). Đây là bằng chứng listener và ALB chạy đúng.

Nếu `curl.exe` báo `Could not resolve host`, bản ghi DNS chưa lan tới máy bạn. Chờ 1–2 phút rồi chạy lại.

### Bước 3. Kiểm tra trên console

Làm theo `docs/evidence/task-06.md`, mục "Console checks". EC2 console, **Load balancers**, `devop2-dev-alb`:

1. Type Application, Scheme Internet-facing, State Active.
2. **Network mapping**: `ap-southeast-1a` với `devop2-dev-public-ap-southeast-1a`, `ap-southeast-1b` với `devop2-dev-public-ap-southeast-1b`.
3. **Security**: chỉ có SG `devop2-dev-alb`.
4. **Attributes**: Deletion protection Off, Drop invalid header fields On, Idle timeout 60 seconds.
5. **Listeners and rules**: 1 listener HTTP:80, default action Forward to `devop2-dev-app`.

EC2 console, **Target groups**, `devop2-dev-app`: target type Instance, HTTP:3000, health check `/health` với success code 200, deregistration delay 30 seconds, chưa có target nào.

Trang chi tiết có ARN chứa account ID; che đi khi chụp. Muốn đếm địa chỉ IPv4 công khai của ALB: VPC console, **Network interfaces**, lọc Description bắt đầu bằng `ELB app/devop2-dev-alb`; mỗi AZ một interface, mỗi interface một Public IPv4.

### Bước 4. Gỡ môi trường cuối buổi

Khi dev đang chạy, chi phí khoảng 0.0992 USD/giờ (`docs/cost-estimate.md`, mục 1, tra ngày 2026-12-17), chưa tính LCU của ALB và phí dữ liệu của NAT:

| Thành phần | USD/giờ |
|---|---|
| NAT gateway | 0.059 |
| Elastic IP của NAT | 0.005 |
| ALB | 0.0252 |
| 2 địa chỉ IPv4 công khai của ALB (ít nhất 1 mỗi AZ) | 2 × 0.005 = 0.010 |
| **Tổng** | **0.0992** |

Một buổi 8 giờ khoảng 0.79 USD. Security group, target group và listener không tính tiền.

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform destroy
```

Kết quả mong đợi: `Destroy complete! Resources: 29 destroyed.` Deletion protection đang tắt, nên AWS cho xóa ALB. Sau đó kiểm tra: EC2 console **Load balancers** không còn `devop2-dev-alb`; VPC console **NAT gateways** không còn cái nào Available; **Elastic IPs** không còn địa chỉ có tag `Project = devop2`.

### Bước 5. Pull request

Branch `task-06-load-balancer` đã có commit của agent. Push theo thứ tự ở `docs/team.md` mục 4, mở PR có `Closes #<số issue của Task 6>`, job `checks` phải xanh, merge bằng **Create a merge commit**.

## Khái niệm chính

**Một request đi qua ALB thế nào.**

1. Trình duyệt hỏi DNS tên `devop2-dev-alb-....elb.amazonaws.com`. DNS trả về IP công khai của các node ALB, mỗi AZ đang bật có node riêng. Vì vậy ALB cần ít nhất 2 subnet ở 2 AZ, và một AZ hỏng thì DNS chỉ trả IP của AZ còn lại.
2. Trình duyệt mở kết nối TCP 80 tới một node. SG `devop2-dev-alb` cho phép TCP 80 từ Internet (Task 5).
3. **Listener** là tiến trình nghe trên một cổng và giao thức (ở đây HTTP:80). Listener có các rule; rule mặc định (`default_action`) ở đây là `forward` tới target group.
4. **Target group** là danh sách đích (máy EC2) cùng cổng 3000 và một health check. ALB chọn một đích đang healthy, mở kết nối mới tới cổng 3000 (SG app chỉ nhận từ SG ALB) và chuyển request. Với ALB, cross-zone load balancing luôn bật, nên node ở AZ a cũng gửi được tới máy ở AZ b.
5. **Health check**: cứ 10 giây ALB gọi `GET /health` trên từng đích. 2 lần liên tiếp trả 200 thì đích healthy; 2 lần liên tiếp lỗi (hoặc quá 5 giây không trả lời) thì unhealthy và không nhận request nữa. Ở Task 9, ASG dùng kết quả này (`health_check_type = "ELB"`) để thay máy hỏng.

   Lúc làm Task 6, module để mặc định của provider (30 giây, timeout 6 giây, 3 lần healthy, 3 lần unhealthy), nghĩa là khoảng 90 giây mới đổi trạng thái. Task 9 đặt rõ 4 giá trị trên qua biến `health_check_interval_seconds`, `health_check_timeout_seconds`, `healthy_threshold`, `unhealthy_threshold`, để máy mới nhận request sau khoảng 20 giây và deploy ở Task 10 nhanh hơn. Tài liệu AWS ghi mặc định của API khác mặc định của provider (timeout 5 giây, 5 lần healthy, 2 lần unhealthy, [Health checks for ALB target groups](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html)); vì giờ code đặt rõ cả 4 giá trị, chỗ khác nhau này không còn ảnh hưởng (QA Task 6, R6-04).

**Vì sao target group rỗng thì ALB trả 503.** ALB vẫn nhận kết nối và chạy listener, nhưng không có đích nào để forward. ALB tự trả `503 Service Temporarily Unavailable`, request không đi xa hơn ALB. Nếu đích có nhưng tất cả đều unhealthy, ALB vẫn thử gửi tới mọi đích (fail open), nên lỗi lúc đó thường là 502 hoặc 504 chứ không phải 503.

**Deregistration delay.** Khi một máy rời target group (scale in, instance refresh ở Task 10), ALB ngừng gửi request mới tới máy đó nhưng giữ các request đang chạy trong một khoảng thời gian (trạng thái `draining`), rồi mới cắt. Mặc định là 300 giây, nghĩa là mỗi máy cũ bị giữ 5 phút trong lúc deploy. App trả lời trong vài mili giây, nên 30 giây là đủ, và deploy nhanh hơn nhiều.

**Idle timeout.** ALB giữ kết nối tới trình duyệt và tới máy app mở để dùng lại. Kết nối không có dữ liệu quá 60 giây (mặc định) thì ALB đóng. Nếu app đóng kết nối rảnh sớm hơn ALB, có lúc ALB vừa gửi request trên một kết nối mà app vừa đóng, và khách nhận 502. Vì vậy app ở Task 7 giữ kết nối rảnh 65 giây, lâu hơn idle timeout 60 giây của ALB, để ALB luôn là bên đóng kết nối rảnh trước (`KEEP_ALIVE_TIMEOUT_MS` trong `app/src/server.js`).

**Drop invalid header fields.** Tên header HTTP hợp lệ chỉ có chữ, số và gạch nối. Bật `drop_invalid_header_fields` thì ALB bỏ header sai dạng thay vì chuyển cho app, giảm rủi ro tấn công kiểu HTTP request smuggling. Mặc định của provider là `false`, nên phải ghi rõ trong code.

**Deletion protection.** Bật thì API của AWS từ chối xóa ALB, kể cả khi `terraform destroy` yêu cầu. Prod bật để tránh xóa nhầm (Task 11); dev tắt để gỡ môi trường cuối mỗi buổi. Biến không có default, nên môi trường nào cũng phải tự chọn; quên đặt thì `terraform plan` báo thiếu biến.

**Checkov.** Agent chạy Checkov trong `modules/alb` khi chưa có skip: `Passed checks: 5, Failed checks: 6`. Quét ở gốc repo còn báo thêm `CKV_AWS_150` cho `module.alb.aws_lb.this` (lần quét này có giá trị từ `envs/dev`). Không check nào sửa được bằng code mà vẫn hợp phạm vi task, nên mỗi check có skip với lý do trong resource và một dòng trong ADR 0007:

| Check | Resource | Lý do |
|---|---|---|
| `CKV_AWS_2`, `CKV_AWS_103` | listener | HTTP thường đến Task 17 (chưa có domain và chứng chỉ ACM) |
| `CKV2_AWS_20` | load balancer | Chuyển HTTP sang HTTPS cần listener HTTPS, đến Task 17 |
| `CKV_AWS_91` | load balancer | Access log cần bucket thứ hai và tăng theo request; bù bằng metric CloudWatch và alarm Task 12 |
| `CKV2_AWS_28` | load balancer | WAF có phí hằng tháng (khoảng 5 USD cho web ACL cộng 1 USD mỗi rule tới 2027-01-31, sau đó 0.01 USD/giờ mỗi resource; trang giá WAF, tra ngày 2026-12-22) |
| `CKV_AWS_150` | load balancer | dev tắt deletion protection có chủ đích; prod bật |
| `CKV_AWS_378` | target group | TLS dừng ở ALB; chặng ALB tới máy nằm trong VPC, SG app chỉ nhận từ SG ALB |

Các check pass mà không cần skip: `CKV_AWS_131` (drop header), `CKV_AWS_328` (desync mitigation mặc định `defensive`), `CKV_AWS_261` (target group có health check), `CKV2_AWS_74`, `CKV2_AWS_76`.

`CKV2_AWS_5` của SG ALB: agent đã thử gỡ skip, vì giờ ALB dùng SG này. Checkov ở gốc repo vẫn báo `module.security.aws_security_group.alb` chưa gắn: ID của SG đi qua output của module `security` rồi vào biến của module `alb`, và Checkov không lần theo đường đó. Skip được giữ, lý do đổi thành "Checkov báo nhầm vì đánh giá module riêng lẻ". Đây là một trong các trường hợp PO cho phép skip Checkov, với điều kiện skip có lý do ngay trong resource và một dòng trong ADR 0007. Test của root (`alb_uses_public_subnets_and_alb_security_group`) chứng minh ALB nhận đúng SG.

## Giải thích code

`modules/alb/main.tf`:

- `aws_lb.this` đặt `internal = false` và `load_balancer_type = "application"` dù đó là mặc định, để người đọc và test thấy rõ ý định.
- `subnets = var.subnet_ids` nhận list ID public subnet; provider lưu dạng set (không thứ tự), nên test so sánh bằng `toset(...)`.
- `aws_lb_target_group.app` có `health_check` với `port = "traffic-port"`: health check dùng cùng cổng với traffic (3000). Từ Task 9, interval (10 giây), timeout (5 giây) và 2 ngưỡng (2 và 2) lấy từ biến có validation theo giới hạn của provider: interval 5–300, timeout 2–120 và nhỏ hơn interval, ngưỡng 2–10.
- `aws_lb_listener.http` có `load_balancer_arn = aws_lb.this.arn` và một `default_action` kiểu `forward`. Provider kiểm tra hai giá trị này phải là ARN thật.
- Mỗi skip Checkov là một dòng `# checkov:skip=<ID>: <lý do>` đầu resource.

`modules/alb/variables.tf`:

- `name_prefix`: AWS cho tên ALB và target group tối đa 32 ký tự, chỉ chữ, số, gạch nối, không bắt đầu hay kết thúc bằng gạch nối, và tên ALB không được bắt đầu bằng `internal-` ([API CreateLoadBalancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/APIReference/API_CreateLoadBalancer.html)). Hậu tố `-alb`, `-app` thêm 4 ký tự, nên tiền tố tối đa 28.
- `subnet_ids`: `length(distinct(...)) >= 2`, vì ALB cần ít nhất 2 AZ; `distinct` chặn trường hợp truyền cùng một subnet 2 lần.
- `deregistration_delay_seconds`: số nguyên 0–3600, theo giới hạn trong tài liệu provider.

`modules/alb/outputs.tf`: `deletion_protection`, `subnet_ids`, `security_group_ids`, `app_port` đọc từ resource chứ không từ biến. Test của root chỉ đọc được output của module con, nên các output này cho test ở `envs/dev` thấy giá trị ALB thật sự nhận (giống `app_port` của module `security`).

`modules/alb/tests/alb.tftest.hcl`:

- Mock provider sinh chuỗi ngẫu nhiên cho `arn`, nhưng listener đòi ARN đúng dạng, nên khối `mock_resource` đặt ARN mẫu cho `aws_lb` và `aws_lb_target_group`. Account `123456789012` là số mẫu trong tài liệu AWS, không phải account thật.
- Run kiểm listener dùng `command = apply`, để ARN có giá trị và test so được `target_group_arn` với ARN của target group.
- Có 2 run `deletion_protection_on` và `deletion_protection_off`, vì chỉ một run thì không phân biệt được "theo biến" với "viết cứng".

`envs/dev/tests/dev.tftest.hcl`:

- `dev_alb`: tfvars đặt `false`, và `module.alb.deletion_protection` (đọc từ ALB) cũng `false`; cổng của target group bằng cổng của rule SG.
- `root_passes_inputs_to_alb_module`: đặt `alb_deletion_protection = true` và `app_port = 8080`, đòi module nhận đúng, để bắt trường hợp `main.tf` viết cứng giá trị.
- `alb_uses_public_subnets_and_alb_security_group` (`command = apply`): subnet của ALB đúng bằng public subnet của module `network`, SG đúng bằng `alb_sg_id`.
- File QA `security_wiring.tftest.hcl` chạy `command = apply`, nên cũng được thêm mock ARN; assert giữ nguyên.

**Thử phá** (mỗi lần một chỗ, chạy test, rồi trả lại):

| Sửa tạm | Kết quả |
|---|---|
| `drop_invalid_header_fields = false` và `enable_deletion_protection = false` viết cứng | Run `load_balancer` fail (actual `false`, expected `true`); run `deletion_protection_on` fail |
| Health check `path = "/"` và listener đổi sang `fixed-response` 503 | Run `target_group` fail (`path is "/"`); run `listener_forwards_to_the_target_group` fail (`type is "fixed-response"`, `target_group_arn is null`) |
| `envs/dev/main.tf`: ALB nhận `private_subnet_ids` và `deletion_protection = false` viết cứng | Run `alb_uses_public_subnets_and_alb_security_group` fail (2 ID subnet khác nhau); run `root_passes_inputs_to_alb_module` fail (actual `false`, expected `true`) |
| `envs/dev/main.tf`: module `security` nhận `vpc_id = "vpc-0wrong000"` (R5-02) | Run `security_groups_use_the_dev_vpc` fail (actual `"vpc-0wrong000"`, expected ID của VPC mock) |

## Câu hỏi phỏng vấn

1. **ALB trả 503, 502 và 504 khác nhau thế nào?**
   Gợi ý: 503 khi target group không có đích đăng ký (hoặc rule không có đích). 502 khi đích trả lời sai hoặc đóng kết nối bất ngờ, ví dụ app đóng kết nối rảnh trước idle timeout của ALB. 504 khi đích không trả lời kịp trong idle timeout.

2. **Vì sao máy app ở private subnet mà ALB vẫn gửi request tới được, còn Internet thì không?**
   Gợi ý: ALB nằm trong cùng VPC, mở kết nối mới tới IP riêng của máy; route nội bộ VPC (`local`) cho phép. Máy không có IP công khai, và SG app chỉ nhận cổng 3000 từ SG ALB. Internet chỉ tới được node ALB.

3. **Deregistration delay là gì? Đặt quá ngắn hoặc quá dài thì sao?**
   Gợi ý: thời gian ALB giữ request đang chạy trên đích đang rời nhóm. Quá ngắn: request dài bị cắt giữa chừng. Quá dài: deploy và scale in chậm, máy cũ tốn tiền thêm. Chọn theo thời gian request dài nhất của app.

4. **Vì sao prod bật deletion protection còn dev thì không? Muốn gỡ prod thì làm gì?**
   Gợi ý: chống xóa nhầm môi trường có khách. Gỡ prod phải đổi tfvars sang `false`, apply, rồi mới destroy (runbook, mục "Tear down prod", Task 11).

## Bài tự làm

1. Trong `envs/dev/terraform.tfvars`, tạm xóa dòng `alb_deletion_protection`, chạy `terraform test` trong `envs/dev`. Đọc lỗi thiếu biến. Trả lại dòng đó.
2. Viết thêm một run trong `modules/alb/tests/alb.tftest.hcl` kiểm `name_prefix = "devop2-dev-"` (kết thúc bằng gạch nối) bị chặn. Làm theo TDD: chạy trước để xem run có pass sẵn không, giải thích vì sao.
3. Sau khi apply (trước khi gỡ): chạy `nslookup <alb_dns_name>` vài lần. Có bao nhiêu IP? So với số AZ và với số Network interface ở Bước 3.

## Báo lại cho agent

Dán vào chat (và vào `docs/evidence/task-06.md`), nhớ che account ID:

- Dòng `Plan: ...`, `Apply complete! ...` và giá trị `alb_dns_name`.
- Dòng trạng thái và header của `curl.exe -i` (Bước 2).
- Ảnh hoặc ghi chú của Bước 3.
- Dòng `Destroy complete! ...`.
- Link PR có job `checks` xanh.
