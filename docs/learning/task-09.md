# Task 09: Launch template và Auto Scaling Group

## Mục tiêu

Sau task này dự án có:

- Module `modules/compute`: một launch template `devop2-<env>-app` mô tả một máy app đã làm cứng (Amazon Linux 2023, không IP public, không SSH key, IMDSv2 bắt buộc với hop limit 1, ổ gp3 mã hóa, chỉ SG app, instance profile của Task 8), và một Auto Scaling Group cùng tên giữ từ `min_size` tới `max_size` máy trong 2 private subnet, đăng ký máy vào target group của ALB, thay máy khi ALB báo unhealthy.
- `user_data` cài Node.js 24, tải bản release zip từ artifacts bucket qua S3 gateway endpoint, chạy app bằng systemd service với user hệ thống `app`.
- `envs/dev` lấy AMI mới nhất từ SSM public parameter, gom tag dự án vào `local.tags` (dùng cho `default_tags` và cho máy của ASG), có biến `instance_type`, `asg_min_size`, `asg_max_size` (dev: `t3.micro`, 2, 4) và output `asg_name`.

Task này giải quyết vấn đề 1 (một máy hoặc một AZ hỏng là sập: giờ có 2 máy ở 2 AZ sau ALB) và vấn đề 4 (máy không lộ ra Internet, không mở SSH, không có access key). Task 10 thêm scaling và instance refresh.

## Agent đã tạo những file nào

| File | Dùng để |
|---|---|
| `modules/compute/main.tf` | `data "aws_region"`, `data "aws_ami"` (lấy tên ổ root và kích thước snapshot của AMI), `aws_launch_template.this`, `aws_autoscaling_group.this` |
| `modules/compute/templates/user_data.sh.tftpl` | Script khởi động, render bằng `templatefile()` |
| `modules/compute/variables.tf`, `outputs.tf`, `versions.tf`, `README.md` | Input có validation (giá trị vào script không phá được dấu nháy hay file unit), output đọc từ resource để test của root kiểm được, mô tả trình tự khởi động |
| `modules/compute/tests/compute.tftest.hcl` | 31 run với mock provider |
| `modules/alb/variables.tf`, `main.tf` | 4 biến health check: interval 10 giây, timeout 5 giây, 2 lần healthy, 2 lần unhealthy (learning note Task 6 đã cập nhật) |
| `modules/app-iam/main.tf` | `aws_iam_role_policy_attachments_exclusive` và `aws_iam_role_policies_exclusive`: role chỉ giữ đúng các policy trong code; boundary ARN có `*` bị từ chối (QA Task 8, R8-06) |
| `envs/dev/main.tf` | `local.tags`, `data "aws_ssm_parameter" "ami"`, `module "compute"` |
| `envs/dev/providers.tf` | `default_tags { tags = local.tags }` |
| `envs/dev/variables.tf`, `terraform.tfvars`, `outputs.tf` | 3 biến mới không có default; giá trị dev; output `asg_name` |
| `envs/dev/tests/compute_wiring.tftest.hcl` | 3 run kiểm root truyền đúng mọi thứ vào module compute; cả `envs/dev` ra `17 passed` |
| `envs/dev/tests/*.tftest.hcl` (5 file có sẵn) | Thêm `override_data` cho AMI, vì mọi file test của root giờ đều plan cả module compute |
| `modules/security/main.tf`, `README.md`, ADR 0007 | Cập nhật lý do skip `CKV2_AWS_5` của SG app (xem mục Checkov) |

## Bạn cần làm

Điều kiện trước: đã đăng nhập AWS (`aws sts get-caller-identity`, `Arn` kết thúc bằng `user/devop2-admin`); `bootstrap/` đã apply với code Task 7 (có SSM parameter `/devop2/artifacts-bucket-name`); có `envs/dev/backend.hcl`; `git status app` không in gì. Quota vCPU `L-1216C47A` phải đủ cho 2 máy t3.micro (Task 1).

### Bước 1. Plan và apply

```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
git status app
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

Phải chạy lại `init`, vì root có module mới (`modules/compute`).

| State của dev | Dòng `Plan:` mong đợi |
|---|---|
| Rỗng (cuối buổi trước bạn đã gỡ môi trường) | `Plan: 38 to add, 0 to change, 0 to destroy.` |
| Còn 34 resource của Task 8 | `Plan: 4 to add, 1 to change, 0 to destroy.` |

Cách agent đo: `terraform test -verbose` với mock provider, file tạm `envs/dev/tests/build/tmp_task09_plan.tftest.hcl` (thư mục `build/` bị Git bỏ qua).

- Run plan từ state rỗng ra `Plan: 38 to add, 0 to change, 0 to destroy.`: 34 resource của Task 8 cộng 2 resource "exclusive" của app-iam cộng launch template và ASG. Data source (AMI, region, SSM parameter) không tính.
- Run thứ hai tạo trước 34 resource của Task 8 (`target` chỉ chọn các resource đó), rồi plan cả root: mock ra `Plan: 4 to add, 0 to change, 0 to destroy.`. Mock không biết giá trị health check cũ, vì state của mock được tạo từ code mới. Với provider thật, target group trong state Task 8 còn health check mặc định (30 giây, 6 giây, 3, 3), nên plan có thêm `~ update in-place` cho `module.alb.aws_lb_target_group.app`. Số `1 to change` là suy ra từ code, agent chưa đo được.
- Version app vẫn là `1e359c14033f` (code app không đổi từ Task 8), nên object zip trong S3 không bị thay.

Thấy số khác thì dừng và gửi plan cho team. Một trường hợp vô hại: nếu AWS ra AMI AL2023 mới giữa hai buổi và state còn máy, plan có thêm `~ update in-place` cho launch template (`image_id` mới) và ASG (`launch_template.version` mới).

Trong plan, kiểm tra:

- `module.compute.aws_launch_template.this`: `image_id = "ami-..."`, `instance_type = "t3.micro"`, `metadata_options` có `http_tokens = "required"` và `http_put_response_hop_limit = 1`, `network_interfaces` có `associate_public_ip_address = "false"`, `block_device_mappings` có `volume_type = "gp3"` và `encrypted = "true"`, không có `key_name`.
- `module.compute.aws_autoscaling_group.this`: `name = "devop2-dev-app"`, `min_size = 2`, `max_size = 4`, `health_check_type = "ELB"`, `health_check_grace_period = 300`, `desired_capacity = (known after apply)`.

```powershell
terraform apply tfplan
terraform output asg_name
terraform output app_version
$dns = terraform output -raw alb_dns_name
```

Mong đợi: `asg_name` là `"devop2-dev-app"`, `app_version` là `"1e359c14033f"`. Apply xong thì 2 máy đã `InService` trong ASG, vì provider chờ tối đa 10 phút (`wait_for_capacity_timeout`) cho đủ `min_size` máy healthy trong nhóm. Nhưng app có thể chưa chạy xong: target group có thể còn `initial`. Chờ thêm khoảng 3–5 phút cho `dnf` cài Node.js, tải zip và health check của ALB pass. Ghi lại thời gian từ lúc apply xong tới lúc có 2 target healthy (bước 2); số này cho biết grace period 300 giây có đủ không.

### Bước 2. Target group có 2 target healthy

```powershell
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names devop2-dev-app --query "AutoScalingGroups[0].Instances[].[InstanceId,AvailabilityZone,LifecycleState,HealthStatus]" --output table
$tg = aws elbv2 describe-target-groups --names devop2-dev-app --query "TargetGroups[0].TargetGroupArn" --output text
aws elbv2 describe-target-health --target-group-arn $tg --query "TargetHealthDescriptions[].[Target.Id,Target.Port,TargetHealth.State]" --output table
```

Mong đợi: 2 máy `InService`, `Healthy`, một ở `ap-southeast-1a`, một ở `ap-southeast-1b`; target group có 2 dòng cổng `3000`, trạng thái `healthy`. Lúc mới bật sẽ thấy `initial` trước. Không dán `$tg`: ARN có account ID.

Kiểm tra máy (thay `<id>` bằng một ID ở bảng trên):

```powershell
aws ec2 describe-instances --instance-ids <id> --query "Reservations[0].Instances[0].[PublicIpAddress,MetadataOptions.HttpTokens,MetadataOptions.HttpPutResponseHopLimit,InstanceType]" --output table
aws ec2 describe-volumes --filters "Name=attachment.instance-id,Values=<id>" --query "Volumes[].[VolumeType,Encrypted,Size]" --output table
```

Mong đợi: `PublicIpAddress` là `None`, `required`, `1`, `t3.micro`; ổ `gp3`, `True`, `8`. Trên EC2 console, tab **Tags** của máy có `Project`, `Environment`, `Owner`, `ManagedBy`, `Repository`, `Name = devop2-dev-app` (tag từ launch template) và `aws:autoscaling:groupName` (AWS tự thêm).

### Bước 3. Gọi ALB nhiều lần, thấy AZ đổi luân phiên

```powershell
1..10 | ForEach-Object { curl.exe -s "http://$dns/"; "" }
```

Mỗi dòng là một JSON `{"instanceId":"i-...","availabilityZone":"ap-southeast-1a","version":"1e359c14033f"}`. Mong đợi: có cả `ap-southeast-1a` và `ap-southeast-1b`, `version` bằng output `app_version`. Thứ tự không nhất thiết xen kẽ đều: ALB chọn target theo thuật toán round robin trên từng node, và `curl.exe` mở kết nối mới mỗi lần, nên có thể gặp cùng một máy 2–3 lần liền. `curl.exe -s -o NUL -w "%{http_code}" "http://$dns/health"` phải in `200`.

### Bước 4. Vào máy bằng Session Manager

Cài Session Manager plugin một lần (cần quyền Administrator, [tài liệu AWS](https://docs.aws.amazon.com/systems-manager/latest/userguide/install-plugin-windows.html), tra ngày 2026-12-22): tải `https://s3.amazonaws.com/session-manager-downloads/plugin/latest/windows/SessionManagerPluginSetup.exe`, chạy file, để trống ô thư mục cài. Mở cửa sổ PowerShell mới rồi kiểm tra:

```powershell
session-manager-plugin
```

Mong đợi: `The Session Manager plugin is installed successfully. Use the AWS CLI to start a session.` Không thấy lệnh thì thêm `C:\Program Files\Amazon\SessionManagerPlugin\bin\` vào `PATH`.

Mở phiên tới một máy:

```powershell
aws ssm start-session --target <id> --region ap-southeast-1
```

Trong phiên (shell `sh` với user `ssm-user`):

```bash
sudo systemctl status app --no-pager
node-24 --version
curl -s http://localhost:3000/health
sudo journalctl -t devop2-user-data --no-pager
sudo journalctl -u app --no-pager
```

Mong đợi:

- `systemctl status`: `Active: active (running)`, phần `CGroup` có `/usr/bin/node-24 /opt/app/current/server.js`. `ps -o user=,cmd= -p "$(systemctl show app -p MainPID --value)"` in `app` ở cột đầu.
- `node-24 --version` in `v24.x.x`.
- `/health` trả `{"status":"ok"}`.
- `journalctl -t devop2-user-data`: theo thứ tự `installing Node.js 24 and unzip`, `downloading s3://devop2-artifacts-<hex>/app/dev/app-1e359c14033f.zip`, `unpacking release 1e359c14033f into /opt/app/1e359c14033f`, `writing app.service`, `app.service started`. Không có dòng `failed at line`. Từ Task 16, lệnh tải release thử lại tối đa 5 lần, mỗi lần cách nhau 10 giây: mỗi lần lỗi ghi một dòng `release download attempt N of 5 failed, retrying in 10 seconds`, và nếu cả 5 lần đều lỗi thì có dòng `release download failed 5 times, giving up` rồi máy dừng khởi động.
- `journalctl -u app`: một dòng JSON `"event":"started"` với `"port":3000`, `"version":"1e359c14033f"`, đúng `instanceId` và `availabilityZone` của máy.

**Kiểm chứng việc không cần `kms:Decrypt`.** Zip trong artifacts bucket mã hóa SSE-KMS bằng key `aws/s3`, còn role của máy chỉ có `s3:GetObject` (Task 8). Có dòng `unpacking release ...` ngay sau dòng `downloading ...` và app đã `started` nghĩa là `aws s3 cp` tải được zip, tức role không cần `kms:Decrypt` trong policy của nó: key policy của `aws/s3` cho phép khi request đi qua S3. Nếu thiếu quyền, sau dòng `downloading` sẽ là lỗi `AccessDenied` có nhắc `kms:Decrypt`, rồi `failed at line ...`; máy không bao giờ healthy và ASG thay máy liên tục. Gặp trường hợp này thì gỡ môi trường và báo team (cần thêm `kms:Decrypt` có điều kiện `kms:ViaService` vào module app-iam).

Thử tắt êm (tiêu chí của backlog):

```bash
sudo systemctl restart app
sudo journalctl -u app -n 3 --no-pager
exit
```

Mong đợi: một dòng `"event":"stopped","forced":false`, rồi một dòng `"event":"started"` mới.

### Bước 5. Gỡ môi trường cuối buổi

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform destroy
aws ec2 describe-instances --filters "Name=tag:Project,Values=devop2" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query "Reservations[].Instances[].InstanceId" --output text
```

Mong đợi: `Destroy complete! Resources: 38 destroyed.`; lệnh `describe-instances` không in gì. ASG xóa máy trước khi tự xóa, nên bước này lâu hơn Task 8 vài phút. `bootstrap/` giữ lại.

**Chi phí khi dev chạy** (`docs/cost-estimate.md` mục 1, `ap-southeast-1`, on-demand, tra ngày 2026-12-17):

| Thành phần | USD/giờ |
|---|---|
| NAT gateway, IP public của NAT, ALB, 2 IP public của ALB (Task 6) | 0.0992 |
| 2 máy t3.micro (2 × 0.0132) | 0.0264 |
| 2 ổ gp3 8 GB (16 × 0.096 / 730) | khoảng 0.002 |
| **Tổng** | **khoảng 0.128**, chưa tính LCU của ALB và phí dữ liệu của NAT |

Một buổi 8 giờ khoảng 1.02 USD. Gói `dnf` tải qua NAT tính phí theo GB, trừ khi kho AL2023 đi qua S3 gateway endpoint (cần kiểm chứng). Máy không có IP public nên không tốn phí địa chỉ. Session Manager không tính phí riêng cho máy EC2 theo agent hiểu, nhưng agent chưa tra trang giá (cần kiểm chứng).

### Bước 6. Pull request

Branch `task-09-compute` đã có commit của agent. Push theo thứ tự ở `docs/team.md` mục 4, mở PR có `Closes #<số issue của Task 9>`, job `checks` phải xanh, merge bằng **Create a merge commit**.

## Khái niệm chính

**Launch template và version.** Launch template là "bản mẫu" của một máy: AMI, loại máy, SG, ổ đĩa, user data, tag. Mỗi lần sửa, AWS không ghi đè mà tạo version mới (1, 2, 3...). Module đặt `update_default_version = true` và ASG trỏ tới đúng số `latest_version`, không dùng chữ `$Latest`. Lý do: khi số version đổi, plan thấy ASG đổi, và Task 10 dùng thay đổi đó để chạy instance refresh. Với `$Latest`, ASG không đổi gì trong plan nên máy cũ chạy mãi bản cũ.

**ASG, target group và health check làm việc cùng nhau.** ASG giữ số máy trong khoảng min–max và rải máy qua các subnet trong `vpc_zone_identifier` (ở đây 2 private subnet ở 2 AZ). `target_group_arns` làm ASG tự đăng ký máy mới vào target group và gỡ máy sắp tắt. ALB gọi `GET /health` mỗi 10 giây; 2 lần fail thì máy unhealthy. Với `health_check_type = "ELB"`, ASG dùng kết quả của ALB (không chỉ status check của EC2) để thay máy: máy còn bật nhưng app chết vẫn bị thay.

**Grace period.** Máy mới cần vài phút để cài Node.js và tải app. Trong `health_check_grace_period` (300 giây), ASG chưa xét health check của máy đó, nếu không ASG sẽ thay máy trước khi máy kịp khởi động xong, lặp vô hạn.

**Không đặt `desired_capacity`.** AWS khởi tạo nhóm ở `min_size`. Task 10 để scaling policy đổi desired capacity; nếu code ghi cứng con số, mỗi lần plan Terraform sẽ đòi kéo về con số đó.

**User data chạy một lần, bằng root, ở lần boot đầu.** cloud-init chạy script khi máy bật lần đầu. Sửa user data không đổi máy đang chạy; muốn bản mới phải có máy mới (Task 10). Script dùng `set -euo pipefail` để dừng ở lỗi đầu tiên: lỗi thì app không chạy, health check fail, ASG thay máy. Vì script chạy bằng root, mọi giá trị đưa vào script đều có validation, không giá trị nào thoát được khỏi dấu nháy.

**IMDSv2 và hop limit.** Instance metadata service (`169.254.169.254`) trả credential tạm của role (Task 8). IMDSv1 trả lời mọi request GET, nên lỗi SSRF trong app (kẻ tấn công bắt app gọi một URL) đủ để lấy credential. IMDSv2 đòi một token lấy bằng `PUT` có header riêng, thứ SSRF thường không làm được. Hop limit 1 nghĩa là gói trả lời token chỉ đi được 1 bước mạng, không ra khỏi máy (ví dụ không tới container chạy trên máy).

**`tag_specifications` và `default_tags`.** `default_tags` của provider gắn tag lên resource Terraform tạo trực tiếp. Máy và ổ đĩa do ASG tạo, không phải Terraform, nên không nhận `default_tags`. Launch template có `tag_specifications` cho `instance` và `volume`, mang cùng `local.tags`; nhờ vậy Cost Explorer (Task 12) nhóm được chi phí máy theo `Project` và `Environment`. Root giữ một map duy nhất `local.tags` để hai nơi không lệch nhau.

**Session Manager vào máy mà không mở cổng.** SSM Agent có sẵn trên AL2023 ([tài liệu Systems Manager](https://docs.aws.amazon.com/systems-manager/latest/userguide/ami-preinstalled-agent.html)). Agent dùng credential của role (`AmazonSSMManagedInstanceCore`, Task 8) và tự mở kết nối HTTPS 443 đi ra tới dịch vụ SSM qua NAT. Khi bạn chạy `aws ssm start-session`, AWS nối phiên của bạn với kết nối đi ra đó. SG app không có rule inbound nào ngoài cổng 3000 từ ALB, không có SSH key, mọi phiên được IAM kiểm quyền và CloudTrail ghi lại.

**AMI từ SSM public parameter.** AWS cập nhật parameter `/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64` mỗi khi ra AMI mới ([tài liệu AL2023](https://docs.aws.amazon.com/linux/al2023/ug/ec2.html), tra ngày 2026-12-22). Root đọc `insecure_value` để ID hiện rõ trong plan (ID AMI không phải bí mật). Mỗi AMI AL2023 bị deprecate sau 90 ngày, nên đọc parameter tốt hơn ghi cứng một ID. `t3` là x86_64, nên phải dùng parameter `x86_64`.

## Giải thích code

`envs/dev/main.tf`:

- `locals { tags = {...} }` có 5 tag; `providers.tf` dùng `default_tags { tags = local.tags }`. Provider block được đọc `local`, vì local không phụ thuộc resource nào.
- `module "compute"` nhận `module.network.private_subnet_ids`, `module.security.app_sg_id`, `module.app_iam.instance_profile_name`, `module.alb.target_group_arn`, `module.release.artifact_bucket`, `artifact_key`, `artifact_version`, `var.app_port`, `var.instance_type`, `var.asg_min_size`, `var.asg_max_size`, `local.tags`.

`modules/compute/main.tf`:

- `data "aws_ami" "this"` lọc theo `image-id`, để lấy `root_device_name` (test dùng `/dev/xvda`) và kích thước snapshot. Đoán sai tên ổ thì máy có thêm một ổ trống, còn ổ root vẫn giữ cài đặt của AMI (không mã hóa theo ý mình).
- `network_interfaces` có `associate_public_ip_address = false` và `security_groups`. Khi có khối này, SG phải nằm trong nó, không nằm ở `vpc_security_group_ids`.
- Precondition chặn plan khi `root_volume_size_gib` nhỏ hơn snapshot của AMI.

`envs/dev/tests/compute_wiring.tftest.hcl`:

- `override_data` thay SSM parameter (bucket, AMI) và `module.compute.data.aws_ami.this`, nên test không gọi AWS.
- Run `dev_compute` (plan): tên parameter AMI, `image_id`, tên ASG, `t3.micro`/2/4, instance profile, `local.tags`, tag của máy, và script khởi động chứa đúng `s3://<bucket>/<key>`, version, cổng, Region.
- Run `compute_uses_private_subnets_app_sg_and_target_group` dùng `command = apply`, vì ID và ARN chỉ có sau apply (mock tự điền), rồi so subnet của ASG với `private_subnet_ids`, SG của máy với `app_sg_id`, target group với `target_group_arn`.
- Run `root_passes_inputs_to_compute_module` đổi `environment`, `instance_type`, kích thước nhóm và `app_port`, để chứng minh root truyền biến chứ không ghi cứng giá trị của dev.

**Thử phá** (mỗi chỗ chạy `terraform test` trong `envs/dev`, rồi trả lại):

| Sửa tạm trong `envs/dev/main.tf` | Kết quả |
|---|---|
| `private_subnet_ids = module.network.public_subnet_ids` | Run `compute_uses_private_subnets_app_sg_and_target_group` fail: subnet của ASG khác `private_subnet_ids` |
| `instance_type = "t3.micro"` (ghi cứng thay cho biến) | Run `root_passes_inputs_to_compute_module` fail: `module.compute.instance_type is "t3.micro"` thay vì `t3.small` |

Cả hai lần: `Failure! 15 passed, 2 failed.`; trả lại code thì `Success! 17 passed, 0 failed.`

**Checkov.** Không có skip mới.

- `CKV_AWS_126` (detailed monitoring) chỉ áp cho `aws_instance`: `checkov -d . -c CKV_AWS_126` trong `modules/compute` không đánh giá resource nào. Launch template để `monitoring { enabled = false }` (basic monitoring miễn phí) mà không cần skip.
- `CKV2_AWS_5` của SG app: ADR 0007 hẹn thử lại sau Task 9. Agent gỡ tạm skip và quét ở gốc repo: Checkov vẫn báo `module.security.aws_security_group.app`, dù launch template đã dùng SG đó. Lý do giống SG của ALB: Checkov 3.4.15 không theo ID từ output của module này sang input của module khác. Skip giữ lại, lý do và ADR 0007 đã cập nhật.

## Câu hỏi phỏng vấn

1. **Vì sao ASG dùng `health_check_type = "ELB"` mà không dùng mặc định `EC2`?**
   Gợi ý: health check EC2 chỉ biết máy còn bật và qua status check của hypervisor. App chết, cài lỗi hay treo thì máy vẫn "healthy" theo EC2. Với ELB, ASG thay máy khi ALB thấy `/health` fail. Cần grace period đủ dài để máy kịp khởi động.

2. **Máy trong private subnet không có IP public và không mở cổng 22. Làm sao vào máy để sửa lỗi?**
   Gợi ý: Session Manager. SSM Agent tự kết nối đi ra (HTTPS 443, qua NAT hoặc VPC interface endpoint) tới dịch vụ SSM bằng credential của instance role; người dùng mở phiên qua API của AWS, được IAM kiểm quyền, CloudTrail ghi lại. Không có key SSH để mất, không có bastion để vá.

3. **`default_tags` có tới máy do Auto Scaling Group tạo không? Làm sao để chi phí máy vẫn nhóm theo tag?**
   Gợi ý: không, vì máy do ASG tạo chứ không phải Terraform. Dùng `tag_specifications` trong launch template cho `instance` và `volume` (hoặc `tag` có `propagate_at_launch = true` trong ASG). Giữ một map tag duy nhất trong root để hai nơi không lệch.

## Bài tự làm

1. Trong `modules/compute/main.tf`, tạm đổi `http_tokens = "required"` thành `"optional"`, chạy `terraform test` trong `modules/compute`. Run nào fail? Chạy thêm `checkov -d modules/compute` ở gốc repo: check nào báo? Trả lại như cũ.
2. Sau khi apply, trong phiên Session Manager chạy `curl -s http://169.254.169.254/latest/meta-data/instance-id`. Kết quả là gì, vì sao? Rồi lấy token: `TOKEN=$(curl -s -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 60")` và gọi lại với `-H "X-aws-ec2-metadata-token: $TOKEN"`.
3. Trên EC2 console, terminate một máy của `devop2-dev-app`. Gọi ALB liên tục bằng vòng `curl.exe` ở bước 3. Site có lúc nào lỗi không? Bao lâu thì ASG bật máy thay? (Task 10 làm bài này có đo đạc.)

## Báo lại cho agent

Dán vào chat (và vào `docs/evidence/task-09.md`), nhớ che account ID:

- Dòng `Plan: ...` và `Apply complete! ...`; output `asg_name`, `app_version`.
- Thời gian từ apply xong tới khi có 2 target healthy.
- Bảng của `describe-auto-scaling-groups`, `describe-target-health`, `describe-instances`, `describe-volumes`.
- 10 dòng JSON của vòng `curl.exe`.
- Kết quả trong phiên Session Manager: `systemctl status app`, `node-24 --version`, `/health`, các dòng `journalctl -t devop2-user-data` và `journalctl -u app` (cả sau `restart`).
- Dòng `Destroy complete! ...` và kết quả rỗng của `describe-instances`.
- Link PR có job `checks` xanh.
