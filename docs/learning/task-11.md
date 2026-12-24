# Task 11: Môi trường prod từ cùng module

## Mục tiêu

Sau task này repo có môi trường thứ hai, `envs/prod`, dựng từ **đúng các file gốc của `envs/dev`**:

- `main.tf`, `variables.tf`, `outputs.tf`, `providers.tf` giống dev từng byte.
- `terraform.tf` chỉ khác dòng `key` của backend: prod lưu state ở object `prod/...` trong cùng state bucket, dev ở `dev/...`.
- Mọi khác biệt giữa hai môi trường nằm trong `terraform.tfvars`: dải IP `10.20.0.0/16`, mỗi AZ một NAT gateway, `t3.small`, nhóm 2 đến 6 máy, ngưỡng scale 500 request mỗi máy mỗi phút, ALB bật deletion protection.
- Bước mới "compare envs (dev, prod)" trong `scripts/check.ps1` (TL viết) báo FAIL khi file gốc của hai thư mục khác nhau.
- Runbook có mục "Tear down prod (Task 11)": tắt deletion protection bằng `-var`, gỡ prod, kiểm không còn gì.

Task này giải quyết vấn đề 6 trong `README.md` (không có chỗ thử thay đổi an toàn): một thay đổi phải chạy ở dev trước, rồi mới tới prod, vì hai môi trường cùng code. Nó cũng góp vào vấn đề 1: prod có NAT gateway ở cả hai AZ, nên một AZ hỏng không cắt Internet của AZ còn lại.

Phần sửa từ QA Task 10 cũng nằm trên branch này:

- R10-01: hai phần trăm của instance refresh thành biến của module compute (`refresh_min_healthy_percentage` mặc định 100, `refresh_max_healthy_percentage` mặc định 200), có validation 0–100 và 100–200; precondition kiểm thêm `min <= 100` và hiệu không quá 100. Root không truyền hai biến này, nên dev và prod vẫn dùng 100/200.
- R10-03: `scripts/loadtest.js` chỉ nhận `RATE` là số nguyên dương viết bằng chữ số (`5`, `40`); `2.5`, `0`, `-3`, `+3`, `1e2`, `03`, chuỗi rỗng đều bị từ chối với thông báo rõ.
- R10-06: mọi lệnh AWS CLI trong mục "Incident drills" có `--region ap-southeast-1`; diễn tập 1 có hai cách ngang hàng: CLI (cách A) và console (cách B).

## Agent đã tạo những file nào

| File | Dùng để |
|---|---|
| `envs/prod/main.tf`, `variables.tf`, `outputs.tf`, `providers.tf` | Bản chép của dev, giống từng byte |
| `envs/prod/terraform.tf` | Như dev, chỉ khác `key` của backend |
| `envs/prod/terraform.tfvars` | Đầu vào của prod theo `docs/conventions.md` |
| `envs/prod/.terraform.lock.hcl` | Khóa `hashicorp/aws` 6.75.0 và `hashicorp/archive` 2.8.1 cho `windows_amd64` và `linux_amd64`; giống hệt file của dev |
| `envs/prod/tests/prod.tftest.hcl` | 6 run kiểm đầu vào của prod qua output của module |
| `envs/dev/main.tf` | Sửa comment đầu file và ví dụ tên cho trung lập (cả hai môi trường) |
| `modules/network/main.tf`, `README.md`; `docs/adr/0007-checkov-exceptions.md` | Skip `CKV2_AWS_19` (báo nhầm khi có 2 NAT gateway) |
| `modules/compute/main.tf`, `variables.tf`, `README.md`, `tests/refresh_percentages.tftest.hcl` | R10-01 |
| `scripts/loadtest.js`, `app/test/qa-task10-loadtest.test.js` | R10-03 |
| `docs/runbook.md` | R10-06; mục "Tear down prod (Task 11)" |

Kết quả test: `envs/prod` ra `Success! 6 passed, 0 failed.`; `envs/dev` vẫn `Success! 20 passed, 0 failed.` với file gốc dùng chung; `modules/compute` ra `Success! 82 passed, 0 failed.` (thêm 7 run của R10-01).

## Bạn cần làm

Điều kiện trước: đăng nhập AWS (`aws login --profile devop2`); `bootstrap/` đã có artifacts bucket và SSM parameter `/devop2/artifacts-bucket-name` (Task 7), vì plan của prod đọc parameter này; quota vCPU `L-1216C47A` đủ cho prod (mục "Chi phí" bên dưới). Làm trên branch `task-11-prod`, để số trong note này khớp với code.

### Bước 1. Plan và apply

Tạo `envs/prod/backend.hcl` với cùng tên state bucket như `envs/dev/backend.hcl` (runbook, mục "Backend configuration file"). File này nằm trong `.gitignore`.

```powershell
$env:AWS_PROFILE = "devop2"
$bucket = terraform "-chdir=C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap" output -raw state_bucket_name
Set-Content -Path "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\prod\backend.hcl" -Value "bucket = `"$bucket`"" -Encoding ascii
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\prod"
git status app
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

Mong đợi, khi state của prod rỗng (lần đầu): `Plan: 41 to add, 0 to change, 0 to destroy.` Agent đo số này bằng mock provider: một file test nháp chỉ có 1 run `command = plan`, output ghi ra file trong `envs/prod/build/` rồi đọc dòng `Plan:`. 41 = 39 của dev (Task 10) + 1 Elastic IP + 1 NAT gateway của AZ thứ hai. Thấy số khác thì dừng và gửi plan cho team.

Trong plan, kiểm tra:

- `module.network.aws_vpc.this`: `cidr_block = "10.20.0.0/16"`.
- `module.network.aws_nat_gateway.this["ap-southeast-1a"]` và `["ap-southeast-1b"]`: hai NAT gateway, mỗi cái một `aws_eip.nat` cùng khóa AZ.
- `module.alb.aws_lb.this`: `name = "devop2-prod-alb"`, `enable_deletion_protection = true`.
- `module.compute.aws_launch_template.this`: `instance_type = "t3.small"`; `module.compute.aws_autoscaling_group.this`: `min_size = 2`, `max_size = 6`; `module.compute.aws_autoscaling_policy.this`: `target_value = 500`.
- Output `artifact_key = "app/prod/app-<12 ký tự hex>.zip"`.

Lưu dòng `Plan:` vào `docs/evidence/task-11.md` (bằng chứng prod ra từ cùng code). Rồi deploy ngắn:

```powershell
terraform apply tfplan
```

Chờ 2 target `healthy` như bước 2 của Task 9 (đổi `devop2-dev-app` thành `devop2-prod-app`). Kiểm tra trên console:

- VPC: `devop2-prod-vpc` có CIDR `10.20.0.0/16`; **NAT gateways** có 2 cái, mỗi public subnet một cái; mỗi private route table gửi `0.0.0.0/0` tới NAT gateway **cùng AZ** (route table `...-private-ap-southeast-1a` tới NAT ở `1a`, tương tự `1b`).
- EC2: 2 máy `t3.small`; load balancer `devop2-prod-alb`, tab **Attributes**, "Deletion protection" bật.
- `curl.exe -s "http://$(terraform output -raw alb_dns_name)/"` trả JSON có `version`.

**Deploy ngắn rồi gỡ ngay.** Chi phí khi prod chạy: khoảng 0.22 USD mỗi giờ, gần gấp đôi dev (khoảng 0.13 USD/giờ). Cách tính từ đơn giá ở `docs/cost-estimate.md` mục 1 (tra ngày 2026-12-17): 2 NAT × 0.059 + 2 IP của NAT × 0.005 + ALB 0.0252 + 2 IP của ALB × 0.005 + 2 máy t3.small × 0.0264 + 2 ổ gp3 8 GB (khoảng 0.002) ≈ 0.218 USD/giờ, chưa tính LCU của ALB và phí xử lý dữ liệu của NAT. Một buổi 1 giờ khoảng 0.22 USD.

**Quota.** Mỗi t3.small có 2 vCPU (cần kiểm chứng bằng `aws ec2 describe-instance-types --instance-types t3.small --query "InstanceTypes[0].VCpuInfo.DefaultVCpus" --region ap-southeast-1`). 2 máy cần 4 vCPU; instance refresh khi nhóm đang ở 6 máy có thể cần tới 12 máy, tức 24 vCPU. Buổi này không cần refresh, nên quota từ 4 vCPU trở lên là đủ để deploy.

### Bước 2. Gỡ prod

Làm theo `docs/runbook.md`, mục "Tear down prod (Task 11)":

1. `terraform plan -var="alb_deletion_protection=false" -out=tfplan`. Mong đợi: `Plan: 0 to add, 1 to change, 0 to destroy.`, chỉ `module.alb.aws_lb.this` đổi tại chỗ `enable_deletion_protection = true -> false`. Rồi `terraform apply tfplan`.
2. Kiểm trên console: deletion protection của `devop2-prod-alb` đã tắt.
3. `terraform destroy -var="alb_deletion_protection=false"`. Mong đợi: `Plan: 0 to add, 0 to change, 41 to destroy.` và `Destroy complete! Resources: 41 destroyed.` (suy ra từ 41 resource đo được ở bước 1).
4. Chạy 4 lệnh kiểm tra chỉ đọc trong runbook: không còn load balancer, NAT gateway (trừ trạng thái `deleted`), Elastic IP hay máy nào có tag `Environment = prod`.

## Khái niệm chính

**Một bộ file gốc, hai `terraform.tfvars`.** Cách cũ hay gặp là chép thư mục dev sang prod rồi sửa dần. Sau vài tháng hai thư mục lệch nhau: prod có resource dev không có, và thay đổi thử ở dev không còn nói gì về prod. Ở đây logic (module nào, nối với nhau thế nào) nằm trong các file `.tf` dùng chung; đầu vào (dải IP, cỡ máy, số NAT) nằm trong `terraform.tfvars` riêng của từng thư mục. Terraform tự đọc `terraform.tfvars` trong thư mục đang chạy, nên `terraform plan` trong `envs/prod` dùng giá trị prod mà không cần flag. Mỗi thư mục có state riêng (key `dev/...` và `prod/...`), nên plan hay gỡ dev không đụng tới prod.

Hai cách khác cho cùng mục tiêu, không dùng trong dự án:

- **Terraform workspaces**: một thư mục, nhiều state, chọn bằng `terraform workspace select prod`. Ít file hơn, nhưng dễ chạy nhầm workspace, và backend phải giống nhau cho mọi workspace.
- **Terragrunt**: công cụ bọc Terraform, sinh cấu hình backend và đầu vào cho từng môi trường. Hợp khi có nhiều môi trường và nhiều tài khoản; với 2 môi trường thì thêm một công cụ phải học.

**Bước compare chứng minh gì, không chứng minh gì.** Bước "compare envs (dev, prod)" chứng minh prod không có logic riêng: cùng tên file `.tf`, cùng nội dung (bỏ qua CR/LF), chỉ dòng `key` của `terraform.tf` được khác. Agent thử phá: đổi một comment trong `envs/prod/main.tf`, chạy `check.ps1`, được:

```text
==> compare envs (dev, prod)
  main.tf differs between envs/dev and envs/prod
...
FAIL  compare envs (dev, prod)
```

rồi trả lại như cũ. Bước này **không** so `terraform.tfvars`, lock file, `backend.hcl` hay `tests/`. Nó không biết prod có đúng 10.20.0.0/16, 2 NAT hay `t3.small` không; việc đó do `envs/prod/tests/prod.tftest.hcl` kiểm. Nó cũng không chứng minh thay đổi đã chạy ở dev trước: dev và prod cùng code trên branch, nhưng thứ tự deploy là quy trình (Task 14 thêm cổng duyệt cho prod). Và hai môi trường cùng code vẫn có thể khác nhau trên AWS nếu ai đó sửa tay trên console (drift, Task 15).

**Vì sao prod có 2 NAT gateway.** NAT gateway kiểu zonal chỉ nằm trong một AZ. Với 1 NAT (dev), private subnet ở `1b` ra Internet qua NAT ở `1a`; nếu `1a` hỏng, máy ở `1b` vẫn chạy nhưng không cài gói, không tải được bản release qua NAT và Session Manager mất kết nối. Mỗi AZ một NAT (prod) thì mỗi AZ tự ra Internet, và route table private của mỗi AZ trỏ tới NAT cùng AZ, nên một AZ hỏng chỉ ảnh hưởng AZ đó. Giá: thêm 0.059 + 0.005 USD mỗi giờ cho NAT thứ hai và IP của nó. Lựa chọn và phương án NAT regional nằm trong ADR 0003.

**Deletion protection và thứ tự gỡ.** Khi `enable_deletion_protection = true`, API của AWS từ chối xóa load balancer. `terraform destroy` xóa theo thứ tự phụ thuộc, nên nó có thể đã xóa vài resource rồi mới tới ALB và báo lỗi, để lại môi trường gỡ dở mà ALB vẫn tính tiền. Vì vậy runbook tắt protection trước bằng một lần deploy riêng (đúng 1 thay đổi), rồi mới gỡ.

**`-var` ghi đè `terraform.tfvars`.** Terraform đọc giá trị biến theo thứ tự: biến môi trường `TF_VAR_*`, `terraform.tfvars`, `terraform.tfvars.json`, các file `*.auto.tfvars`, rồi `-var` và `-var-file` trên dòng lệnh; giá trị đọc sau thắng ([tài liệu Terraform](https://developer.hashicorp.com/terraform/language/values/variables#variable-definition-precedence)). `-var="alb_deletion_protection=false"` chỉ có tác dụng cho lệnh đó, không sửa file. Lần deploy prod sau, không có `-var`, protection bật lại. Lệnh gỡ cũng dùng cùng `-var`, để cấu hình khớp với AWS lúc đó (protection đã tắt). Lệnh gỡ chỉ xóa, không bật lại protection, nên `-var` ở đây là để plan không hiện khác biệt nào trên ALB trước khi xóa.

## Giải thích code

`envs/prod/terraform.tf` (khác dev đúng một dòng):

```hcl
backend "s3" {
  key          = "prod/terraform.tfstate"
  region       = "ap-southeast-1"
  use_lockfile = true
}
```

Backend vẫn là cấu hình từng phần: tên bucket đến từ `backend.hcl` lúc `terraform init`, như dev. Khối này không có `encrypt` (cập nhật sau rà soát ngày 2026-12-24): state bucket tự mã hóa bằng SSE-KMS với key `aws/s3`, còn `encrypt = true` mà không có `kms_key_id` sẽ làm Terraform gửi `AES256` và ghi đè cách mã hóa đó (ADR 0002, mục "Update 2026-12-24").

`envs/prod/terraform.tfvars`: các giá trị khác dev là `environment = "prod"`, dải IP `10.20.x`, `single_nat_gateway = false`, `alb_deletion_protection = true`, `instance_type = "t3.small"`, `asg_max_size = 6`, `requests_per_target = 500`. `region`, `owner`, `repository_url`, `azs`, `app_port`, `asg_min_size` giống dev.

Tên resource và đường dẫn không có chữ `dev` cố định: tên lấy từ `local.name_prefix = "devop2-${var.environment}"`, đường dẫn zip từ `path.root` (`${path.root}/build`). Đầu file `main.tf` của cả hai môi trường đã sửa comment thành trung lập ("envs/dev and envs/prod use these same files").

`envs/prod/tests/prod.tftest.hcl` chỉ đọc output của module, vì test ở root không đọc được resource bên trong module (R4-01):

| Run | Kiểm |
|---|---|
| `prod_network` | `environment`, region và AZ; `module.network.vpc_cidr` là `10.20.0.0/16`; CIDR public và private đọc từ subnet; `single_nat_gateway = false`; 2 NAT gateway và 2 private route table |
| `prod_nat_gateways_are_two_different_gateways` | `command = apply` với mock: 2 ID NAT khác nhau, tức 2 gateway chứ không phải 1 gateway lặp lại. Việc mỗi route table trỏ NAT cùng AZ nằm trong module, do run `nat_per_az` của `modules/network` kiểm |
| `prod_alb` | `module.alb.deletion_protection == true`; cổng 3000 ở target group và SG |
| `prod_compute` | `t3.small`, min 2, max 6, target 500, đọc từ launch template, ASG và policy |
| `prod_release_and_role` | `artifact_key` dạng `app/prod/app-<12 hex>.zip`; role chỉ đọc `arn:aws:s3:::<bucket>/app/prod/*`; user data tải đúng bản prod |
| `prod_names_and_tags` | `local.name_prefix == "devop2-prod"`; ASG, role, instance profile là `devop2-prod-app`, policy `devop2-prod-app-requests-per-target`; tag `Environment = prod`, `Name = devop2-prod-app` trên máy |

Test của dev (`compute_wiring.tftest.hcl`, run `dev_compute`) vẫn kiểm `t3.micro`, 2, 4 và 60 qua cùng các output của module compute.

**Thử phá** (rồi trả lại như cũ):

| Sửa tạm | Kết quả |
|---|---|
| `envs/prod/terraform.tfvars`: `single_nat_gateway = true`, `alb_deletion_protection = false`, `instance_type = "t3.micro"` | `Failure! 2 passed, 4 failed.`: fail ở `prod_network`, `prod_nat_gateways_are_two_different_gateways`, `prod_alb`, `prod_compute` |
| `envs/prod/main.tf`: đổi một comment | `check.ps1` dừng ở bước đầu: `FAIL  compare envs (dev, prod)`, dòng `main.tf differs between envs/dev and envs/prod` |
| `modules/compute/variables.tf`: bỏ điều kiện `<= 100` của `refresh_min_healthy_percentage` | Run `rejects_min_healthy_percentage_above_100` fail: precondition chặn 110 ở resource, không phải ở biến như test đòi |

**Checkov.** Prod làm lộ một báo nhầm: `CKV2_AWS_19` (Elastic IP phải gắn vào EC2) fail cho một trong hai `aws_eip.nat` của prod, lúc `ap-southeast-1a`, lúc `ap-southeast-1b`. Định nghĩa của check chấp nhận Elastic IP nối với `aws_nat_gateway`, và cả hai đều là `allocation_id` của NAT gateway cùng AZ; Checkov 3.4.15 chỉ nối được một khi `for_each` có 2 khóa. Agent thử viết lại NAT gateway với `for_each = toset(local.nat_azs)` và `aws_eip.nat[each.key].id`: prod pass nhưng dev và module fail, nên trả lại như cũ và thêm skip `# checkov:skip=CKV2_AWS_19: ...` trên `aws_eip.nat`, kèm một dòng trong ADR 0007. Kết quả `checkov --config-file .checkov.yaml`: `Passed checks: 101, Failed checks: 0, Skipped checks: 25` (Task 10: 101/0/18; số skip tăng vì Checkov quét module qua cả root prod, và có skip mới). `CKV_AWS_150` (deletion protection) vẫn skip trong `modules/alb`; skip đó áp cho cả hai root.

## Câu hỏi phỏng vấn

1. **Làm sao bảo đảm prod không có logic riêng so với dev?**
   Gợi ý: logic trong module và file gốc dùng chung, khác biệt chỉ ở `terraform.tfvars` và key của backend. Một bước CI so file gốc của hai thư mục và fail khi khác. Thêm test cho từng môi trường để kiểm đầu vào. Nói rõ giới hạn: bước so không kiểm giá trị đầu vào, không chống drift trên console; cần drift detection và quy trình deploy dev trước, prod sau có duyệt.

2. **Workspaces, thư mục riêng hay Terragrunt cho nhiều môi trường?**
   Gợi ý: workspaces gọn nhưng dễ chạy nhầm, mọi workspace chung backend và chung quyền. Thư mục riêng rõ ràng, mỗi môi trường có backend, quyền CI và lock file riêng, đổi lại có file lặp (ở đây có bước so để chống lệch). Terragrunt bớt lặp khi có nhiều môi trường hay nhiều tài khoản, đổi lại thêm một công cụ.

3. **Vì sao bật deletion protection ở prod mà không ở dev, và nó ảnh hưởng gì tới việc gỡ môi trường?**
   Gợi ý: prod là thứ khách dùng, một lần gỡ nhầm làm sập site; protection buộc phải có một bước tắt riêng, có chủ đích. Dev gỡ mỗi buổi để tiết kiệm. Khi gỡ prod: tắt bằng `-var` và một lần deploy chỉ 1 thay đổi, kiểm, rồi gỡ với cùng `-var`; không thì destroy dừng giữa chừng ở ALB.

## Bài tự làm

1. Thêm tạm một output mới chỉ vào `envs/dev/outputs.tf` rồi chạy `powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1 -SkipTflint -SkipCheckov`. Bước nào fail, thông báo là gì? Làm sao thêm output đó cho đúng quy trình? Trả lại như cũ.
2. Trong `envs/prod`, chạy `terraform plan -var="requests_per_target=100"` (cần đăng nhập AWS). Chỉ resource nào đổi? Vì sao launch template và ASG không đổi?
3. Đọc ADR 0003. Nếu dùng NAT gateway regional thay cho 2 NAT zonal ở prod, `terraform.tfvars` và module network phải đổi gì? Bước compare có còn pass không?

## Báo lại cho agent

Dán vào chat (và vào `docs/evidence/task-11.md`), nhớ che account ID:

- Dòng `Plan: ...` của bước 1 (để so với `41 to add`) và `Apply complete! ...`.
- Ảnh hoặc mô tả console: VPC `10.20.0.0/16`; 2 NAT gateway; route của từng private route table tới NAT cùng AZ; 2 máy `t3.small`; deletion protection của `devop2-prod-alb` bật.
- Dòng `Plan:` của lệnh tắt protection (để so với `0 to add, 1 to change, 0 to destroy`).
- Dòng `Destroy complete! ...` và kết quả của 4 lệnh kiểm tra trong runbook (lệnh đầu báo `LoadBalancerNotFound`, 3 lệnh sau không in gì).
- Số vCPU của t3.small, nếu bạn đã kiểm.
- Link PR có job `checks` xanh.
