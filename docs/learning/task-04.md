# Task 04: Network phần 2 (private subnet, NAT gateway, S3 gateway endpoint)

## Mục tiêu

Sau task này mạng dev có thêm:

- 2 private subnet (`10.10.10.0/24` ở `ap-southeast-1a`, `10.10.11.0/24` ở `ap-southeast-1b`). Máy chạy app ở Task 9 sẽ nằm ở đây, không có IP public.
- 1 NAT gateway ở public subnet của `ap-southeast-1a`, dùng chung cho cả 2 private subnet. Máy trong private subnet mở được kết nối ra Internet (cài gói, Session Manager), nhưng không ai từ Internet mở được kết nối vào máy.
- 1 S3 gateway endpoint gắn vào 2 route table private. Máy tải bản release từ S3 (Task 7, 9) đi qua endpoint miễn phí, không qua NAT.
- Module `network` hỗ trợ cả kiểu "mỗi AZ 1 NAT" cho prod (Task 11), đã có test.

## Agent đã tạo những file nào

| File | Dùng để |
|---|---|
| `modules/network/main.tf` | Thêm private subnet, Elastic IP, NAT gateway, route table private, route `0.0.0.0/0` tới NAT, association, S3 gateway endpoint, data source `aws_region` |
| `modules/network/variables.tf` | Biến `private_subnet_cidrs` và `single_nat_gateway` (mặc định `true`); validation cho mọi CIDR: IPv4, viết bằng địa chỉ mạng, nằm trong VPC, không chồng nhau |
| `modules/network/outputs.tf` | Output `private_subnet_ids`, `private_route_table_ids`, `nat_gateway_ids`, `s3_endpoint_id`, `public_subnet_cidr_blocks`, `private_subnet_cidr_blocks` |
| `modules/network/README.md` | Cập nhật bảng resource, inputs, outputs, ví dụ, chi phí, danh sách test |
| `modules/network/tests/network.tftest.hcl` | 27 run: 7 run cấu hình đúng (`public_network`, `private_subnets`, `single_nat`, `s3_endpoint`, `nat_per_az`, `cidr_block_outputs_follow_azs_order`, `accepts_smallest_subnets`) và 20 run đầu vào sai phải bị chặn |
| `envs/dev/variables.tf`, `terraform.tfvars` | Biến mới cho dev, giá trị theo bảng IP trong `docs/conventions.md`, `single_nat_gateway = true` |
| `envs/dev/main.tf`, `outputs.tf` | Truyền 2 biến mới vào module, đưa 4 output mới ra root |
| `envs/dev/tests/dev.tftest.hcl` | Kiểm tra dev dùng đúng CIDR private, 1 NAT, 2 private subnet, và CIDR mà các subnet trong module thật sự nhận |
| `docs/adr/0003-nat-gateway-layout.md` | Quyết định: dev 1 NAT, prod mỗi AZ 1 NAT; các phương án đã cân nhắc |
| `docs/learning/task-04.md` | File này |

Khung bằng chứng `docs/evidence/task-04.md` do BA viết. Tester thêm 3 file test: `modules/network/tests/nat_layout_edge_cases.tftest.hcl` (3 AZ, đổi thứ tự AZ, đổi kiểu NAT), `modules/network/tests/subnet_cidr_edge_cases.tftest.hcl` (QA vòng 2: các khối CIDR sát nhau, chồng một phần, bằng hoặc lớn hơn VPC, khối đầu và cuối của dải VPC, bảng IP của prod, thứ tự Terraform báo lỗi đầu vào) và `envs/dev/tests/nat_layout_wiring.tftest.hcl` (root có truyền `single_nat_gateway` vào module). Lock file của `envs/dev` không đổi, vì task này không thêm provider mới.

## Bạn cần làm

### Bước 1. Plan và apply

Điều kiện trước: đã xong Task 3, Bước 1 (file `envs/dev/backend.hcl` có tên state bucket), và đã đăng nhập AWS (`docs/runbook.md`, mục "Sign in to AWS from the command line").

```powershell
$env:AWS_PROFILE = "devop2"
aws sts get-caller-identity
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

`Arn` trong kết quả của `aws sts get-caller-identity` phải kết thúc bằng `user/devop2-admin`. Kết quả này có `Account` (account ID), nên đừng dán vào chat hay evidence khi chưa che.

Kết quả mong đợi của `plan` phụ thuộc vào state của dev:

| State của dev | Dòng `Plan:` mong đợi |
|---|---|
| Rỗng: chưa từng apply, hoặc đã gỡ môi trường Task 3 | `Plan: 20 to add, 0 to change, 0 to destroy.` |
| Còn 9 resource của Task 3 | `Plan: 11 to add, 0 to change, 0 to destroy.` |

11 resource mới gồm: 2 private subnet, 1 Elastic IP, 1 NAT gateway, 2 route table private, 2 route `0.0.0.0/0`, 2 route table association, 1 S3 endpoint. Cộng 9 resource của Task 3 là 20. Data source `aws_region` chỉ đọc, không tính vào plan.

Agent đã kiểm tra hai con số này bằng `terraform test -verbose` với mock provider: run `dev_network` (state rỗng) in `20 to add`. Với trường hợp thứ hai, agent dùng một file test tạm: run đầu tạo đúng 9 resource của Task 3 trong state giả lập, run sau plan toàn bộ cấu hình và in `11 to add, 0 to change, 0 to destroy`. File tạm không được commit.

Nếu plan có `to change` hoặc `to destroy` khác 0, dừng lại và gửi plan cho agent: có thể ai đó đã sửa mạng dev trên console.

Trong plan, kiểm tra:

- Chỉ có `aws_nat_gateway.this["ap-southeast-1a"]`, không có NAT cho `ap-southeast-1b`.
- Hai `aws_subnet.private` có `map_public_ip_on_launch = false` và tag `Tier = "private"`.
- `aws_vpc_endpoint.s3` có `service_name = "com.amazonaws.ap-southeast-1.s3"` và `vpc_endpoint_type = "Gateway"`.
- Tên resource bắt đầu bằng `devop2-dev-`.

Đọc xong thì apply đúng file plan vừa đọc. Từ lúc này NAT gateway bắt đầu tính tiền (Bước 3):

```powershell
terraform apply tfplan
terraform output
```

Tạo NAT gateway mất vài phút; Terraform chờ đến khi NAT ở trạng thái Available. Kết quả mong đợi của `terraform output`: `nat_gateway_ids` có 1 ID dạng `nat-...`, `private_subnet_ids` có 2 ID `subnet-...`, `private_route_table_ids` có 2 ID `rtb-...`, `s3_endpoint_id` có dạng `vpce-...`. Các ID này không chứa account ID.

### Bước 2. Kiểm tra trên console

Làm theo danh sách trong `docs/evidence/task-04.md`, mục "Console checks". Trên VPC console:

1. **Subnets**: `devop2-dev-private-ap-southeast-1a` (`10.10.10.0/24`) và `devop2-dev-private-ap-southeast-1b` (`10.10.11.0/24`), tag `Tier = private`, **Auto-assign public IPv4 address** là **No**.
2. **NAT gateways**: `devop2-dev-nat-ap-southeast-1a` ở trạng thái **Available**, **Connectivity type** là **Public**, nằm trong subnet `devop2-dev-public-ap-southeast-1a` (`10.10.0.0/24`), có Elastic IP.
3. **Route tables**: chọn lần lượt `devop2-dev-private-ap-southeast-1a` và `devop2-dev-private-ap-southeast-1b`.
   - Tab **Subnet associations**: mỗi bảng gắn với private subnet cùng AZ.
   - Tab **Routes**: `10.10.0.0/16` tới `local`, `0.0.0.0/0` tới cùng một `nat-...` ở cả hai bảng, và prefix list `pl-...` tới `vpce-...`. Không có route nào tới `igw-...`.
4. **Endpoints**: `devop2-dev-s3`, service name `com.amazonaws.ap-southeast-1.s3`, type **Gateway**. Tab **Route tables** chỉ có 2 route table private.
5. Tab **Tags** của private subnet, route table private, NAT gateway, Elastic IP và endpoint có `Project = devop2`, `Environment = dev`, `ManagedBy = terraform`.

Muốn dùng CLI thay cho ảnh chụp thì chạy các lệnh chỉ đọc sau. Các trường được chọn trong `--query` không có account ID; nếu bỏ `--query`, output sẽ có `OwnerId` và ARN chứa account ID, phải che trước khi dán vào evidence.

```powershell
aws ec2 describe-route-tables --region ap-southeast-1 --filters "Name=tag:Name,Values=devop2-dev-private-ap-southeast-1a,devop2-dev-private-ap-southeast-1b" --query "RouteTables[].Routes[]" --output table
aws ec2 describe-nat-gateways --region ap-southeast-1 --filter "Name=tag:Name,Values=devop2-dev-nat-ap-southeast-1a" --query "NatGateways[].[NatGatewayId,State,ConnectivityType,SubnetId]" --output table
aws ec2 describe-vpc-endpoints --region ap-southeast-1 --filters "Name=tag:Name,Values=devop2-dev-s3" --query "VpcEndpoints[].[VpcEndpointId,VpcEndpointType,ServiceName,State,RouteTableIds]" --output json
```

Lưu ý: `describe-nat-gateways` dùng `--filter` (số ít), hai lệnh kia dùng `--filters` ([tài liệu AWS CLI](https://docs.aws.amazon.com/cli/latest/reference/ec2/describe-nat-gateways.html)).

### Bước 3. Gỡ môi trường ngay sau khi kiểm tra

NAT gateway và Elastic IP của nó tính tiền theo giờ, kể cả khi không có traffic (`docs/cost-estimate.md`, giá ở `ap-southeast-1`, tra ngày 2026-12-17):

| Khoản | Giá (USD) |
|---|---|
| NAT gateway, mỗi giờ | 0.059 |
| Elastic IP (IPv4 public đang dùng), mỗi giờ | 0.005 |
| **Dev đang chạy, mỗi giờ** | **0.064** |
| Dữ liệu đi qua NAT gateway, mỗi GB | 0.059 |

Để quên cả tháng (730 giờ) là khoảng 46.72 USD, hơn gấp đôi budget 20 USD. S3 gateway endpoint không tính phí ([tài liệu AWS](https://docs.aws.amazon.com/vpc/latest/privatelink/gateway-endpoints.html)).

Chụp ảnh và điền evidence xong thì gỡ toàn bộ dev:

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform destroy
```

Terraform liệt kê các resource sẽ xóa và hỏi xác nhận; gõ `yes`. Kết quả mong đợi: `Destroy complete! Resources: 20 destroyed.`, tức đủ 20 resource của Task 3 và Task 4. Xóa NAT gateway mất vài phút.

Sau đó kiểm tra trên VPC console:

- **NAT gateways**: không còn NAT nào ở trạng thái Available. NAT đã xóa vẫn hiện thêm khoảng 1 giờ với trạng thái Deleted, đó là bình thường ([tài liệu AWS](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-working-with.html#nat-gateway-deleting)).
- **Elastic IPs**: không còn địa chỉ nào có tag `Project = devop2`. Xóa NAT gateway không tự trả Elastic IP, và Elastic IP chưa trả vẫn bị tính tiền ([tài liệu AWS](https://docs.aws.amazon.com/vpc/latest/userguide/WorkWithEIPs.html#release-eip)). Terraform quản lý Elastic IP như một resource riêng nên lệnh gỡ ở trên trả luôn địa chỉ này.

Buổi sau muốn dựng lại thì chạy lại Bước 1 (lúc đó state rỗng, plan là `20 to add`).

### Bước 4. Pull request

Làm sau khi các branch trước (`chore/agent-team`, `task-02-test-gaps`) đã được merge, theo thứ tự trong `docs/team.md` mục 4. Branch `task-04-network-private` đã có các commit của agent:

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
git switch task-04-network-private
git status
git push -u origin task-04-network-private
```

Mở PR vào `main`, mô tả có `Closes #<số issue của Task 4>`. Job `checks` phải xanh. Merge bằng **Create a merge commit**, không dùng squash.

## Khái niệm chính

**NAT là gì.** NAT (Network Address Translation) đổi địa chỉ nguồn của gói tin. Máy trong private subnet chỉ có IP private, ví dụ `10.10.10.25`. Khi máy gọi ra Internet, NAT gateway thay IP nguồn bằng IP public của nó (Elastic IP), ghi nhớ kết nối, rồi chuyển phản hồi về đúng máy. NAT chỉ cho kết nối do máy bên trong mở ra. Kết nối mở từ Internet vào không có đường đi, vì máy không có IP public và private subnet không có route tới Internet Gateway.

**Vì sao private subnet cần NAT.** App server ở Task 9 cần ra Internet qua HTTPS: tải gói bằng `dnf`, và nói chuyện với Systems Manager để bạn vào máy bằng Session Manager thay cho SSH (`docs/backlog/task-04.md`). Không có NAT thì private subnet chỉ nói chuyện được trong VPC.

**NAT gateway nằm ở đâu.** NAT gateway là dịch vụ do AWS quản lý, nằm trong một public subnet của một AZ (kiểu zonal). Nó cần một Elastic IP và cần route tới Internet Gateway của public subnet đó. Private subnet dùng nó qua route `0.0.0.0/0` tới `nat-...` trong route table private.

**Elastic IP.** Địa chỉ IPv4 public cố định của tài khoản. AWS tính 0.005 USD/giờ cho mỗi địa chỉ, kể cả khi địa chỉ chưa gắn vào gì ([tài liệu AWS](https://docs.aws.amazon.com/vpc/latest/userguide/WorkWithEIPs.html#release-eip)). Mặc định mỗi tài khoản có tối đa 5 Elastic IP mỗi region (cùng tài liệu). Prod với 2 NAT dùng 2 địa chỉ.

**Vì sao S3 nên đi qua gateway endpoint.** Không có endpoint, traffic từ private subnet tới S3 phải qua NAT gateway và bị tính 0.059 USD mỗi GB. Gateway endpoint cho S3 không tính phí ([tài liệu AWS](https://docs.aws.amazon.com/vpc/latest/privatelink/gateway-endpoints.html)), và traffic không cần NAT. Cách hoạt động: AWS thêm vào mỗi route table được gắn một route có đích là prefix list `pl-...` (các dải IP của S3 trong region) và đích đến là `vpce-...`. Route table chọn route khớp dài nhất (longest prefix match), nên traffic tới S3 đi theo route của endpoint thay cho `0.0.0.0/0`. Prefix list chỉ gồm S3 của region hiện tại; S3 ở region khác vẫn đi qua NAT. Subnet chỉ dùng được endpoint khi route table của nó được gắn vào endpoint, nên module gắn endpoint vào cả 2 route table private.

**Gateway endpoint và interface endpoint.** Gateway endpoint là một dòng trong route table, chỉ có cho S3 và DynamoDB, miễn phí. Interface endpoint là một network interface đặt trong subnet, có cho nhiều dịch vụ (ví dụ SSM), tính tiền theo giờ ở mỗi AZ và theo GB. Task này chỉ dùng gateway endpoint; ADR 0003 giải thích vì sao chưa dùng interface endpoint.

**Rủi ro khi chỉ có 1 NAT.** NAT gateway kiểu zonal chỉ sống trong 1 AZ. AWS dựng nó có dự phòng bên trong AZ đó, nhưng nếu cả `ap-southeast-1a` gặp sự cố thì cả 2 private subnet của dev mất đường ra Internet: máy không cài được gói, Session Manager không vào được máy. Request từ load balancer vào máy và traffic tới S3 qua endpoint không đi qua NAT nên không bị ảnh hưởng. Ngoài ra traffic từ `ap-southeast-1b` phải sang `ap-southeast-1a` mới ra được Internet, và AWS tính phí truyền dữ liệu giữa các AZ ([tài liệu AWS](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-pricing.html)). Dev chấp nhận rủi ro này để tiết kiệm 0.064 USD/giờ; prod dùng mỗi AZ 1 NAT (`single_nat_gateway = false`) để mất 1 AZ không làm AZ kia mất mạng. Chi tiết ở `docs/adr/0003-nat-gateway-layout.md`.

**NAT kiểu regional.** Từ tháng 11/2025 AWS có thêm NAT gateway kiểu regional: một NAT cho cả VPC, tự mở rộng sang AZ có máy, không cần public subnet. Việc mở rộng sang AZ mới có thể mất tới 60 phút ([tài liệu AWS](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateways-regional.html)). Dự án vẫn dùng kiểu zonal như backlog; ADR 0003 ghi kiểu regional là phương án đã cân nhắc.

**Mỗi AZ một route table private.** Public subnet dùng chung 1 route table, vì đường ra Internet của chúng giống nhau (Internet Gateway là của cả VPC). Private subnet thì khác: ở prod, subnet của mỗi AZ phải đi qua NAT cùng AZ, nên mỗi AZ cần route table riêng. Dev cũng dùng 2 bảng, nên chuyển từ 1 NAT sang 2 NAT chỉ thêm NAT và đổi route, không phải tạo lại subnet hay route table.

**`depends_on`.** Terraform tự suy ra thứ tự tạo resource từ các tham chiếu. NAT gateway không tham chiếu tới Internet Gateway, nhưng cần Internet Gateway để ra Internet, nên tài liệu provider khuyên thêm `depends_on = [aws_internet_gateway.this]`. Khi gỡ thì thứ tự đảo lại: NAT bị xóa trước Internet Gateway.

**Data source `aws_region`.** Data source đọc thông tin chứ không tạo resource. `data.aws_region.current.region` trả region của provider (`ap-southeast-1`), nên module không cần biến region riêng. Ở provider 6.75.0 thuộc tính `name` đã bị đánh dấu deprecated, dùng `region` thay thế ([tài liệu provider](https://raw.githubusercontent.com/hashicorp/terraform-provider-aws/v6.75.0/website/docs/d/region.html.markdown)).

**`mock_data` trong test.** Mock provider tự sinh giá trị ngẫu nhiên cho thuộc tính do AWS trả về, nên region giả lập sẽ là một chuỗi 8 ký tự bất kỳ. Khối `mock_data "aws_region"` trong `mock_provider` ép region thành `ap-southeast-1`, nhờ đó test kiểm được `service_name` ([tài liệu Terraform](https://developer.hashicorp.com/terraform/language/tests/mocking)).

**Checkov `CKV2_AWS_19` và cách sửa không cần skip.**

- *Check đòi gì.* Elastic IP cấp cho VPC (`domain = "vpc"`) phải nối với một resource dùng nó: `aws_instance`, `aws_nat_gateway`, `aws_transfer_server`, hoặc một `aws_eip_association` có `instance_id` ([định nghĩa check ở Checkov 3.4.15](https://raw.githubusercontent.com/bridgecrewio/checkov/3.4.15/checkov/terraform/checks/graph_checks/aws/EIPAllocatedToVPCAttachedEC2.yaml)). Elastic IP không gắn vào gì vẫn bị tính tiền (mục **Elastic IP** ở trên), nên check này bắt được địa chỉ bị bỏ quên.
- *Checkov kiểm bằng cách nào.* Checkov không chạy Terraform. Nó đọc file `.tf` và dựng một đồ thị: mỗi resource là một đỉnh, mỗi tham chiếu từ resource này tới resource khác là một cạnh. Điều kiện kiểu `connection` trong check chỉ đạt khi `aws_eip` có liên kết như vậy tới một trong các loại resource được nêu, ở đây là `aws_nat_gateway` ([tài liệu Checkov](https://www.checkov.io/3.Custom%20Policies/YAML%20Custom%20Policies.html), mục Connection State Block).
- *Vì sao cách viết cũ làm Checkov không thấy liên kết.* Code cũ của NAT là `for_each = toset(local.nat_azs)` và `allocation_id = aws_eip.nat[each.key].allocation_id`. Terraform hiểu đúng, nhưng Checkov 3.4.15 báo fail. Với `for_each`, Checkov tạo một đỉnh cho mỗi khóa và phải tự tính khóa từ biến. Tên đỉnh trong kết quả cho thấy khóa không được tính trọn:

  | Lệnh, chạy với code cũ | Kết quả |
  |---|---|
  | `checkov -d modules/network --check CKV2_AWS_19` | `FAILED for resource: aws_eip.nat["${[][0]}"]` |
  | `checkov -d envs/dev --check CKV2_AWS_19` | `FAILED for resource: module.network.aws_eip.nat["${ap-southeast-1a}"]` |

  Khi quét riêng module, `var.azs` không có default và không có `terraform.tfvars`, nên Checkov không có giá trị cho nó và khóa thành `${[][0]}`. Khi quét `envs/dev`, Checkov lấy được `ap-southeast-1a` từ `terraform.tfvars`, nhưng khóa vẫn còn vỏ `${...}`. Checkov không nối được tham chiếu `aws_eip.nat[each.key]` của NAT với đỉnh như vậy, nên không có cạnh. Vòng trước agent cũng thấy bỏ `for_each` khỏi `aws_eip` thì check pass, tức là khi không có khóa nào phải tính. Đây là cách giải thích khớp nhất với kết quả chạy thử; agent chưa đọc mã nguồn Checkov để xác nhận. Một báo lỗi tương tự với Checkov 2.0 (check kiểu `connection`, tham chiếu `["${each.key}"]` trong vòng `for_each`) có ở [Checkov issue #2591](https://github.com/bridgecrewio/checkov/issues/2591).
- *Cách sửa.* NAT lặp thẳng trên map Elastic IP:

  ```hcl
  resource "aws_nat_gateway" "this" {
    for_each = aws_eip.nat

    connectivity_type = "public"
    allocation_id     = each.value.allocation_id
    subnet_id         = aws_subnet.public[each.key].id
    # tags và depends_on như cũ
  }
  ```

  Khi được tham chiếu ở chỗ khác, resource có `for_each` là một map object theo khóa của nó, nên dùng được làm `for_each` cho resource khác khi hai bên có quan hệ một-một. Tài liệu Terraform gọi đây là "chain for_each between resources" ([tài liệu Terraform](https://developer.hashicorp.com/terraform/language/meta-arguments/for_each)). Mỗi NAT có cùng khóa (tên AZ) với Elastic IP của nó, và `each.value` là cả object Elastic IP của AZ đó. Tham chiếu `aws_eip.nat` trỏ tới cả resource, không có khóa nào cần tính, nên Checkov tạo được cạnh. Agent thử thêm: giữ `for_each = aws_eip.nat` nhưng viết `allocation_id = aws_eip.nat[each.key].allocation_id` thì check vẫn pass, tức là cạnh đến từ dòng `for_each`. Code cuối dùng `each.value`, giống `aws_route_table_association.public` (`for_each = aws_subnet.public`, rồi `each.value.id`).
- *Hành vi Terraform không đổi.* Khóa vẫn là tên AZ, nên địa chỉ vẫn là `aws_nat_gateway.this["ap-southeast-1a"]`; 11 run của module và run `dev_network` vẫn pass. Với code mới, `checkov -d modules/network --check CKV2_AWS_19` và `checkov -d envs/dev --check CKV2_AWS_19` đều ra `Passed checks: 1, Failed checks: 0`.
- *Bài học.* Công cụ quét báo nhầm (false positive) thì chưa skip vội. Trước hết thử viết code rõ hơn cho công cụ hiểu, rồi kiểm hai việc: công cụ hết báo, và hành vi Terraform không đổi (test vẫn pass, địa chỉ resource giữ nguyên). Chỉ skip khi không viết lại được, kèm lý do trong resource, một dòng trong ADR 0007 và người duyệt đồng ý. Skip tắt check đó cho resource cho tới khi có người gỡ dòng skip. Theo định nghĩa của check, nếu sau này ai xóa NAT gateway khỏi code mà để sót Elastic IP, check đang chạy sẽ báo ngay; check đã skip thì im lặng.

## Giải thích code

`modules/network/main.tf`:

- `local.private_subnets = zipmap(var.azs, var.private_subnet_cidrs)` ghép AZ với CIDR private, giống public subnet ở Task 3.
- `local.nat_azs = var.single_nat_gateway ? [var.azs[0]] : var.azs` là danh sách AZ có NAT: chỉ AZ đầu khi dùng chung 1 NAT, mọi AZ khi mỗi AZ 1 NAT. `aws_eip.nat` dùng `for_each = toset(local.nat_azs)`, nên khóa là tên AZ. `aws_nat_gateway.this` dùng `for_each = aws_eip.nat`, tức là lặp trên chính các Elastic IP: mỗi NAT có cùng khóa (tên AZ) với Elastic IP của nó, và số NAT luôn bằng số Elastic IP.
- `aws_nat_gateway.this` lấy `allocation_id` từ `each.value` (Elastic IP cùng khóa AZ) và `subnet_id` từ public subnet cùng AZ. Nó đặt rõ `connectivity_type = "public"`. Đây là giá trị mặc định của provider; ghi ra để người đọc thấy ý định và để test kiểm được. NAT kiểu private không gắn được Elastic IP, và traffic nó gửi tới Internet Gateway bị bỏ ([tài liệu AWS](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-nat-gateway.html)). Provider 6.75.0 chỉ nhận `private` hoặc `public`: agent thử ghi `"Public"` thì `terraform validate` báo `expected connectivity_type to be one of ["private" "public"], got Public`.
- `aws_route_table.private` dùng `for_each = toset(var.azs)`: mỗi AZ 1 bảng. `aws_route.private` dùng `for_each = aws_route_table.private` và chọn NAT bằng `aws_nat_gateway.this[var.single_nat_gateway ? var.azs[0] : each.key]`: dùng chung thì luôn là NAT của AZ đầu, không thì là NAT cùng AZ.
- `aws_route_table_association.private` dùng `for_each = aws_subnet.private`, gắn subnet với route table cùng khóa AZ.
- `aws_vpc_endpoint.s3` có `route_table_ids = [for az in var.azs : aws_route_table.private[az].id]`: chỉ các route table private, không gắn route table public.

`modules/network/variables.tf`: mỗi list CIDR có đúng một khối cho mỗi AZ. `single_nat_gateway` có mặc định `true`, nên ai gọi module mà không nói gì sẽ nhận cấu hình rẻ hơn. Các luật kiểm CIDR nằm ở đoạn ngay dưới.

**Các luật kiểm CIDR (QA vòng 2, R4-02, R4-03 và R4-07).** Trước đây subnet nằm ngoài VPC hay chồng lên subnet khác chỉ bị AWS từ chối lúc tạo resource, khi NAT gateway và Elastic IP có thể đã được tạo và bắt đầu tính tiền. Giờ `terraform plan` chặn ngay ở biến đầu vào, trước khi tạo gì.

- *IPv4, viết bằng địa chỉ mạng* (`vpc_cidr` và từng khối của 2 list subnet): `can(cidrnetmask(x)) && try(cidrsubnet(x, 0, 0) == x, false)`. `cidrnetmask` chỉ nhận IPv4 và báo lỗi với IPv6 ([tài liệu](https://developer.hashicorp.com/terraform/language/functions/cidrnetmask)); `can()` đổi lỗi thành `false`. `cidrsubnet(x, 0, 0)` nối thêm 0 bit vào prefix ([tài liệu](https://developer.hashicorp.com/terraform/language/functions/cidrsubnet)), nên trả lại đúng khối đó nhưng viết bằng địa chỉ mạng: `10.10.10.5/24` thành `10.10.10.0/24`, khác đầu vào, nên bị chặn. Code cũ dùng `can(cidrhost(x, 0))`, nhận cả IPv6 lẫn `10.10.10.5/24`. Agent kiểm hành vi của các hàm này bằng run tạm trước khi viết luật.
- *Kích thước từ /16 đến /28* (2 list subnet, sau QA vòng 2, R4-07): AWS chỉ nhận subnet IPv4 từ `/16` đến `/28` ([tài liệu AWS](https://docs.aws.amazon.com/vpc/latest/userguide/subnet-sizing.html)), còn AWS provider không kiểm kích thước của `aws_subnet.cidr_block`, nên trước đây `10.10.10.0/29` qua được plan. Luật đọc độ dài prefix bằng `split("/", x)[1]` và đòi nằm trong khoảng 16–28. Khối gõ sai, không có prefix, được `try(..., true)` cho qua, vì luật IPv4 ở trên đã báo nó. Luật có thông báo riêng, nên người đọc lỗi biết ngay vấn đề là kích thước. Một subnet `/28` có 16 địa chỉ, AWS giữ 5, còn 11 địa chỉ dùng được (cùng tài liệu). Run `rejects_public_cidr_smaller_than_28`, `rejects_private_cidr_smaller_than_28` (`/29`) và `rejects_private_cidr_with_32_bits` (`/32`) chặn; run `accepts_smallest_subnets` nhận `/28`. Khi code chưa có luật này, run `/29` đầu tiên fail với `Missing expected failure`.
- *Nằm trong VPC* (2 list subnet): prefix của subnet dài bằng hoặc hơn prefix của VPC, và địa chỉ mạng của subnet, tính ở độ dài prefix của VPC, bằng địa chỉ mạng của VPC. `10.99.1.0/24` tính ở `/16` là `10.99.0.0`, khác `10.10.0.0`, nên bị chặn.
- *Không chồng nhau* (đặt trên `private_subnet_cidrs`, kiểm cả 2 list): hai khối chồng nhau khi địa chỉ mạng của chúng bằng nhau ở độ dài prefix ngắn hơn trong hai khối. `10.10.2.0/23` và `10.10.3.0/24` khác nhau nếu so chuỗi, nhưng tính ở `/23` cả hai đều là `10.10.2.0`. Luật dùng 2 vòng `for` lồng nhau theo chỉ số trên `concat(public, private)` và bỏ cặp `i == j`. Vì luật nằm trên `private_subnet_cidrs`, lỗi luôn báo ở biến này, kể cả khi 2 khối chồng nhau đều là public.
- *`try()`*: với khối gõ sai như `10.10.11.0` (thiếu prefix), `split("/", x)[1]` báo lỗi, và `try(biểu_thức, giá_trị_dự_phòng)` đổi lỗi thành giá trị dự phòng. Luật "nằm trong VPC" dùng `false` theo quyết định của TL, nên khối gõ sai nhận 2 thông báo: sai IPv4 và không nằm trong VPC. Luật "không chồng nhau" dùng `true`: agent thử `false` thì khối gõ sai nhận thêm thông báo "chồng nhau", dù không chồng lên khối nào.
- *Validation đọc biến khác.* Từ Terraform 1.9, validation của một biến được đọc biến khác ([changelog v1.9.0](https://github.com/hashicorp/terraform/blob/v1.9/CHANGELOG.md)). Terraform chạy các validation của mỗi biến trong một node riêng của graph, sau node của những biến mà chúng đọc ([`node_variable_validation.go`, v1.17.3](https://github.com/hashicorp/terraform/blob/v1.17.3/internal/terraform/node_variable_validation.go)); node nào lỗi thì Terraform bỏ qua mọi node phụ thuộc vào nó ([`dag/walk.go`, v1.17.3](https://github.com/hashicorp/terraform/blob/v1.17.3/internal/dag/walk.go)), tức bỏ qua toàn bộ validation của biến phụ thuộc. Hệ quả, agent đã thấy khi chạy thử: `vpc_cidr` sai thì chỉ có lỗi của `vpc_cidr`, không kèm lỗi "không nằm trong VPC"; `public_subnet_cidrs` sai thì mọi lỗi của `private_subnet_cidrs`, kể cả lỗi số phần tử, chỉ hiện sau khi sửa xong public.
- *Thử phá*, mỗi lần một chỗ rồi trả lại: so ở prefix dài hơn (`max` thay cho `min`) thì run `rejects_private_cidr_covering_public` fail; tắt luật "nằm trong VPC" của private thì `rejects_private_cidr_outside_vpc` fail; bỏ phần địa chỉ mạng của public thì `rejects_public_cidr_with_host_bits` fail; dùng lại `cidrhost` cho private thì `rejects_ipv6_private_cidr` fail.

`modules/network/outputs.tf`: các list output dựng theo thứ tự `azs` (hoặc `local.nat_azs` với `nat_gateway_ids`), vì map không giữ thứ tự. Auto Scaling Group ở Task 9 sẽ nhận `private_subnet_ids`. `public_subnet_cidr_blocks` và `private_subnet_cidr_blocks` đọc `cidr_block` từ chính resource subnet. Test của root chỉ đọc được output của module con, không đọc được resource bên trong nó, nên cần 2 output này để test ở `envs/dev` thấy CIDR mà subnet thật sự nhận (QA R4-01). Run `cidr_block_outputs_follow_azs_order` đảo thứ tự AZ để chứng minh 2 output này theo thứ tự `azs`: agent thử dựng output từ map (`values(...)`) thì run này fail.

`envs/dev`: hai biến mới không có default; giá trị nằm trong `terraform.tfvars`. Prod ở Task 11 chỉ cần `terraform.tfvars` khác (`single_nat_gateway = false`, CIDR `10.20.x.x`), các file `.tf` giữ nguyên.

`modules/network/tests/network.tftest.hcl`: các run cấu hình đúng dùng `command = apply` để mock provider sinh ID, nhờ đó test so được "route trỏ tới đúng NAT" hay "endpoint gắn đúng route table". Run `single_nat` không đặt `single_nat_gateway`, nên nó kiểm luôn giá trị mặc định. Run `nat_per_az` đặt `false`. Cả hai run kiểm mọi NAT có `connectivity_type == "public"`. Assert này được viết trước và fail khi code chưa có dòng `connectivity_type`: mock provider chỉ sinh giá trị giả cho thuộc tính computed ([tài liệu Terraform](https://developer.hashicorp.com/terraform/language/tests/mocking)), và kết quả chạy test cho thấy `connectivity_type` không được đặt thì có giá trị `null`. Vì vậy test với mock không thấy giá trị mặc định của provider, chỉ thấy giá trị ghi trong code. Agent đã thử phá 3 chỗ và thấy test bắt được: route luôn trỏ NAT của `azs[0]` (run `nat_per_az` fail), endpoint chỉ gắn 1 route table (run `s3_endpoint` fail), private subnet tự cấp IP public (run `private_subnets` fail).

`envs/dev/tests/dev.tftest.hcl`: test chỉ plan, nên ID là unknown; test kiểm số phần tử (2 private subnet, 1 NAT), giá trị đọc từ `terraform.tfvars`, và CIDR mà các subnet trong module nhận, qua `module.network.public_subnet_cidr_blocks` và `module.network.private_subnet_cidr_blocks`. Agent thử đổi chỗ `public_subnet_cidrs` và `private_subnet_cidrs` trong `envs/dev/main.tf`: 2 assert mới fail, còn các assert đọc `var.*` vẫn pass, vì giá trị trong `terraform.tfvars` vẫn đúng.

## Câu hỏi phỏng vấn

1. **Máy trong private subnet ra Internet được, nhưng Internet không vào được máy. Vì sao?**
   Gợi ý: máy không có IP public, private subnet không có route tới Internet Gateway. NAT gateway chỉ chuyển kết nối do máy bên trong mở ra và phản hồi của các kết nối đó.

2. **Vì sao NAT gateway phải đặt ở public subnet?**
   Gợi ý: NAT gateway (kiểu public, zonal) cần route tới Internet Gateway và cần Elastic IP. Route đó chỉ có trong route table public.

3. **Khi nào dùng 1 NAT, khi nào mỗi AZ 1 NAT?**
   Gợi ý: đánh đổi chi phí và tính sẵn sàng. 1 NAT rẻ hơn nhưng là điểm hỏng theo AZ và có phí truyền dữ liệu giữa AZ. Môi trường phục vụ khách hàng nên có mỗi AZ 1 NAT.

4. **Gateway endpoint khác interface endpoint thế nào?**
   Gợi ý: gateway endpoint là route trong route table, chỉ cho S3 và DynamoDB, miễn phí. Interface endpoint là network interface trong subnet, có security group, cho nhiều dịch vụ, tính phí theo giờ mỗi AZ và theo GB.

5. **Xóa NAT gateway bằng tay trên console thì chuyện gì xảy ra?**
   Gợi ý: Elastic IP không được trả và vẫn tính tiền; route tới NAT chuyển sang trạng thái `blackhole` cho tới khi bị sửa hoặc xóa ([tài liệu AWS](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-working-with.html#nat-gateway-deleting)). Terraform sẽ thấy NAT mất và đòi tạo lại ở lần plan sau.

6. **Vì sao NAT, Elastic IP và route table dùng `for_each` theo AZ thay cho `count`?**
   Gợi ý: khóa ổn định. Chuyển từ 1 NAT sang mỗi AZ 1 NAT chỉ thêm resource có khóa `ap-southeast-1b`; NAT của `ap-southeast-1a` giữ nguyên, không bị tạo lại.

7. **Checkov báo một lỗi mà bạn tin là báo nhầm. Bạn làm gì?**
   Gợi ý: đọc định nghĩa check để biết nó đòi gì; chạy riêng check đó (`checkov -d <thư mục> --check <ID>`) để xem resource nào fail; thử viết code rõ hơn cho công cụ (ở task này NAT lặp trên `aws_eip.nat`), rồi kiểm công cụ hết báo và test vẫn pass. Không viết lại được thì mới skip, kèm lý do trong resource, một dòng trong ADR 0007 và người duyệt đồng ý.

## Bài tự làm

1. Thêm assertion vào run `nat_per_az` trong `modules/network/tests/network.tftest.hcl`: cả 2 NAT có Name tag `devop2-test-nat-<az>`. Làm theo TDD: viết assertion sai trước (ví dụ đổi tên mong đợi), chạy `terraform test` trong `modules/network` để thấy fail, rồi sửa cho đúng.
2. Trong `envs/dev/terraform.tfvars`, tạm đổi `single_nat_gateway = false`, rồi chạy `terraform test` trong `envs/dev`. Assertion nào fail, và thông báo lỗi nói gì? Trả lại `true`.
3. Sau khi apply ở Bước 1 (trước khi gỡ): tạm đổi `single_nat_gateway = false` và chạy `terraform plan` (chỉ plan, không apply). Plan thêm những resource nào, đổi resource nào, và vì sao subnet và route table không bị tạo lại? Trả lại `true` rồi chạy `terraform plan` lần nữa để thấy `No changes`.
4. Trong `modules/network/main.tf`, tạm đổi `aws_nat_gateway.this` về cách viết cũ: `for_each = toset(local.nat_azs)` và `allocation_id = aws_eip.nat[each.key].allocation_id`. Ở gốc repo chạy `checkov -d modules/network --check CKV2_AWS_19`, rồi chạy `terraform test` trong `modules/network`. Checkov báo gì, còn test thì sao? Vì sao hai công cụ cho kết quả khác nhau? Trả lại code như cũ và chạy lại cả hai lệnh.

## Báo lại cho agent

Dán vào chat (và vào `docs/evidence/task-04.md`):

- Dòng `Plan: ...`, `Apply complete! ...` và output của `terraform output`.
- Ảnh hoặc output CLI của Bước 2. Thanh trên cùng của console và trường Owner có account ID, nhớ che đi.
- Dòng `Destroy complete! ...` và ảnh trang NAT gateways, Elastic IPs sau khi gỡ.
- Link PR có job `checks` xanh.
