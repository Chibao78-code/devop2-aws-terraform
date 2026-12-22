# Task 10: Scaling, tự phục hồi, deploy không downtime

## Mục tiêu

Sau task này Auto Scaling Group `devop2-dev-app` của Task 9 có thêm:

- Một **target tracking scaling policy** `devop2-dev-app-requests-per-target` theo metric `ALBRequestCountPerTarget`: khi số request mỗi máy mỗi phút vượt 60 (dev), nhóm thêm máy, tối đa 4; khi tải giảm, nhóm bớt máy, về tối thiểu 2.
- Một khối **instance refresh** kiểu `Rolling` với `min_healthy_percentage = 100` và `max_healthy_percentage = 200`: mỗi lần có bản app mới, nhóm bật máy mới trước, chờ máy mới sẵn sàng, rồi mới tắt máy cũ.
- **Default instance warmup** 240 giây, dùng chung cho scaling và instance refresh.
- `scripts/loadtest.js` cho k6, với 2 profile: `scale` (tăng tải đủ để scale out, rồi giảm) và `deploy` (tải đều trong lúc deploy, fail nếu có 1 request lỗi).
- Mục "Incident drills (Task 10)" trong `docs/runbook.md`: 3 diễn tập và mẫu postmortem.

Task này giải quyết vấn đề 1 (một máy hỏng thì ASG tự thay), vấn đề 2 (tải tăng đột ngột thì ASG tự thêm máy) và vấn đề 3 (deploy không downtime) trong `README.md`.

Phần sửa từ QA Task 9 cũng nằm trên branch này:

- R9-01: output `private_subnet_ids` (network), `app_sg_id` (security) và `instance_profile_name` (app-iam) có `depends_on`, nên ASG chỉ bật máy khi private subnet đã có route ra NAT và tới S3 endpoint, SG app đã có rule, role đã có policy.
- R9-02: `min_size` (module compute) và `asg_min_size` (root) phải ít nhất 2.
- R9-05: learning note Task 9 sửa câu về việc provider chờ máy.

## Agent đã tạo những file nào

| File | Dùng để |
|---|---|
| `modules/network/outputs.tf`, `modules/security/outputs.tf`, `modules/app-iam/outputs.tf` (và README) | `depends_on` trong output (R9-01) |
| `modules/compute/main.tf` | `default_instance_warmup`, khối `instance_refresh`, 2 precondition, `aws_autoscaling_policy.this` |
| `modules/compute/variables.tf` | `min_size >= 2`; biến mới `alb_arn_suffix`, `target_group_arn_suffix`, `requests_per_target`, `instance_warmup_seconds` (mặc định 240), đều có validation |
| `modules/compute/outputs.tf` | `requests_per_target`, `scaling_resource_label`, `scaling_policy_name`, đọc từ policy |
| `modules/compute/README.md` | Bảng resource, mục "Scaling and deploys", input, output, test |
| `modules/compute/tests/compute.tftest.hcl` | 46 run (thêm 14 run cho Task 10 và 1 run `rejects_min_size_of_1`) |
| `modules/compute/tests/compute_edge_cases.tftest.hcl` (file QA) | Thêm 3 biến mới vào khối `variables`, vì chúng là input bắt buộc |
| `envs/dev/variables.tf`, `terraform.tfvars`, `main.tf` | Biến `requests_per_target` không có default, dev đặt 60; validation `asg_min_size >= 2`; truyền 2 ARN suffix từ `module.alb` |
| `envs/dev/tests/compute_wiring.tftest.hcl` | Kiểm target 60, tên policy, resource label lấy từ module alb, root truyền `requests_per_target`; run `rejects_asg_min_size_of_1` |
| `envs/dev/tests/security_wiring.tftest.hcl` (file QA) | Mock thêm `arn_suffix` cho ALB và target group, vì module compute giờ kiểm dạng của suffix |
| `scripts/loadtest.js` | Script k6 |
| `docs/runbook.md` | Mục "Incident drills (Task 10)" |
| `docs/learning/task-09.md` | Sửa câu ở bước 1 (R9-05) |

Kết quả test: `modules/compute` ra `Success! 60 passed, 0 failed.` (46 run của dev, 14 run của QA); `envs/dev` ra `Success! 18 passed, 0 failed.`

## Bạn cần làm

Điều kiện trước: như Task 9 (đăng nhập AWS, `bootstrap/` có artifacts bucket và SSM parameter, có `envs/dev/backend.hcl`, `git status app` không in gì). Đã cài Session Manager plugin (Task 9). Cần khoảng 2 giờ cho cả buổi.

### Bước 1. Plan và apply

```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
git status app
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

| State của dev | Dòng `Plan:` mong đợi |
|---|---|
| Rỗng (cuối buổi trước bạn đã gỡ môi trường) | `Plan: 39 to add, 0 to change, 0 to destroy.` |
| Còn 38 resource của Task 9 | `Plan: 1 to add, 1 to change, 0 to destroy.` |

Cách agent ra số này: Task 9 đo được 38 resource từ state rỗng. Task 10 thêm đúng 1 resource (`module.compute.aws_autoscaling_policy.this`, không có `count` hay `for_each`), nên ra 39. Với state Task 9, ASG đổi tại chỗ (`default_instance_warmup` và khối `instance_refresh` mới), launch template không đổi vì code app không đổi (version vẫn `1e359c14033f`). Các `depends_on` trong output không đổi resource nào. Agent chạy plan với mock provider từ state rỗng và plan chạy được, nhưng output quá dài nên agent không đọc được dòng `Plan:`. Vì vậy hai số trên là suy ra, chưa đo. Thấy số khác thì dừng và gửi plan cho team.

Trong plan, kiểm tra:

- `module.compute.aws_autoscaling_policy.this`: `name = "devop2-dev-app-requests-per-target"`, `policy_type = "TargetTrackingScaling"`, `predefined_metric_type = "ALBRequestCountPerTarget"`, `resource_label = (known after apply)` nếu state rỗng (ARN suffix chỉ có sau khi tạo ALB), `target_value = 60`, `disable_scale_in = false`.
- `module.compute.aws_autoscaling_group.this`: `default_instance_warmup = 240`, khối `instance_refresh` có `strategy = "Rolling"`, `min_healthy_percentage = 100`, `max_healthy_percentage = 200`, `instance_warmup = "240"`, `skip_matching = false`.

```powershell
terraform apply tfplan
$dns = terraform output -raw alb_dns_name
$asg = terraform output -raw asg_name
```

Sau đó chờ 2 target `healthy` như bước 2 của Task 9. Thêm một lệnh kiểm tra policy:

```powershell
aws autoscaling describe-policies --auto-scaling-group-name $asg --query "ScalingPolicies[].[PolicyName,PolicyType,TargetTrackingConfiguration.TargetValue]" --output table
```

Mong đợi: một dòng `devop2-dev-app-requests-per-target`, `TargetTrackingScaling`, `60.0`.

### Bước 2. Cài k6

Theo [tài liệu cài k6](https://grafana.com/docs/k6/latest/set-up/install-k6/) (tra ngày 2026-12-22), gói winget do cộng đồng tạo nằm ở `manifests/k/k6/k6` trong kho `winget-pkgs`:

```powershell
winget install k6 --source winget
```

Mở cửa sổ PowerShell mới rồi chạy `k6 version`. Mong đợi: một dòng `k6 v1.x.x ...` (số version cụ thể chưa kiểm chứng). Agent không được cài phần mềm vào máy, nên bước này bạn tự làm.

### Bước 3. Ba diễn tập

Làm theo `docs/runbook.md`, mục "Incident drills (Task 10)":

1. **Trước khi diễn tập:** kiểm tra quota vCPU `L-1216C47A` đủ cho 8 máy t3.micro (instance refresh có thể chạy 200% của 4 máy).
2. **Diễn tập 1, máy hỏng:** vòng `curl.exe` mỗi giây ghi log, rồi bạn chạy `aws autoscaling terminate-instance-in-auto-scaling-group --instance-id <id> --no-should-decrement-desired-capacity`. Mong đợi: site vẫn trả `200`, ASG bật máy thay, target group về 2 target `healthy` sau khoảng 5 phút. Ghi số request lỗi (mong đợi 0 hoặc rất ít).
3. **Diễn tập 2, scale:** `k6 run -e BASE_URL=http://$dns -e PROFILE=scale scripts/loadtest.js`. Mong đợi: desired capacity lên trên 2 (thường tới 4) trong lúc chạy, rồi về 2 sau khi k6 dừng; activity history của ASG có cả hai chiều.
4. **Diễn tập 3, deploy dưới tải:** sửa `description` trong `app/package.json`, `terraform plan -out=tfplan` (mong đợi `Plan: 1 to add, 2 to change, 1 to destroy.`, suy ra, chưa đo), chạy `k6 run -e BASE_URL=http://$dns -e PROFILE=deploy -e DURATION=20m scripts/loadtest.js`, rồi `terraform apply tfplan`. Theo dõi `aws autoscaling describe-instance-refreshes --auto-scaling-group-name $asg` tới khi `Successful`. Mong đợi: k6 báo `http_req_failed` `0.00%`, exit code 0, mọi máy trả `version` mới. Xong thì `git restore app/package.json`.

### Bước 4. Ghi postmortem

Dùng mẫu postmortem ở cuối mục runbook, viết cho diễn tập 1 vào `docs/evidence/task-10.md`: timeline theo UTC, tác động (thời gian, số request lỗi), nguyên nhân (lỗi được cố ý tạo), cách phát hiện, việc tiếp theo có người làm và hạn.

### Bước 5. Gỡ môi trường cuối buổi

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform destroy
aws ec2 describe-instances --filters "Name=tag:Project,Values=devop2" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query "Reservations[].Instances[].InstanceId" --output text
```

Mong đợi: `Destroy complete! Resources: 39 destroyed.` (suy ra); lệnh `describe-instances` không in gì.

**Chi phí** (`docs/cost-estimate.md` mục 1, tra ngày 2026-12-17): dev với 2 máy khoảng 0.128 USD/giờ (Task 9); mỗi máy thêm khoảng 0.014 USD/giờ (máy và ổ 8 GB); với 4 máy khoảng 0.156 USD/giờ. Instance refresh chạy tới 200% trong vài phút. Buổi diễn tập 2 giờ khoảng 0.3 USD, chưa tính LCU của ALB do k6 tạo (xem Cost Explorer hôm sau).

## Khái niệm chính

**Target tracking.** Bạn chọn một metric và một giá trị đích; AWS tự tạo 2 CloudWatch alarm (một cho scale out, một cho scale in) và tự đổi desired capacity để metric quanh giá trị đích, giống bộ điều nhiệt. Ở đây metric là `ALBRequestCountPerTarget`: số request ALB gửi tới target group trong một phút chia cho số target. Với metric dạng lưu lượng, giá trị đích là lưu lượng trung bình của một máy trong một phút ([tài liệu AWS](https://docs.aws.amazon.com/autoscaling/ec2/userguide/as-scaling-target-tracking.html)). Ví dụ: 300 request/phút, đích 60, thì AWS muốn khoảng 5 máy và dừng ở `max_size` 4. AWS scale out nhanh và scale in từ từ, để tránh bớt máy rồi lại phải thêm ngay. Đừng sửa hay xóa 2 alarm đó bằng tay; AWS quản lý chúng.

`resource_label` cho AWS biết đếm request của ALB nào và target group nào: phần cuối của ARN ALB (`app/<tên>/<id>`) nối với phần cuối của ARN target group (`targetgroup/<tên>/<id>`) bằng dấu `/`. Module alb (Task 6) có sẵn hai output `alb_arn_suffix` và `target_group_arn_suffix`. Validation của module compute từ chối ARN đầy đủ, lỗi hay gặp nhất.

**Warmup và grace period.** Hai khái niệm khác nhau:

- `health_check_grace_period` (300 giây): trong thời gian này sau khi máy bật, ASG chưa thay máy vì health check fail. Nó bảo vệ máy đang khởi động khỏi bị giết.
- `default_instance_warmup` (240 giây): tính từ lúc máy `InService`. Trong thời gian này metric của máy chưa được tính vào scaling, và instance refresh chưa coi máy là "sẵn sàng" để chuyển sang thay máy tiếp theo. AWS khuyên đặt giá trị này cho mọi nhóm có target tracking ([tài liệu AWS](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-default-instance-warmup.html)). Không đặt thì instance refresh dùng grace period, còn scaling dùng cooldown: mỗi tính năng một con số.

240 giây là giả định: đủ cho `dnf` cài Node.js, tải zip, chạy app và 2 lần health check pass (2 × 10 giây). Diễn tập 3 đo thời gian thật; nếu máy mới còn `initial` lúc máy cũ bắt đầu `draining` thì phải tăng con số này.

**Instance refresh 100% / 200%.** Instance refresh thay toàn bộ máy của nhóm bằng máy theo launch template mới.

- `min_healthy_percentage = 100`: lúc nào cũng phải còn 100% desired capacity khỏe, nên AWS bật máy mới trước khi tắt máy cũ.
- `max_healthy_percentage = 200`: nhóm được tạm lớn tới 200%, nên với 2 máy AWS bật 2 máy mới cùng lúc (4 máy), chờ warmup, rồi tắt 2 máy cũ.
- Hiệu của hai số không được quá 100 ([tài liệu AWS](https://docs.aws.amazon.com/autoscaling/ec2/userguide/instance-refresh-overview.html)). Precondition trong module kiểm điều này, và kiểm `max_size >= 2 × min_size` để còn chỗ cho 200%.
- Cái gì kích hoạt refresh: provider tự bắt đầu refresh khi `launch_template` của ASG đổi. Bản app mới cho artifact key mới, nên user data mới, nên launch template có version mới, nên `launch_template.version` của ASG đổi. Không cần `triggers`. Với `version = "$Latest"`, provider không bắt đầu refresh ([tài liệu provider v6.75.0](https://registry.terraform.io/providers/hashicorp/aws/6.75.0/docs/resources/autoscaling_group)).
- Terraform không chờ refresh xong: `apply` kết thúc trong vài giây, còn refresh chạy tiếp vài phút trên AWS.
- `skip_matching` để `false`: skip matching chỉ so launch template và loại máy, không thấy code mà user data tải về.

**Connection draining (deregistration delay).** Khi ASG tắt một máy, nó gỡ máy khỏi target group trước. ALB ngừng gửi request mới tới máy đó, nhưng để các request đang chạy chạy tiếp trong deregistration delay (30 giây, Task 6), rồi ASG mới tắt máy ([tài liệu AWS, vòng đời máy](https://docs.aws.amazon.com/autoscaling/ec2/userguide/ec2-auto-scaling-lifecycle.html)). Khi máy tắt, systemd gửi SIGTERM; app (Task 7) ngừng nhận kết nối mới, đóng kết nối rảnh, trả xong request đang chạy rồi thoát.

**Keep-alive 65 giây so với 60 giây.** ALB giữ kết nối rảnh tới máy tối đa 60 giây (idle timeout) để dùng lại. Nếu app đóng kết nối rảnh sớm hơn, có lúc ALB gửi request vào đúng kết nối app vừa đóng, và người dùng nhận HTTP 502. App giữ kết nối rảnh 65 giây, lâu hơn ALB, nên luôn là ALB đóng trước. Ba thứ cùng nhau cho 0% request lỗi khi deploy: bật máy mới trước (100%), gỡ máy cũ khỏi ALB và chờ draining, app tắt êm và không đóng kết nối trước ALB.

**Đọc summary của k6.** Cuối mỗi lần chạy, k6 in mục `THRESHOLDS` (dấu tích hoặc dấu chéo cho từng ngưỡng) và `TOTAL RESULTS`: `http_reqs` (tổng request và request/giây), `http_req_failed` (tỉ lệ lỗi; k6 coi status ngoài 200–399 là lỗi), `http_req_duration` (thời gian trả lời: avg, p(90), p(95)), `checks` (tỉ lệ check pass). Ngưỡng nào fail thì k6 thoát với mã khác 0 ([tài liệu k6](https://grafana.com/docs/k6/latest/using-k6/thresholds/)). Profile `deploy` có ngưỡng `http_req_failed: ['rate==0']`, nên exit code chính là kết quả diễn tập 3.

**Executor arrival-rate.** Profile `scale` dùng `ramping-arrival-rate`, profile `deploy` dùng `constant-arrival-rate`. Cả hai là "open model": k6 bắt đầu request theo nhịp cố định, không chờ server trả lời. Khi server chậm, k6 không tự giảm tải, nên đo được đúng tải thật như khi khách hàng đổ vào.

## Giải thích code

`modules/compute/main.tf`:

- `locals`: `refresh_min_healthy_percentage = 100`, `refresh_max_healthy_percentage = 200`, `scaling_resource_label = "${var.alb_arn_suffix}/${var.target_group_arn_suffix}"`.
- `aws_autoscaling_group.this`: thêm `default_instance_warmup`, khối `instance_refresh { strategy = "Rolling", preferences { ... } }`. `instance_warmup` trong `preferences` là chuỗi trong schema của provider (kiểu "nullable int"), nên code dùng `tostring()`. Khối `lifecycle` có 2 precondition: các phần trăm hợp lệ, và `max_size >= ceil(min_size × 200 / 100)`.
- `aws_autoscaling_policy.this`: `target_tracking_configuration` với `predefined_metric_specification` và `target_value`. Không đặt `estimated_instance_warmup`, để warmup của nhóm áp dụng. `disable_scale_in = false` ghi rõ, vì không ghi thì giá trị trong plan là `null`.

R9-01, ví dụ `modules/network/outputs.tf`:

```hcl
output "private_subnet_ids" {
  value = [for az in var.azs : aws_subnet.private[az].id]

  depends_on = [
    aws_route_table_association.private,
    aws_route.private,
    aws_vpc_endpoint.s3,
  ]
}
```

ID của subnet có ngay khi subnet được tạo, trước route. Không có `depends_on`, Terraform có thể tạo ASG song song với route, và máy đầu tiên khởi động khi chưa ra được Internet hay S3, script lỗi, ASG phải thay máy. `depends_on` trên output làm mọi nơi dùng output đó chờ. Không đặt `depends_on` cho cả `module "compute"`, vì khi đó các data source bên trong module (AMI, Region) bị dời tới lúc apply và plan có nhiều `(known after apply)` hơn.

Test trong `modules/compute/tests/compute.tftest.hcl`:

- `scaling_policy_tracks_requests_per_target`, `scaling_follows_the_inputs`: loại policy, metric, `resource_label`, `target_value`, scale in bật, không có warmup riêng.
- `instance_refresh_launches_before_terminating`, `warmup_follows_the_input`: `Rolling`, 100/200, hiệu không quá 100, `skip_matching` không phải `true`, không có `triggers`, warmup 240 trên refresh và trên nhóm.
- `new_artifact_key_changes_the_user_data`: so script của run này với output của run `user_data_installs_downloads_and_starts_the_app` (cú pháp `run.<tên run>.<output>`). Key khác thì script khác, nên AWS tạo version launch template mới.
- `rejects_max_size_without_room_for_the_refresh` (`min_size = 2`, `max_size = 3`): `expect_failures = [aws_autoscaling_group.this]`, tức precondition phải fail.
- Các run `rejects_*`: target 0 hay 60.5, ARN đầy đủ thay cho suffix, hai suffix đổi chỗ, warmup 29 hay 901 giây.

**Thử phá** (rồi trả lại như cũ):

| Sửa tạm | Kết quả |
|---|---|
| `modules/compute/main.tf`: `refresh_min_healthy_percentage = 90` (giữ 200) | Precondition chặn ngay run đầu: `0 passed, 1 failed, 45 skipped` |
| `modules/compute/main.tf`: `refresh_max_healthy_percentage = 150` và `resource_label` đảo thứ tự hai suffix | `34 passed, 4 failed, 8 skipped`: fail ở `scaling_policy_tracks_requests_per_target`, `scaling_follows_the_inputs`, `instance_refresh_launches_before_terminating`, `rejects_max_size_without_room_for_the_refresh` |
| `envs/dev/main.tf`: `requests_per_target = 60` ghi cứng và `alb_arn_suffix` ghi cứng một ALB khác | `compute_wiring.tftest.hcl`: `2 passed, 2 failed` (`compute_uses_private_subnets_app_sg_and_target_group`, `root_passes_inputs_to_compute_module`) |

Một giới hạn: nếu ai đó ghi cứng `alb_arn_suffix` đúng bằng giá trị mock (`app/devop2-dev-alb/0123456789abcdef`), test root không phân biệt được. Test chỉ chứng minh root truyền giá trị lấy từ module alb trong mock.

**Checkov.** Không có skip mới. `checkov --config-file .checkov.yaml` ở gốc repo: `Passed checks: 101, Failed checks: 0, Skipped checks: 18`, giống Task 9; Checkov 3.4.15 không có check nào báo cho `aws_autoscaling_policy` hay khối `instance_refresh`.

`scripts/loadtest.js`:

- `BASE_URL` bắt buộc, đọc từ `__ENV` (truyền bằng `-e`); thiếu hoặc sai dạng thì script dừng ngay với hướng dẫn.
- `PROFILE` chọn `scale` hoặc `deploy`; `RATE`, `HOLD`, `DURATION` đổi được bằng `-e`.
- Mỗi request kiểm 2 điều: status 200 và body JSON có `version`.
- Script không chạy trong `check.ps1`, và agent chưa chạy nó lần nào (cần AWS). Lỗi cú pháp của ngưỡng `rate==0` (nếu có) sẽ hiện ngay khi bạn chạy lần đầu, trước khi gửi request.

## Câu hỏi phỏng vấn

1. **Vì sao scale theo `ALBRequestCountPerTarget` mà không theo CPU?**
   Gợi ý: app nhỏ, ít tốn CPU; tải thật của web là số request. Request per target tăng ngay khi khách đổ vào, còn CPU có thể vẫn thấp tới lúc đã chậm. Metric này còn tự chia theo số máy, nên thêm máy là metric giảm, đúng kiểu target tracking cần. CPU hợp với việc nặng tính toán.

2. **Instance refresh với min 100% và max 200% khác gì min 90% và max 100% (mặc định)?**
   Gợi ý: 90/100 là "tắt rồi bật": AWS tắt 10% máy trước, rồi bật máy thay; với nhóm 2 máy, có lúc chỉ còn 1 máy phục vụ. 100/200 là "bật rồi tắt": luôn đủ máy khỏe, đổi lại tạm chạy gấp đôi số máy (tốn tiền hơn vài phút và cần quota vCPU). Hiệu hai số tối đa 100.

3. **Deploy không downtime cần những gì ngoài instance refresh?**
   Gợi ý: health check thật (`/health`) và `health_check_type = "ELB"`; warmup đủ dài để máy mới thật sự trả lời được trước khi máy cũ bị tắt; deregistration delay để request đang chạy kịp xong; app tắt êm khi nhận SIGTERM; keep-alive của app dài hơn idle timeout của ALB để không có 502. Đo bằng load test có ngưỡng 0% lỗi.

## Bài tự làm

1. Trong `modules/compute/main.tf`, tạm đổi `refresh_max_healthy_percentage = 100` và chạy `terraform test` trong `modules/compute`. Run nào fail? Với 100/100, AWS thay máy thế nào (gợi ý: đọc mục "Minimum healthy percentage" của trang instance refresh)? Trả lại như cũ.
2. Sau diễn tập 2, mở CloudWatch console, mục **Alarms**, tìm 2 alarm có tên bắt đầu bằng `TargetTracking-devop2-dev-app` (tiền tố này cần kiểm chứng; nếu không thấy, lấy tên từ lệnh `describe-policies` trong runbook). Ngưỡng và số datapoint của mỗi alarm là bao nhiêu? Vì sao alarm scale in cần nhiều datapoint hơn?
3. Chạy diễn tập 3 lần nữa với `-e RATE=10`. `http_req_duration` p(95) thay đổi thế nào so với `RATE=2`? Desired capacity có tăng trong lúc refresh không, và refresh có chạy tiếp không?

## Báo lại cho agent

Dán vào chat (và vào `docs/evidence/task-10.md`), nhớ che account ID:

- Dòng `Plan: ...` và `Apply complete! ...` của bước 1; bảng `describe-policies`.
- Quota `L-1216C47A` và số vCPU của t3.micro.
- Diễn tập 1: các mốc thời gian UTC, số request lỗi trong log, bảng activity history; postmortem.
- Diễn tập 2: phần summary của k6; activity history có scale out và scale in; desired capacity cao nhất.
- Diễn tập 3: dòng `Plan:` (để so với `1 to add, 2 to change, 1 to destroy`); các trạng thái của `describe-instance-refreshes` tới `Successful`; summary của k6 với `http_req_failed` và exit code; 10 dòng `curl.exe` với version mới.
- Thời gian từ lúc máy mới `InService` tới lúc target `healthy` (để chỉnh warmup 240 giây nếu cần).
- Dòng `Destroy complete! ...` và kết quả rỗng của `describe-instances`.
- Link PR có job `checks` xanh.
