# Task 12: Giám sát, cảnh báo, tag chi phí

## Mục tiêu

Sau task này:

- `bootstrap/` có một **SNS topic** `devop2-alerts`, mã hóa bằng **key KMS riêng** `alias/devop2-alerts` (rotation bật, deletion window 7 ngày), và một **subscription email** tới địa chỉ trong `TF_VAR_alert_email`.
- `bootstrap/` có công tắc `activate_cost_allocation_tags` (mặc định `false`). Bật lên thì Terraform kích hoạt hai **cost allocation tag** `Project` và `Environment`, để Cost Explorer nhóm hóa đơn theo dự án và theo môi trường.
- Module mới `modules/monitoring` tạo 4 **CloudWatch alarm** cho một môi trường:
  - `devop2-<env>-low-healthy-hosts`: số target khỏe (qua health check `/health`) thấp hơn số máy tối thiểu `asg_min_size`, tức site đang chạy dưới công suất tối thiểu hoặc đã sập;
  - `devop2-<env>-target-5xx`: app trả lỗi 5XX;
  - `devop2-<env>-elb-5xx`: chính load balancer trả 5XX (ví dụ 503 khi không còn target khỏe);
  - `devop2-<env>-cpu-high`: CPU trung bình của Auto Scaling Group cao.
  Mỗi alarm gửi email khi vào ALARM và khi trở lại OK.
- `envs/dev` và `envs/prod` (cùng file gốc) tìm topic theo tên bằng `data "aws_sns_topic"` và gọi `module "monitoring"`.
- ADR 0008 ghi lý do dùng key KMS riêng.

Task này giải quyết vấn đề 9 trong `README.md` (khách báo sự cố trước khi team biết) và một phần vấn đề 10 (hóa đơn tăng không rõ lý do).

## Agent đã tạo những file nào

| File | Dùng để |
|---|---|
| `bootstrap/main.tf` | `data` caller identity, partition, region; `aws_kms_key.alerts` và key policy; `aws_kms_alias.alerts`; `aws_sns_topic.alerts` với topic policy; `aws_sns_topic_subscription.alert_email`; `aws_ce_cost_allocation_tag.this` |
| `bootstrap/variables.tf` | `alert_email` (sensitive, không default, có validation); `activate_cost_allocation_tags` (bool, mặc định `false`) |
| `bootstrap/outputs.tf` | Output `alerts_topic_name` |
| `bootstrap/terraform.tfvars` | Chỉ sửa comment: email đến từ `TF_VAR_*` |
| `bootstrap/tests/alerts.tftest.hcl` | 9 run: key, alias, topic, subscription, key policy, topic policy, tag tắt và bật, 4 email sai |
| `bootstrap/tests/artifacts.tftest.hcl`, `bootstrap.tftest.hcl`, `budget_amount_edge_cases.tftest.hcl` | Thêm `alert_email` (biến bắt buộc mới) và mock ARN của topic cho run `apply` |
| `modules/monitoring/*` | `main.tf`, `variables.tf`, `outputs.tf`, `versions.tf`, `README.md`, `tests/monitoring.tftest.hcl` (18 run) |
| `envs/dev/main.tf`, `outputs.tf` và bản giống hệt trong `envs/prod` | `data "aws_sns_topic" "alerts"`, `module "monitoring"`, output `alarm_names` |
| `envs/dev/tests/monitoring_wiring.tftest.hcl` | 4 run kiểm việc nối |
| `envs/prod/tests/prod.tftest.hcl` | Run mới `prod_alarms` |
| Mọi file test khác trong `envs/dev/tests` và `envs/prod/tests` | Thêm `override_data` cho topic, vì module monitoring kiểm dạng ARN |
| `docs/adr/0008-alert-topic-encryption.md` | Quyết định mã hóa topic |
| `docs/runbook.md` | Bước 2 của bootstrap đặt thêm `TF_VAR_alert_email`; mục mới "Alert topic and alarms (Task 12)"; số resource khi gỡ prod là 45 |

Kết quả test: `bootstrap` ra `Success! 30 passed, 0 failed.`; `modules/monitoring` ra `Success! 18 passed, 0 failed.`; `envs/dev` ra `Success! 24 passed, 0 failed.`; `envs/prod` ra `Success! 12 passed, 0 failed.`

> **Cập nhật 2026-12-24 (rà soát cuối).** Alarm `devop2-<env>-unhealthy-hosts` (`UnHealthyHostCount` từ 1 trở lên) được thay bằng `devop2-<env>-low-healthy-hosts` (`HealthyHostCount`, `Maximum`, dưới `min_healthy_hosts` trong 2 chu kỳ 60 giây, `treat_missing_data = "missing"`); root truyền `min_healthy_hosts = var.asg_min_size`. Lý do: ASG đăng ký máy mới vào target group trước khi máy boot xong, nên alarm cũ báo ALARM ở mỗi lần deploy hay scale out (`modules/monitoring/README.md`, mục "Why the healthy count, and not the unhealthy count"). Các bước dưới đây đã theo alarm mới; số test ở đoạn trên là của branch Task 12.

## Bạn cần làm

Điều kiện trước: đăng nhập AWS (`aws login --profile devop2`); làm trên branch `task-12-monitoring`, để số trong note này khớp với code; đã có `envs/dev/backend.hcl`; `git status app` không in gì.

### Bước 1. Plan và apply

**Bootstrap trước.** Plan của dev và prod đọc topic theo tên, nên sẽ báo lỗi không tìm thấy topic cho tới khi bootstrap tạo nó.

```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
$env:TF_VAR_budget_email = "<email của bạn>"
$env:TF_VAR_alert_email = "<email của bạn>"
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

Hai biến email chỉ sống trong cửa sổ PowerShell này; đừng ghi vào file nào. Có thể dùng cùng một địa chỉ cho cả hai.

| State của bootstrap | Dòng `Plan:` mong đợi |
|---|---|
| Đã deploy tới Task 7 (2 bucket, budget, SSM parameter) | `Plan: 4 to add, 0 to change, 0 to destroy.` |
| Rỗng | `Plan: 21 to add, 0 to change, 0 to destroy.` |

Agent đo số 21 bằng mock provider: một file test nháp có 1 run `command = plan`, output ghi ra file trong `build/` rồi đọc dòng `Plan:`. 4 resource mới là key, alias, topic và subscription; tag chi phí chưa có vì công tắc đang tắt. Số 4 là suy ra (21 trừ 17 resource cũ). Trong plan, kiểm:

- `aws_kms_key.alerts`: `enable_key_rotation = true`, `deletion_window_in_days = 7`, policy có 2 statement (`AccountManagesTheKey`, `CloudWatchAlarmsUseTheKey`).
- `aws_sns_topic.alerts`: `name = "devop2-alerts"`.
- `aws_sns_topic_subscription.alert_email`: `protocol = "email"`, `endpoint = (sensitive value)`.

Plan in account ID của bạn trong policy (ở dạng `arn:aws:iam::<account>:root`); che nó trước khi dán vào evidence.

```powershell
terraform apply tfplan
```

**Rồi tới dev:**

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

Mong đợi khi state của dev rỗng (cuối buổi trước bạn đã gỡ): `Plan: 43 to add, 0 to change, 0 to destroy.` Agent đo số này bằng mock provider như trên. 43 = 39 của Task 10 + 4 alarm. Thấy số khác thì dừng và gửi plan cho team. Kiểm trong plan: 4 resource `module.monitoring.aws_cloudwatch_metric_alarm.this["..."]`, output `alarm_names` có 4 tên bắt đầu bằng `devop2-dev-`.

```powershell
terraform apply tfplan
```

Chờ 2 target `healthy` như bước 2 của Task 9. Kiểm các alarm (lệnh chỉ đọc, runbook mục "Alert topic and alarms (Task 12)"):

```powershell
aws cloudwatch describe-alarms --region ap-southeast-1 --alarm-name-prefix devop2-dev- --query "MetricAlarms[].[AlarmName,MetricName,StateValue,length(AlarmActions),length(OKActions)]" --output table
```

4 dòng, mỗi dòng 1 ALARM action và 1 OK action. Alarm CPU có thể ở `INSUFFICIENT_DATA` trong 10 phút đầu; đó là bình thường.

**Email OK sau mỗi lần deploy.** Alarm mới tạo bắt đầu ở `INSUFFICIENT_DATA`. CloudWatch chạy OK action mỗi khi alarm chuyển sang OK "từ bất kỳ trạng thái nào khác" ([PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html), mục `OKActions`), kể cả từ `INSUFFICIENT_DATA`. Vì vậy sau mỗi lần dựng dev (hay prod) bạn có thể nhận tới 4 email OK: 2 email của hai alarm 5XX trong vài phút đầu, email của `low-healthy-hosts` khi các máy đầu tiên qua health check, và email của alarm CPU sau khoảng 10 phút. Các email này không báo sự cố nào. Ghi giờ của chúng lại; chúng không phải email của diễn tập ở bước 3. Cách phân biệt: email OK kết thúc một sự cố luôn tới sau email ALARM của cùng alarm, và trạng thái trước đó trong email là `ALARM` (trường `OldStateValue` của thông báo), còn email OK sau deploy có trạng thái trước đó là `INSUFFICIENT_DATA`. Trạng thái trước đó nằm ở dòng nào trong email dạng chữ thường: cần kiểm chứng ở email đầu tiên.

Prod (nếu bạn dựng prod trong buổi này, theo Task 11): plan từ state rỗng là `Plan: 45 to add, 0 to change, 0 to destroy.` (41 của Task 11 + 4 alarm, đo bằng mock), và lệnh gỡ trong runbook giờ là `45 to destroy`.

**Email ALARM ở lần dựng đầu tiên.** Lần dựng đầu của một môi trường có thể gửi thêm một email **ALARM** của `devop2-dev-low-healthy-hosts`, rồi email OK của nó: các máy đầu tiên được đăng ký vào target group khi chúng còn đang boot, nên trong vài phút số target khỏe là 0, dưới mức 2. Đó không phải sự cố; ghi giờ vào evidence. Các lần deploy sau (instance refresh 100 tới 200 phần trăm), scale out và scale in luôn giữ ít nhất `asg_min_size` target khỏe, nên không gửi ALARM.

**Cần kiểm chứng: metric có được gửi khi không có request không.** Sau khi dev chạy ổn, đừng gửi request nào trong 15 phút, rồi chạy lại lệnh `describe-alarms` ở trên. Alarm `devop2-dev-low-healthy-hosts` ở `OK` nghĩa là load balancer vẫn gửi `HealthyHostCount` khi không có traffic; ở `INSUFFICIENT_DATA` nghĩa là không, và khi đó alarm không gửi email nào trên một môi trường không có traffic. Ghi kết quả vào evidence.

### Bước 2. Xác nhận email subscription

Sau khi deploy bootstrap, AWS Notifications gửi email có tiêu đề "AWS Notification - Subscription Confirmation". Bấm **Confirm subscription**. Terraform không làm thay được: AWS chỉ gửi tới một địa chỉ khi chủ địa chỉ đồng ý, để không ai dùng SNS gửi thư rác tới người khác.

```powershell
aws sns list-subscriptions --region ap-southeast-1 --query "Subscriptions[?Protocol=='email'].[Protocol,contains(SubscriptionArn, 'PendingConfirmation')]" --output table
```

Cột thứ hai phải là `False`. Còn `True` thì chưa có email cảnh báo nào tới được.

### Bước 3. Diễn tập: dừng app trên một máy

Chỉ bắt đầu khi alarm `devop2-dev-low-healthy-hosts` đang ở `OK` (lệnh `describe-alarms` ở bước 1) và các email sau lần deploy đã tới, để không nhầm chúng với email của diễn tập.

1. **Tạm dừng việc ASG thay máy hỏng.** Đây là lệnh có tác động lên AWS; bạn tự chạy, agent không chạy:

   ```powershell
   aws autoscaling suspend-processes --auto-scaling-group-name devop2-dev-app --scaling-processes ReplaceUnhealthy --region ap-southeast-1
   ```

   Kiểm (chỉ đọc): lệnh sau in `ReplaceUnhealthy`.

   ```powershell
   aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names devop2-dev-app --query "AutoScalingGroups[0].SuspendedProcesses[].ProcessName" --output text --region ap-southeast-1
   ```

   Vì sao: dev có `asg_min_size = 2`, và alarm báo khi số target khỏe dưới 2 trong 2 chu kỳ 60 giây. Dừng app trên một máy thì còn 1 target khỏe. ASG dùng ELB health check, nên bình thường nó sẽ thay máy hỏng: xóa máy rồi mới bật máy mới, và số target khỏe chỉ trở lại 2 khi máy mới boot xong. Khi `ReplaceUnhealthy` tạm dừng, ASG vẫn đánh dấu máy là Unhealthy nhưng không thay nó ([EC2 Auto Scaling, How suspended processes affect other processes](https://docs.aws.amazon.com/autoscaling/ec2/userguide/understand-how-suspending-processes-affects-other-processes.html)). Nhờ vậy số target khỏe giữ ở 1 cho tới khi bạn bật app lại, và email ALARM, OK đi theo đúng hai lệnh của bạn, không phụ thuộc thời gian boot của máy thay thế. Tên lệnh và flag theo [AWS CLI reference, suspend-processes](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/suspend-processes.html) và [resume-processes](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/resume-processes.html), tra ngày 2026-12-22.

2. Ghi giờ (một múi giờ cho cả bảng trong evidence). Ở một cửa sổ khác, gửi request đều để load balancer có số liệu (CloudWatch chỉ nhận một số metric của ALB khi có request; `HealthyHostCount` có cần request hay không: cần kiểm chứng, xem bước 1):

   ```powershell
   $dns = terraform output -raw alb_dns_name
   while ($true) { curl.exe -s -o NUL -m 5 "http://$dns/"; Start-Sleep -Seconds 2 }
   ```

3. Mở Session Manager vào một máy (runbook, mục "Connect to an app instance with Session Manager (Task 9)"), rồi:

   ```text
   sudo systemctl stop app
   systemctl status app --no-pager
   ```

   Dòng `Active:` phải là `inactive (dead)`. `Restart=always` của service không bật lại app, vì systemd không tự khởi động lại một service bị dừng có chủ đích. Giữ cửa sổ Session Manager mở cho bước 5.

4. Mong đợi:
   - Khoảng 20 giây sau, target của máy đó thành `unhealthy` (2 lần health check cách nhau 10 giây, `modules/alb`). ASG đánh dấu máy là Unhealthy nhưng không thay, nên target vẫn nằm trong target group.
   - Khoảng 2 đến 3 phút sau, email **ALARM** của `devop2-dev-low-healthy-hosts` (2 chu kỳ 60 giây chỉ còn 1 target khỏe, dưới mức 2).
   - Email ALARM của `devop2-dev-target-5xx` hay `devop2-dev-elb-5xx` có thể tới hoặc không: máy còn lại vẫn trả lời, nên thường không có 5XX.
   - Sau 5 phút vẫn chưa có email ALARM: đọc tab **History** của alarm và `aws autoscaling describe-scaling-activities --auto-scaling-group-name devop2-dev-app --region ap-southeast-1 --max-items 5` (chỉ đọc), ghi cả hai vào evidence và gửi cho team trước khi làm lại.

5. Sau email ALARM, bật app lại trong cửa sổ Session Manager:

   ```text
   sudo systemctl start app
   ```

   Khoảng 20 giây sau target thành `healthy` (2 lần health check đạt), lại có 2 target khỏe, và 1 đến 2 phút sau có email **OK** của cùng alarm. Email OK này phải tới sau email ALARM, và trạng thái trước đó trong email là `ALARM`, không phải `INSUFFICIENT_DATA` (xem "Email OK sau mỗi lần deploy" ở bước 1).

6. **Mở lại việc thay máy**, ngay sau khi có email OK. Lệnh có tác động lên AWS; bạn tự chạy:

   ```powershell
   aws autoscaling resume-processes --auto-scaling-group-name devop2-dev-app --scaling-processes ReplaceUnhealthy --region ap-southeast-1
   ```

   Lệnh `describe-auto-scaling-groups` ở bước 1 giờ không in gì. ASG có thể thay ngay máy vừa diễn tập, vì nó đã đánh dấu máy đó Unhealthy trong lúc tạm dừng (tài liệu EC2 Auto Scaling ở bước 1). Nó xóa máy rồi mới bật máy mới, nên chỉ còn 1 target khỏe cho tới khi máy mới boot xong, và có thể có thêm một cặp email ALARM rồi OK của `devop2-dev-low-healthy-hosts`. Việc này bình thường: site thật sự chạy dưới mức tối thiểu trong lúc đó. Ghi cả hai email vào evidence. Đừng bỏ bước này: khi `ReplaceUnhealthy` còn tạm dừng, một máy hỏng thật sẽ không được thay.

7. Ghi giờ từng sự kiện vào bảng trong `docs/evidence/task-12.md`. Trên console CloudWatch, alarm `devop2-dev-low-healthy-hosts`, tab **History**: có chuyển sang ALARM, về OK, và dòng `Successfully executed action arn:aws:sns:...`. Nếu thấy lỗi nhắc tới encryption key, key policy chưa cho CloudWatch dùng key (ADR 0008); gửi ảnh cho team.
8. Dừng vòng `curl.exe` bằng Ctrl+C.

### Bước 4. Bật cost allocation tag (khoảng 24 giờ sau)

AWS chỉ liệt kê một tag do bạn tự đặt để kích hoạt sau khi đã thấy tag đó trên resource, tối đa 24 giờ sau lần deploy đầu có tag ([tài liệu provider `aws_ce_cost_allocation_tag`, v6.75.0](https://registry.terraform.io/providers/hashicorp/aws/6.75.0/docs/resources/ce_cost_allocation_tag)). Bootstrap đã gắn `Project` và `Environment` lên bucket từ Task 2, nên có thể AWS đã thấy hai tag này từ trước.

Cách 1, Terraform (thay đổi nằm trong code, nhưng mọi lần plan bootstrap sau đó phải nhớ thêm `-var`):

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
terraform plan -var="activate_cost_allocation_tags=true" -out=tfplan
terraform apply tfplan
```

Mong đợi: `Plan: 2 to add, 0 to change, 0 to destroy.` Sau đó, mọi lần plan bootstrap phải có cùng `-var`; nếu không, plan sau sẽ gỡ hai resource này. Đừng ghi `activate_cost_allocation_tags = true` vào `bootstrap/terraform.tfvars`: `terraform test` đọc file đó, nên run `cost_allocation_tags_are_off_by_default` trong `bootstrap/tests/alerts.tftest.hcl` sẽ fail và job `checks` đỏ (đã thử trên máy ngày 2026-12-22). Vì vậy cách 2 (console) đơn giản hơn. Nếu AWS chưa thấy tag, lệnh deploy báo lỗi; chờ thêm rồi chạy lại.

Cách 2, console (đề xuất, vì các lần plan bootstrap sau không cần thêm gì): Billing console, **Cost allocation tags**, **User-defined cost allocation tags**, chọn `Project` và `Environment`, **Activate**. Chọn cách này thì để công tắc ở `false`.

Kiểm: Billing console, **Cost allocation tags**: `Project` và `Environment` ở trạng thái **Active**.

### Bước 5. Xem Cost Explorer

Billing console, **Cost Explorer**, **Group by**: Tag, chọn `Environment`. Dữ liệu theo tag thường chỉ có cho chi phí phát sinh sau khi tag được kích hoạt (cần kiểm chứng), nên có thể phải chờ thêm một ngày. Chụp ảnh, che account ID.

### Bước 6. Gỡ dev cuối buổi

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform destroy
```

Mong đợi: `Plan: 0 to add, 0 to change, 43 to destroy.` và `Destroy complete! Resources: 43 destroyed.` (suy ra từ 43 ở bước 1). Giữ `bootstrap/`: topic, key và subscription ở lại cho lần sau. Kiểm: CloudWatch không còn alarm nào bắt đầu bằng `devop2-dev-`; SNS vẫn còn topic `devop2-alerts` và subscription đã xác nhận.

**Chi phí.** Key KMS: 1 USD mỗi tháng, tính theo giờ, kể cả khi dev đã gỡ; sau lần rotation đầu (1 năm) thành 2 USD, sau lần thứ hai thành 3 USD rồi dừng ([trang giá KMS](https://aws.amazon.com/kms/pricing/), tra ngày 2026-12-22). 4 alarm: 0.10 USD mỗi alarm mỗi tháng (`docs/cost-estimate.md`, tra ngày 2026-12-17), tức 0.40 USD mỗi tháng khi môi trường tồn tại; alarm có tính theo giờ hay không: cần kiểm chứng. Email của SNS và cost allocation tag: giá cần kiểm chứng trên trang giá SNS và tài liệu Billing.

## Khái niệm chính

**Metric, period, evaluation period.** Một metric là một chuỗi số theo thời gian, ví dụ `HealthyHostCount` của một target group. CloudWatch gom các điểm dữ liệu trong mỗi **period** (ở đây 60 giây cho ALB, 300 giây cho CPU) bằng một **statistic** (`Maximum`, `Sum`, `Average`). Alarm so giá trị của mỗi period với **threshold** bằng một phép so sánh (`LessThanThreshold` cho số target khỏe, `GreaterThanOrEqualToThreshold` cho các alarm còn lại); cần đủ **evaluation_periods** period liên tiếp vượt ngưỡng thì mới vào ALARM. 2 period 60 giây nghĩa là một lỗi chớp nhoáng 30 giây không gửi email, còn lỗi kéo dài 2 phút thì có.

**Ba trạng thái.** `OK` (dưới ngưỡng), `ALARM` (vượt ngưỡng đủ số period), `INSUFFICIENT_DATA` (chưa đủ dữ liệu, ví dụ alarm vừa tạo). Alarm chỉ chạy action khi **đổi** trạng thái, không gửi lại mỗi phút khi lỗi còn đó. Ở đây `alarm_actions` và `ok_actions` cùng trỏ tới topic, nên bạn nhận email lúc bắt đầu và lúc hết sự cố; `insufficient_data_actions` để trống, vì môi trường mới dựng hay vừa gỡ luôn thiếu dữ liệu. OK action chạy cả khi alarm đi từ `INSUFFICIENT_DATA` sang OK, nên mỗi lần dựng môi trường cũng có tới 4 email OK (bước 1).

**`treat_missing_data`.** Trang metric của ALB ghi điều kiện gửi số liệu riêng cho từng metric. `HTTPCode_ELB_5XX_Count` chỉ được gửi khi khác 0, nên một phút không có lỗi từ load balancer thì **không có điểm dữ liệu**. `HTTPCode_Target_5XX_Count` được gửi khi target group có target đã đăng ký. Với cả hai, một phút không có 5XX không tạo điểm dữ liệu nào vượt ngưỡng. `notBreaching` coi điểm thiếu là "không vượt ngưỡng", nên alarm về OK khi lỗi hết. Với `missing` (giá trị mặc định), nếu mọi điểm trong khoảng đánh giá đều thiếu thì alarm chuyển sang `INSUFFICIENT_DATA`; giữ nguyên trạng thái cũ là việc của `ignore`, không phải của `missing` ([CloudWatch, how alarms treat missing data](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarms-and-missing-data.html), tra ngày 2026-12-24). Alarm `low-healthy-hosts` và alarm CPU dùng `missing`. `HealthyHostCount` chỉ được gửi khi target group có target đã đăng ký: không có số liệu không có nghĩa là "khỏe" (`notBreaching` sẽ báo OK sai), và `breaching` sẽ biến một môi trường không có traffic thành ALARM nếu metric không được gửi khi không có request (cần kiểm chứng, bước 1). Không có số CPU nghĩa là không có máy, không phải CPU thấp; alarm CPU khi đó sang `INSUFFICIENT_DATA` và không gửi email. Lưu ý: không alarm nào báo một group không còn target nào được đăng ký; `elb-5xx` chỉ báo khi khách gửi request và nhận ít nhất 5 câu trả lời 503 trong một phút. Group luôn giữ ít nhất `min_size` máy, nên trường hợp này chỉ xảy ra khi chính group hỏng.

**Vì sao CloudWatch cần key KMS riêng.** Topic mã hóa nghĩa là ai gửi vào topic cũng phải dùng được key (`kms:GenerateDataKey*`, `kms:Decrypt`). CloudWatch là một dịch vụ AWS, được cấp quyền qua **key policy** bằng service principal `cloudwatch.amazonaws.com`. Key AWS quản lý `aws/sns` có key policy không sửa được, nên không cấp được cho CloudWatch; alarm sẽ báo lỗi "does not have authorization to access the SNS topic encryption key" và không có email nào tới.

**Key policy khác IAM policy thế nào.** IAM policy gắn vào người dùng hay role: "role này được làm gì". Key policy gắn vào chính key: "ai được dùng key này". Với KMS, key policy là cửa chính: nếu key policy không cho account dùng key thì IAM policy của account cũng không có tác dụng. Vì vậy statement đầu cho `arn:aws:iam::<account>:root` toàn quyền: nó không cho riêng user root, mà giao việc quyết định cho IAM policy của account. Thiếu statement này thì không ai quản lý hay xóa được key. Statement thứ hai cho CloudWatch, kèm điều kiện `aws:SourceAccount` và `aws:SourceArn`, để CloudWatch chỉ dùng key cho alarm của chính account này (chống "confused deputy": account khác nhờ dịch vụ AWS làm việc trên tài nguyên của bạn).

**Topic policy.** Tương tự key policy nhưng cho topic: ai được `sns:Publish`. Policy mặc định của SNS cho mọi principal của account chủ topic. Bài re:Post về topic mã hóa khuyên thêm statement cho `cloudwatch.amazonaws.com`; ở đây topic policy chỉ có statement đó, với cùng hai điều kiện. User và role trong account vẫn dùng topic được nhờ IAM policy của họ.

**Vì sao subscription email phải xác nhận tay.** SNS gửi một email có link xác nhận; tới khi chủ hộp thư bấm, subscription ở trạng thái "Pending confirmation" và không nhận gì. Đây là cách AWS chống việc dùng SNS gửi thư tới người không đồng ý. Terraform tạo được subscription nhưng không bấm link thay bạn.

**Cost allocation tag và 24 giờ chờ.** Tag trên resource chỉ là nhãn. Muốn hóa đơn và Cost Explorer nhóm theo tag, phải **kích hoạt** tag đó trong Billing. AWS chỉ liệt kê một tag để kích hoạt sau khi đã thấy nó trên resource, có thể tới 24 giờ. Vì vậy công tắc mặc định `false`: nếu bật ngay ở lần deploy đầu, AWS có thể chưa biết tag và lệnh báo lỗi. Hai tag có danh tính riêng (`Project`, `Environment`), nên code dùng `for_each` theo tên tag; công tắc quyết định tập rỗng hay đủ 2 tag. `count` cũng bật tắt được, nhưng `docs/conventions.md` chỉ dùng `count` cho công tắc của một resource, còn resource có danh tính thì dùng `for_each` theo khóa ổn định: thêm hay bớt một tag sau này không làm đổi địa chỉ của tag kia trong state.

## Giải thích code

`bootstrap/main.tf`, phần chung của hai policy:

```hcl
locals {
  alerts_topic_arn   = "arn:${local.partition}:sns:${local.region}:${local.account_id}:${local.alerts_topic_name}"
  alarms_arn_pattern = "arn:${local.partition}:cloudwatch:${local.region}:${local.account_id}:alarm:*"

  cloudwatch_alarm_condition = {
    StringEquals = { "aws:SourceAccount" = local.account_id }
    ArnLike      = { "aws:SourceArn" = local.alarms_arn_pattern }
  }
}
```

Account ID đến từ `data "aws_caller_identity"` lúc plan, nên không nằm trong repo public. ARN của topic được ghép từ các phần, để topic policy viết ngay trong `aws_sns_topic.alerts` (thuộc tính `policy`) mà không phải tham chiếu tới chính nó.

`aws_ce_cost_allocation_tag.this`:

```hcl
for_each = var.activate_cost_allocation_tags ? toset(["Project", "Environment"]) : toset([])
tag_key  = each.key
status   = "Active"
```

Tên thuộc tính `tag_key` và `status` lấy từ tài liệu provider v6.75.0; `terraform validate` cũng xác nhận. Tài liệu đó không có thuộc tính `region` cho resource này, tức là resource toàn cục, không cần provider ở `us-east-1`.

`modules/monitoring/main.tf`: một map `local.alarms` mô tả 4 alarm (metric, statistic, dimension, phép so sánh, ngưỡng, period, `treat_missing_data`, mô tả), và một `aws_cloudwatch_metric_alarm.this` với `for_each` theo khóa `low_healthy_hosts`, `target_5xx`, `elb_5xx`, `cpu_high`. Dimension `LoadBalancer` là `app/<tên>/<id>` và `TargetGroup` là `targetgroup/<tên>/<id>`, đúng là phần cuối ARN, tức output `alb_arn_suffix` và `target_group_arn_suffix` của `modules/alb` (Task 6). `AutoScalingGroupName` có cả khi chỉ bật basic monitoring (tài liệu EC2), và basic monitoring gửi số CPU mỗi 5 phút, nên period của CPU ít nhất 300 giây (validation của biến).

Alarm `low_healthy_hosts` đọc `HealthyHostCount` với statistic `Maximum` và `LessThanThreshold`, ngưỡng là biến `min_healthy_hosts`. Theo trang metric của ALB, `Minimum` và `Maximum` là giá trị nhỏ nhất và lớn nhất trong các điểm dữ liệu mà từng node của load balancer gửi; `Maximum` dưới ngưỡng nghĩa là mọi node đều thấy quá ít target khỏe.

Root (`envs/dev/main.tf`, giống hệt prod):

```hcl
data "aws_sns_topic" "alerts" {
  name = "devop2-alerts"
}

module "monitoring" {
  source                  = "../../modules/monitoring"
  name_prefix             = local.name_prefix
  alarm_topic_arn         = data.aws_sns_topic.alerts.arn
  alb_arn_suffix          = module.alb.alb_arn_suffix
  target_group_arn_suffix = module.alb.target_group_arn_suffix
  asg_name                = module.compute.asg_name
  min_healthy_hosts       = var.asg_min_size
}
```

Module monitoring có output `alarms` (namespace, metric, dimension, phép so sánh, ngưỡng, `treat_missing_data`, action của từng alarm, đọc từ resource), vì test ở root chỉ đọc được output của module.

**Thử phá** (rồi trả lại như cũ):

| Sửa tạm | Kết quả |
|---|---|
| `bootstrap/main.tf`: bỏ `Condition` khỏi statement CloudWatch của key policy | Run `key_policy_lets_the_account_manage_and_cloudwatch_use_the_key` fail với thông báo "only for alarms of this account and Region" |
| `modules/monitoring/main.tf`: bỏ `ok_actions` | Run `every_alarm_notifies_the_topic_on_alarm_and_ok` fail |
| `envs/dev/main.tf`: `asg_name = "devop2-dev-app"` viết cứng | Run `root_passes_its_names_to_monitoring_module` fail (mong đợi `devop2-prod-app` khi `environment = "prod"`) |

**Checkov.** Không có skip mới. Topic mã hóa nên `CKV_AWS_26` pass; key bật rotation nên `CKV_AWS_7` pass. Kết quả đầy đủ ở báo cáo `check.ps1` của task.

## Câu hỏi phỏng vấn

1. **Vì sao alarm CloudWatch không gửi được tới SNS topic mã hóa bằng `aws/sns`, và bạn cấu hình thế nào?**
   Gợi ý: gửi vào topic mã hóa cần `kms:GenerateDataKey*` và `kms:Decrypt` trên key. CloudWatch được cấp qua key policy bằng service principal; key AWS quản lý có key policy không sửa được. Dùng customer managed key, key policy cho `cloudwatch.amazonaws.com` với điều kiện `aws:SourceAccount` và `aws:SourceArn`, topic policy cho `sns:Publish` cùng điều kiện. Kiểm bằng tab History của alarm.

2. **`treat_missing_data` là gì, chọn giá trị nào cho alarm đếm lỗi 5XX?**
   Gợi ý: ALB gửi `HTTPCode_ELB_5XX_Count` chỉ khi khác 0, nên phút không lỗi không có điểm dữ liệu; `HTTPCode_Target_5XX_Count` được gửi khi có target đã đăng ký, và phút không có 5XX không có điểm nào vượt ngưỡng. `notBreaching` coi thiếu là bình thường, alarm về OK khi hết lỗi. `missing` sẽ đưa alarm sang `INSUFFICIENT_DATA` khi cả khoảng đánh giá không có điểm nào, còn `breaching` sẽ báo động giả. Với CPU thì khác: không có số nghĩa là không có máy, nên để `missing`; alarm sang `INSUFFICIENT_DATA` và không gửi email.

4. **Vì sao alarm đếm target khỏe (`HealthyHostCount` dưới `min_size`) tốt hơn alarm đếm target hỏng (`UnHealthyHostCount` từ 1 trở lên)?**
   Gợi ý: ASG đăng ký máy mới vào target group trước khi máy boot xong, nên máy mới bị đánh dấu unhealthy trong vài phút. Alarm đếm target hỏng vì vậy báo ALARM ở mỗi lần deploy, scale out hay thay máy, và email của sự cố thật lẫn trong email nhiễu. Instance refresh 100 tới 200 phần trăm và scale out luôn giữ các máy khỏe đang phục vụ, nên số target khỏe chỉ xuống dưới mức tối thiểu khi khách thật sự mất công suất. Đánh đổi: lần dựng đầu tiên vẫn có một email ALARM, và một máy hỏng khi group đang có nhiều hơn `min_size` máy sẽ không gây ALARM (group tự thay máy).

3. **Cost allocation tag khác tag thường thế nào, và vì sao không bật được ngay?**
   Gợi ý: tag thường chỉ là nhãn trên resource; cost allocation tag là tag đã được kích hoạt trong Billing để hóa đơn và Cost Explorer nhóm theo nó. AWS chỉ cho kích hoạt sau khi đã thấy tag trên resource, có thể mất 24 giờ, và chỉ có số liệu cho chi phí phát sinh sau khi kích hoạt. Vì vậy công tắc mặc định tắt, bật ở lần deploy sau.

## Bài tự làm

1. Trong `modules/monitoring`, thử đặt `cpu_period_seconds = 60` trong một run test mới. Vì sao validation từ chối? Nếu muốn period 60 giây thì phải bật gì trên launch template, và tốn thêm gì?
2. Đọc lại bảng ALB metric trong `modules/monitoring/README.md`. Nếu muốn báo khi thời gian trả lời chậm, bạn dùng metric nào, statistic nào, `treat_missing_data` nào?
3. Đổi `low_healthy_hosts_evaluation_periods` thành 1 trong một bản thử. Lợi và hại cho người trực là gì?

## Báo lại cho agent

Dán vào chat (và vào `docs/evidence/task-12.md`), nhớ che account ID và không dán email:

- Dòng `Plan: ...` và `Apply complete! ...` của bootstrap (để so với `4 to add` hoặc `21 to add`) và của dev (để so với `43 to add`).
- Bảng của lệnh `aws sns list-subscriptions` (cột thứ hai `False`).
- Bảng của lệnh `aws cloudwatch describe-alarms` (4 dòng, mỗi dòng 1 và 1).
- Bảng thời gian của diễn tập, ảnh email ALARM và OK (cắt địa chỉ email và account ID), và dòng `Successfully executed action ...` trong History.
- Dòng `Plan:` của lần bật tag (để so với `2 to add`), ảnh trang Cost allocation tags và Cost Explorer.
- Dòng `Destroy complete! ...` của dev.
- Link PR có job `checks` xanh.
