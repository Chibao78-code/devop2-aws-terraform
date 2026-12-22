# Task 05: Security group cho load balancer và app

## Mục tiêu

Sau task này mạng dev có thêm 2 security group (SG), chưa gắn vào resource nào:

- `devop2-dev-alb` cho load balancer (Task 6): chỉ nhận TCP 80 từ Internet, và chỉ được gửi traffic tới SG của app, ở cổng app (3000).
- `devop2-dev-app` cho máy chạy app (Task 9): chỉ nhận cổng 3000 từ SG của load balancer, và chỉ được mở kết nối ra ngoài bằng TCP 443 (SSM, S3, `dnf`).
- Không rule nào mở cổng 22. Bạn vào máy bằng SSM Session Manager (Task 8, 9), không bằng SSH.

Đây là phần "server không lộ ra Internet, không mở SSH" của vấn đề 4 trong README.

## Agent đã tạo những file nào

| File | Dùng để |
|---|---|
| `modules/security/main.tf` | 2 SG (`aws_security_group.alb`, `aws_security_group.app`) không có rule inline, và 4 rule, mỗi rule một resource |
| `modules/security/variables.tf` | `name_prefix`, `vpc_id`, `app_port` (mặc định 3000; số nguyên 1–65535, khác 22) |
| `modules/security/outputs.tf` | `alb_sg_id`, `app_sg_id`, và `app_port` (cổng đọc từ rule, để test của root kiểm) |
| `modules/security/versions.tf`, `README.md` | Phiên bản Terraform và provider; mô tả module |
| `modules/security/tests/security.tftest.hcl` | 12 run: 8 run cấu hình đúng (gồm `app_port` tùy chọn 8080 và 2 giá trị biên 1, 65535) và 4 run `app_port` sai phải bị chặn (0, 65536, 3000.5, 22) |
| `envs/dev/main.tf`, `variables.tf`, `terraform.tfvars`, `outputs.tf` | Gọi module `security`; biến `app_port` không default, giá trị `3000` trong tfvars; output `alb_sg_id`, `app_sg_id` |
| `envs/dev/tests/dev.tftest.hcl` | Run `dev_security` và `root_passes_app_port_to_security_module`: root truyền đúng `app_port` vào module |
| `docs/adr/0007-checkov-exceptions.md` | 2 dòng mới: `CKV_AWS_260` và `CKV2_AWS_5` |

Khung bằng chứng `docs/evidence/task-05.md` do BA viết.

## Bạn cần làm

### Bước 1. Plan và apply

Điều kiện trước: có file `envs/dev/backend.hcl` chứa `bucket = "<tên state bucket>"` (Task 3, Bước 1; `docs/runbook.md`, mục "Backend configuration file"), và đã đăng nhập AWS.

```powershell
$env:AWS_PROFILE = "devop2"
aws sts get-caller-identity
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

`Arn` phải kết thúc bằng `user/devop2-admin`. Kết quả có account ID, đừng dán khi chưa che.

Kết quả mong đợi của `plan`:

| State của dev | Dòng `Plan:` mong đợi |
|---|---|
| Rỗng (cuối buổi Task 4 bạn đã gỡ môi trường) | `Plan: 26 to add, 0 to change, 0 to destroy.` |
| Còn 20 resource của Task 3 và 4 | `Plan: 6 to add, 0 to change, 0 to destroy.` |

26 = 20 resource của Task 3–4 + 6 resource mới: 2 security group và 4 rule. Agent đã kiểm con số 26 bằng `terraform test -verbose` (run `dev_network`, mock provider, state rỗng). Con số 6 là phép trừ 26 − 20, agent chưa chạy riêng trường hợp này; task này không sửa resource nào của module `network`, nên plan không có `to change`.

Trong plan, kiểm tra:

- `module.security.aws_security_group.alb` có `name = "devop2-dev-alb"`, `module.security.aws_security_group.app` có `name = "devop2-dev-app"`.
- `aws_vpc_security_group_ingress_rule.alb_http`: `cidr_ipv4 = "0.0.0.0/0"`, `from_port = 80`, `to_port = 80`.
- `aws_vpc_security_group_ingress_rule.app_from_alb` và `aws_vpc_security_group_egress_rule.alb_to_app`: `from_port = 3000`, `to_port = 3000`, `referenced_security_group_id = (known after apply)`, không có `cidr_ipv4`.
- `aws_vpc_security_group_egress_rule.app_https`: `cidr_ipv4 = "0.0.0.0/0"`, cổng 443.
- Không có dòng nào chứa `22` ở `from_port` hay `to_port`, và không có `ip_protocol = "-1"`.

Đọc xong thì apply đúng file plan. NAT gateway của Task 4 bắt đầu tính tiền từ lúc này:

```powershell
terraform apply tfplan
terraform output
```

`terraform output` có thêm `alb_sg_id` và `app_sg_id` dạng `sg-...` (không chứa account ID).

### Bước 2. Kiểm tra trên console

Làm theo `docs/evidence/task-05.md`, mục "Console checks". VPC console, **Security groups**, lọc theo VPC `devop2-dev-vpc`:

1. `devop2-dev-alb`, tab **Inbound rules**: đúng 1 rule, TCP 80, source `0.0.0.0/0`, description "HTTP from the internet". Tab **Outbound rules**: đúng 1 rule, TCP 3000, destination là `sg-...` của `devop2-dev-app`.
2. `devop2-dev-app`, tab **Inbound rules**: đúng 1 rule, TCP 3000, source là `sg-...` của `devop2-dev-alb`. Tab **Outbound rules**: đúng 1 rule, TCP 443 tới `0.0.0.0/0`.
3. Nhóm `default` (Name `devop2-dev-default-do-not-use`) vẫn không có rule nào.
4. Tab **Tags** của 2 SG có `Project = devop2`, `Environment = dev`, `ManagedBy = terraform`.

Ô **Owner** của SG hiện account ID; che đi khi chụp. Muốn dùng CLI (chỉ đọc, các trường trong `--query` không có account ID):

```powershell
aws ec2 describe-security-group-rules --region ap-southeast-1 --filters "Name=group-id,Values=<alb_sg_id>,<app_sg_id>" --query "SecurityGroupRules[].[GroupId,IsEgress,IpProtocol,FromPort,ToPort,CidrIpv4,ReferencedGroupInfo.GroupId,Description]" --output table
```

Kết quả mong đợi: 4 dòng, khớp 4 rule ở trên. Không còn rule `-1` tới `0.0.0.0/0` mà AWS tự thêm khi tạo SG, vì Terraform đã xóa nó (mục Khái niệm chính).

### Bước 3. Thử drift bằng tay (tùy chọn, làm trước khi gỡ)

1. Trên console, thêm vào `devop2-dev-app` một inbound rule TCP 22 từ IP của bạn.
2. Chạy `terraform plan`. Kết quả: `No changes.` Terraform không thấy rule này (mục Khái niệm chính).
3. Xóa rule đó trên console ngay sau khi xem.

### Bước 4. Gỡ môi trường cuối buổi

SG không tính tiền, nhưng NAT gateway và Elastic IP của Task 4 tính tiền theo giờ (0.064 USD/giờ, `docs/cost-estimate.md`).

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform destroy
```

Kết quả mong đợi: `Destroy complete! Resources: 26 destroyed.` Sau đó kiểm tra **NAT gateways** không còn cái nào Available và **Elastic IPs** không còn địa chỉ có tag `Project = devop2`.

### Bước 5. Pull request

Branch `task-05-security-groups` đã có commit của agent. Push theo thứ tự ở `docs/team.md` mục 4, mở PR có `Closes #<số issue của Task 5>`, job `checks` phải xanh, merge bằng **Create a merge commit**.

## Khái niệm chính

**Security group là gì.** Tường lửa ảo gắn vào network interface (của máy EC2, của load balancer). SG chỉ có rule cho phép (allow), không có rule chặn (deny). Không có rule nào khớp thì traffic bị bỏ. Mỗi SG có danh sách inbound (vào) và outbound (ra) riêng.

**SG là stateful.** SG ghi nhớ từng kết nối đã được cho phép. Phản hồi của một kết nối được phép luôn được đi ngược lại, không cần rule. Ví dụ: ALB nhận request ở cổng 80 nhờ rule inbound; câu trả lời gửi về trình duyệt đi qua mà không cần rule outbound tới `0.0.0.0/0`. Tương tự, máy app mở kết nối HTTPS ra ngoài nhờ rule outbound 443; dữ liệu trả về đi vào mà không cần rule inbound. Network ACL ở mức subnet thì stateless, phải có rule cho cả chiều về; dự án này để network ACL mặc định.

**Vì sao SG tham chiếu SG thay cho CIDR.** Rule `app_from_alb` có nguồn là `referenced_security_group_id = <SG của ALB>`, nghĩa là "mọi network interface đang gắn SG của ALB". Ba lý do:

- ALB tự mở rộng và đổi IP của các node bất cứ lúc nào. Rule theo IP sẽ sai khi IP đổi.
- Nếu dùng CIDR của public subnet (`10.10.0.0/24`), mọi thứ trong subnet đó đều vào được app: NAT gateway, hay một máy ai đó đặt nhầm vào public subnet. Tham chiếu SG thu hẹp nguồn xuống đúng load balancer, tức quyền tối thiểu.
- Rule tự đúng ở prod (`10.20.x.x`) mà không phải đổi gì.

Chiều ngược lại cũng vậy: `alb_to_app` chỉ cho ALB gửi tới SG của app, nên ALB không gửi được tới máy nào khác trong VPC.

**Không dùng rule inline.** `aws_security_group` có khối `ingress` và `egress` viết ngay trong resource. Tài liệu provider khuyên dùng resource riêng `aws_vpc_security_group_ingress_rule` và `aws_vpc_security_group_egress_rule`, và cảnh báo không trộn hai kiểu, vì chúng ghi đè rule của nhau ([tài liệu provider 6.75.0](https://raw.githubusercontent.com/hashicorp/terraform-provider-aws/v6.75.0/website/docs/r/vpc_security_group_ingress_rule.html.markdown)). Mỗi rule là một resource có ID riêng (`sgr-...`), có description và tag riêng, nên plan nói rõ rule nào đổi.

**Rule outbound mặc định bị xóa.** AWS tự thêm rule outbound "cho tất cả" khi tạo SG trong VPC. Khi tạo SG, Terraform xóa rule đó, nên SG chỉ còn đúng các rule trong code ([tài liệu provider 6.75.0](https://raw.githubusercontent.com/hashicorp/terraform-provider-aws/v6.75.0/website/docs/r/security_group.html.markdown), mục "NOTE on Egress rules"). Vì vậy máy app chỉ mở được kết nối ra ngoài bằng TCP 443; ALB chỉ gửi được tới SG của app.

**Rule thêm tay trên console không bị phát hiện là drift.** Terraform chỉ so sánh những object có trong state. Mỗi rule ở đây là một object riêng; rule bạn thêm trên console là một `sgr-...` mới mà Terraform không tạo và không biết, nên `terraform plan` báo `No changes`. Nếu dùng rule inline thì Terraform đọc cả danh sách rule của SG và sẽ thấy rule lạ; đổi lại, rule inline có các vấn đề ở mục trên. Hệ quả: drift detection ở Task 15 cũng không thấy rule thêm tay. Cách bù: chỉ thêm rule qua code và PR, kiểm tra tab rule trên console sau mỗi thay đổi, và dùng CloudTrail (sự kiện `AuthorizeSecurityGroupIngress`) để biết ai đã thêm rule.

**`description` của SG không sửa được.** API của EC2 không có lệnh đổi description của SG, nên đổi chữ này trong code làm Terraform xóa và tạo lại SG ([tài liệu provider](https://raw.githubusercontent.com/hashicorp/terraform-provider-aws/v6.75.0/website/docs/r/security_group.html.markdown), argument `description`). Khi SG đã gắn vào ALB và máy (Task 6, 9), việc này gây lỗi hoặc gián đoạn. Description của rule thì sửa tại chỗ được.

**Checkov `CKV_AWS_260` và `CKV2_AWS_5`.**

- `CKV_AWS_260` báo vì `alb_http` mở cổng 80 cho `0.0.0.0/0`. Đó là ý định: website công khai, HTTPS để Task 17. Skip có lý do trong resource và một dòng trong ADR 0007.
- `CKV2_AWS_5` đòi mỗi SG nối với một resource dùng nó, trong một danh sách loại resource như `aws_lb`, `aws_instance`, `aws_launch_template` ([định nghĩa check ở Checkov 3.4.15](https://raw.githubusercontent.com/bridgecrewio/checkov/3.4.15/checkov/terraform/checks/graph_checks/aws/SGAttachedToResource.yaml)). Rule resource không có trong danh sách. Ở Task 5 chưa có resource nào dùng 2 SG, nên không viết lại code được để check pass; check được skip đến Task 6 (ALB) và Task 9 (launch template).
- Agent đã chạy Checkov trên module khi chưa có skip nào: `Passed checks: 25, Failed checks: 3`, đúng 3 lỗi trên (`CKV_AWS_260` cho `alb_http`, `CKV2_AWS_5` cho 2 SG). Các check khác (description cho mọi rule `CKV_AWS_23`, không mở 22 `CKV_AWS_24`, không mở mọi cổng `CKV_AWS_277`, `CKV_AWS_382`) đều pass mà không cần skip.

## Giải thích code

`modules/security/main.tf`:

- Mỗi SG có `name` và tag `Name` là `<name_prefix>-alb` hoặc `<name_prefix>-app`, và một description riêng. Description chỉ dùng ký tự mà AWS cho phép trong description của SG (chữ, số, dấu cách và `._-:/()#,@[]+=&;{}!$*`, tối đa 255 ký tự, theo [API CreateSecurityGroup](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/API_CreateSecurityGroup.html)); không dùng dấu nháy.
- 4 rule, mỗi rule có `security_group_id` (SG chứa rule), `ip_protocol = "tcp"`, `from_port`, `to_port`, `description` và đúng một đích hoặc nguồn: `cidr_ipv4` hoặc `referenced_security_group_id`.
- `alb_to_app` và `app_from_alb` dùng `var.app_port`, nên đổi cổng app chỉ cần đổi một biến.

`modules/security/variables.tf`: `app_port` phải là số nguyên từ 1 đến 65535 (`floor(x) == x` chặn `3000.5`), và khác 22, vì cổng app đi vào cả 2 rule giữa ALB và app.

`modules/security/outputs.tf`: `app_port` đọc `from_port` của rule `app_from_alb`. Test của root chỉ đọc được output của module con, không đọc được resource bên trong, nên output này cho test ở `envs/dev` thấy cổng mà rule thật sự nhận (giống `private_subnet_cidr_blocks` ở Task 4).

`modules/security/tests/security.tftest.hcl`:

- Các run kiểm rule dùng `command = apply`, để mock provider sinh ID cho SG; nhờ đó test so được `referenced_security_group_id` với ID thật của SG kia.
- "Rule duy nhất" được kiểm bằng cách lọc cả 4 rule theo `security_group_id` và đếm. Test không liệt kê tự động được mọi resource của một loại, nên comment đầu file nhắc: thêm rule mới thì thêm vào các danh sách này.
- Assert "không có rule inline" đếm `ingress` và `egress` của SG. Mock provider để tập rỗng khi code không đặt gì.
- Assert "không cổng 22" kiểm cả khoảng cổng chứa 22 (ví dụ 0–1024), và bọc bằng `try(..., false)`: rule `-1` không có cổng (`null`), so sánh với `null` báo lỗi, nên `try` đổi thành `false` (fail rõ ràng).

`envs/dev/tests/dev.tftest.hcl`: run `dev_security` kiểm `var.app_port == 3000` và `module.security.app_port == var.app_port`. Mặc định của module cũng là 3000, nên run này không phân biệt được root có truyền biến hay không; run `root_passes_app_port_to_security_module` đặt `app_port = 8080` và đòi module nhận 8080.

**Thử phá** (mỗi lần một chỗ, chạy test, rồi trả lại):

| Sửa tạm | Kết quả |
|---|---|
| `app_from_alb` dùng `cidr_ipv4 = "10.10.0.0/16"` thay cho SG của ALB | Run `app_accepts_only_the_load_balancer` fail: `referenced_security_group_id is null`, `cidr_ipv4 is "10.10.0.0/16"` |
| `app_https` thành `ip_protocol = "-1"` (mọi giao thức, mọi cổng) | Run `egress_is_limited` và `no_ssh_and_no_all_traffic_rule` fail. Lần đầu, assert cổng 22 báo `argument must not be null` thay cho fail rõ ràng, nên agent thêm `try(..., false)` |
| Thêm khối `ingress` inline cổng 22 vào SG app | Run `security_groups` fail ở assert "không có rule inline". Assert cổng 22 không thấy rule này, vì nó chỉ duyệt 4 rule resource; hai assert bổ sung cho nhau |
| `envs/dev/main.tf`: bỏ dòng `app_port = var.app_port` | Run `root_passes_app_port_to_security_module` fail: actual `3000`, expected `8080` |

## Câu hỏi phỏng vấn

1. **SG stateful nghĩa là gì? Khác network ACL thế nào?**
   Gợi ý: SG nhớ kết nối, phản hồi tự được phép; chỉ có rule allow; gắn vào network interface. Network ACL stateless, có allow và deny, gắn vào subnet, xét rule theo số thứ tự, phải mở cả chiều về (cổng ephemeral).

2. **Vì sao app SG nhận traffic từ SG của ALB chứ không từ CIDR của public subnet?**
   Gợi ý: IP của node ALB thay đổi; CIDR cho cả subnet vào (NAT, máy đặt nhầm); tham chiếu SG là quyền tối thiểu và không phụ thuộc dải IP của môi trường.

3. **Ai đó thêm rule mở cổng 22 trên console. Terraform có phát hiện không? Bạn làm gì?**
   Gợi ý: với rule là resource riêng thì không, vì Terraform không quản lý object đó. Phát hiện bằng CloudTrail (`AuthorizeSecurityGroupIngress`), AWS Config, hoặc kiểm tra console; xóa rule; đưa mọi thay đổi qua PR. Rule inline thì plan thấy, nhưng có nhược điểm ghi đè.

4. **Không có SSH thì vào máy bằng cách nào?**
   Gợi ý: SSM Session Manager. Agent trên máy mở kết nối HTTPS ra ngoài tới SSM (vì vậy cần egress 443 và NAT), không cần cổng inbound, không cần key pair, quyền do IAM quản lý và phiên có thể ghi log.

5. **Vì sao đổi description của SG lại nguy hiểm?**
   Gợi ý: không có API sửa, Terraform phải thay SG. SG đang gắn vào ALB hay máy thì việc thay gây lỗi hoặc gián đoạn; nên chọn description từ đầu, thông tin hay đổi để trong tag.

## Bài tự làm

1. Trong `envs/dev/terraform.tfvars`, tạm đổi `app_port = 22`, chạy `terraform test` trong `envs/dev`. Đọc thông báo validation. Trả lại `3000`.
2. Viết thêm một run trong `modules/security/tests/security.tftest.hcl` kiểm cả 2 SG có tag `Name` bắt đầu bằng `var.name_prefix`. Làm theo TDD: viết assert sai trước để thấy fail.
3. Sau khi apply (trước khi gỡ): làm Bước 3 ở trên, rồi tìm sự kiện `AuthorizeSecurityGroupIngress` trong CloudTrail, **Event history**. Ai thêm rule, lúc nào?

## Báo lại cho agent

Dán vào chat (và vào `docs/evidence/task-05.md`), nhớ che account ID:

- Dòng `Plan: ...`, `Apply complete! ...` và output của `terraform output`.
- Ảnh hoặc output CLI của Bước 2.
- Dòng `Destroy complete! ...`.
- Link PR có job `checks` xanh.
