# Task 03: Network phần 1 (VPC, public subnet, root `envs/dev`)

## Mục tiêu

Sau task này bạn có:

- Một VPC riêng cho môi trường dev (`10.10.0.0/16`) trải trên 2 Availability Zone, mỗi AZ có 1 public subnet.
- Public subnet ra được Internet qua Internet Gateway.
- Root `envs/dev` lưu state trên S3 với key `dev/terraform.tfstate`, có khóa.
- Nền mạng để Task 4 thêm private subnet và NAT gateway, và Task 6 đặt ALB vào 2 public subnet.

## Agent đã tạo những file nào

| File | Dùng để |
|---|---|
| `modules/network/main.tf` | VPC, Internet Gateway, public subnet theo AZ, route table public, khóa default security group |
| `modules/network/variables.tf` | Biến và validation: CIDR hợp lệ, ít nhất 2 AZ, không trùng AZ, số CIDR bằng số AZ |
| `modules/network/outputs.tf` | Output `vpc_id`, `vpc_cidr`, `public_subnet_ids` |
| `modules/network/versions.tf`, `README.md` | Phiên bản Terraform và provider; mô tả module |
| `modules/network/tests/network.tftest.hcl` | 5 test: 1 test cấu hình đúng, 4 test đầu vào sai phải bị chặn |
| `envs/dev/terraform.tf` | Phiên bản Terraform, provider, backend `s3` (tên bucket không nằm trong code mà truyền lúc `init` bằng `backend.hcl`) |
| `envs/dev/providers.tf` | Region và `default_tags`, `Environment` lấy từ biến |
| `envs/dev/variables.tf`, `terraform.tfvars` | Đầu vào của dev theo bảng IP trong `docs/conventions.md` |
| `envs/dev/main.tf` | Gọi module `network`, đặt tiền tố tên `devop2-dev` |
| `envs/dev/outputs.tf` | Đưa 3 output của module ra ngoài root |
| `envs/dev/.terraform.lock.hcl` | Khóa phiên bản provider, có hash cho Windows và Linux |
| `envs/dev/tests/dev.tftest.hcl` | Kiểm tra root dev nối module với đúng đầu vào của dev |
| `docs/adr/0007-checkov-exceptions.md` | Thêm dòng `CKV2_AWS_11` (VPC flow logs). File này do Task 2 tạo nên đi cùng commit của Task 2 |
| `docs/evidence/task-03.md` | Khung để bạn dán bằng chứng |

## Bạn cần làm

Điều kiện trước: đã xong Task 1 (đăng nhập AWS) và Task 2 (bootstrap đã apply, state đã migrate, bạn có tên state bucket).

### Bước 1. Tạo file `backend.hcl` cho dev

Không sửa `envs/dev/terraform.tf`. Khối `backend "s3"` trong file đó không có dòng `bucket`; tên bucket nằm trong file `envs/dev/backend.hcl` chỉ có một dòng:

```hcl
bucket = "<tên state bucket>"
```

Tạo file bằng PowerShell (lấy tên từ output của bootstrap):

```powershell
$bucket = terraform "-chdir=C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap" output -raw state_bucket_name
Set-Content -Path "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev\backend.hcl" -Value "bucket = `"$bucket`"" -Encoding ascii
```

Nếu đã làm ở Task 2 (Bước 2) thì bỏ qua bước này. `backend.hcl` nằm trong `.gitignore`, nên không bị commit.

Khối `backend` không dùng được biến, nên tên bucket được truyền lúc `terraform init` (partial configuration, xem `docs/runbook.md`, mục "Backend configuration file").

### Bước 2. Plan và apply

```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

Kết quả mong đợi: `Plan: 9 to add, 0 to change, 0 to destroy`. Gồm 1 VPC, 1 Internet Gateway, 2 subnet, 1 route table, 1 route, 2 route table association và 1 default security group. Agent đã kiểm tra con số này bằng `terraform test -verbose` với mock provider.

Trong plan, kiểm tra tên resource bắt đầu bằng `devop2-dev-` và `map_public_ip_on_launch = false`. Đọc xong thì apply đúng file plan vừa đọc:

```powershell
terraform apply tfplan
terraform output
```

File `tfplan` nằm trong `.gitignore`, không bị commit.

Nếu `terraform init` báo không tìm thấy bucket, kiểm tra lại tên trong `backend.hcl` (Bước 1).

### Bước 3. Kiểm tra trên console

1. **VPC, Your VPCs**, chọn `devop2-dev-vpc`, mở tab **Resource map**: thấy 2 subnet, 1 route table và Internet Gateway.
2. **Subnets**: mở từng subnet, **Auto-assign public IPv4 address** là **No**.
3. **Route tables**: chọn `devop2-dev-public`. Tab **Routes** có `0.0.0.0/0` trỏ tới `igw-...`. Tab **Subnet associations** có cả 2 subnet.
4. **Security groups**: lọc theo VPC dev. Nhóm `default` (Name tag `devop2-dev-default-do-not-use`) không có inbound rule và outbound rule nào.
5. Tab **Tags** của VPC có `Project`, `Environment = dev`, `Owner`, `ManagedBy`, `Repository`.
6. **S3**: state bucket có object `dev/terraform.tfstate`.

### Bước 4. Giữ hay xóa

AWS không tính phí cho VPC ([tài liệu VPC](https://docs.aws.amazon.com/vpc/latest/userguide/what-is-amazon-vpc.html#pricing)) và cho Internet Gateway, chỉ tính phí truyền dữ liệu ([tài liệu Internet Gateway](https://docs.aws.amazon.com/vpc/latest/userguide/VPC_Internet_Gateway.html)). Task này chưa có IP public nào, nên bạn có thể giữ mạng dev đến Task 4. Từ Task 4 có NAT gateway tính tiền theo giờ, nên phải destroy vào cuối mỗi buổi.

### Bước 5. Pull request

Làm sau khi PR của Task 2 đã merge vào `main`:

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
git switch main
git pull
git switch -c task-03-network-public
git add -- modules/network envs/dev docs/learning/task-03.md docs/evidence/task-03.md
git status
git commit -m "feat(network): add VPC, public subnets and dev root"
git push -u origin task-03-network-public
```

`git status` chỉ được liệt kê file của `modules/network`, `envs/dev` và 2 file docs ở trên. Thư mục `.terraform/` và lock file của module bị `.gitignore` chặn. Lock file của `envs/dev` thì phải được commit.

Nếu dùng GitHub Desktop: chọn **Branch, New branch**, đặt tên `task-03-network-public` từ `main`, chỉ tick các file trên, commit, rồi **Publish branch** và **Create Pull Request**.

Trong mô tả PR, ghi `Closes #<số issue của Task 3>`. Job `checks` phải xanh mới merge.

## Khái niệm chính

**VPC.** Mạng riêng ảo của bạn trong một region. Không có gì vào hay ra VPC cho đến khi bạn thêm subnet, route table và gateway.

**CIDR.** `10.10.0.0/16` nghĩa là 16 bit đầu cố định, 16 bit còn lại dành cho địa chỉ, tức 65.536 địa chỉ. Một subnet `/24` có 256 địa chỉ. Dải của dev (`10.10.x.x`) và prod (`10.20.x.x`) không trùng nhau, nên sau này nối hai mạng (peering) được mà không phải đánh số lại.

**Availability Zone.** Một hoặc nhiều data center trong region, tách biệt nguồn điện và mạng với các AZ khác. Mỗi subnet chỉ nằm trong 1 AZ. Hệ thống chạy trên 2 AZ thì khi một AZ gặp sự cố, website vẫn chạy (vấn đề 1 trong README).

**Public subnet là gì.** Subnet không có cờ "public". Một subnet là public khi route table gắn với nó có route tới Internet Gateway; không có route đó thì là private subnet. Resource trong public subnet còn cần IP public mới nói chuyện trực tiếp với Internet được.

**Internet Gateway.** Cửa ra vào Internet của VPC, do AWS tự mở rộng và dự phòng. Gateway làm luôn việc chuyển đổi giữa IP private và IP public cho resource có IP public.

**`map_public_ip_on_launch = false`.** Máy tạo trong subnet không tự nhận IP public. ALB (Task 6) và NAT gateway (Task 4) tự xin IP public khi cần. EC2 của app nằm ở private subnet (Task 9) nên không bao giờ có IP public. Mỗi IP public đang dùng tốn 0.005 USD/giờ (`docs/cost-estimate.md`).

**Khóa default security group.** VPC nào cũng có sẵn một security group tên `default`: cho mọi traffic giữa các thành viên của nhóm và mọi traffic đi ra. Resource nào quên chỉ định security group sẽ rơi vào nhóm này. Resource `aws_default_security_group` không khai báo rule nào sẽ xóa hết rule của nhóm đó.

**`for_each` theo AZ thay cho `count`.** `count` đánh số resource theo vị trí: 0, 1, 2. Xóa phần tử đầu danh sách thì các phần tử sau bị lùi số, và Terraform hiểu là phải xóa rồi tạo lại các subnet đó cùng mọi thứ bên trong. `for_each` dùng khóa là tên AZ: `aws_subnet.public["ap-southeast-1a"]` không đổi khi bạn thêm hay bớt AZ khác.

**Validation.** Đầu vào được kiểm tra ngay lúc plan, trước khi gọi AWS. CIDR sai, chỉ có 1 AZ, AZ bị trùng, hay số CIDR khác số AZ đều bị chặn kèm thông báo dễ hiểu.

**Root module và child module.** `envs/dev` là root module: nơi bạn chạy lệnh, có backend, provider và `terraform.tfvars`. `modules/network` là child module: chỉ nhận biến, tạo resource và trả output, không biết mình đang chạy ở môi trường nào. Task 11 tạo `envs/prod` bằng cách chép các file của root và đổi `terraform.tfvars`; module giữ nguyên.

**Mỗi môi trường một state key.** Cùng một bucket nhưng key khác nhau: `bootstrap/terraform.tfstate`, `dev/terraform.tfstate`, và sau này `prod/terraform.tfstate`. Mỗi key có lock riêng, nên một lần apply hỏng ở dev không đụng tới state của prod.

**`default_tags`.** Provider tự gắn các tag `Project`, `Environment`, `Owner`, `ManagedBy`, `Repository` vào mọi resource nó tạo, nên không phải lặp lại trong từng resource. Task 12 dùng `Project` và `Environment` để lọc chi phí.

**Test ở root với `command = plan`.** Test của dev chỉ plan, không apply, và đọc `terraform.tfvars` giống như lệnh `plan`. Giá trị viết trong code (CIDR) đã biết ngay lúc plan. Giá trị do AWS sinh ra (ID) là unknown, nên test chỉ kiểm tra có đúng 2 subnet ID, không kiểm tra giá trị của chúng.

**Checkov `CKV2_AWS_11`.** Checkov muốn mọi VPC bật flow logs, tức ghi lại thông tin các kết nối mạng. Flow logs tính phí ingest và lưu trữ log ([tài liệu](https://docs.aws.amazon.com/vpc/latest/userguide/flow-logs.html#flow-logs-pricing)), trong khi dự án chưa có ai đọc chúng. Vì vậy check này được bỏ qua, có ghi lý do trong code và trong ADR 0007, và để lại thành việc mở rộng ở Task 16.

## Giải thích code

`modules/network/main.tf`:

- `zipmap(var.azs, var.public_subnet_cidrs)` ghép hai list thành map `{ "ap-southeast-1a" = "10.10.0.0/24", "ap-southeast-1b" = "10.10.1.0/24" }`, rồi dùng làm `for_each` cho subnet.
- `aws_route_table_association.public` dùng `for_each = aws_subnet.public`: mỗi subnet một association, cùng khóa AZ.
- Chỉ có 1 route table public dùng chung cho cả 2 subnet, vì đường ra Internet của chúng giống nhau. Task 4 sẽ tạo route table private riêng cho mỗi AZ.
- Dòng `# checkov:skip=CKV2_AWS_11: ...` nằm ngay trong resource VPC.

`modules/network/outputs.tf`: map không giữ thứ tự, nên `public_subnet_ids` dựng lại list theo đúng thứ tự `azs` bằng `[for az in var.azs : aws_subnet.public[az].id]`. ALB ở Task 6 nhận list này.

`envs/dev/main.tf`: `local.name_prefix = "devop2-${var.environment}"` cho ra `devop2-dev`. Mọi module sau này dùng chung tiền tố này, nên tên resource luôn theo quy tắc `devop2-<env>-<thành phần>`.

`envs/dev/terraform.tf`: backend `s3` với `key = "dev/terraform.tfstate"` và `use_lockfile = true` để khóa state. Khối này không có `encrypt` (cập nhật sau rà soát ngày 2026-12-24): state bucket tự mã hóa mọi object mới bằng SSE-KMS với key `aws/s3` và Bucket Key; còn `encrypt = true` mà không có `kms_key_id` thì Terraform gửi header `AES256` (SSE-S3) với file state và file lock, ghi đè cách mã hóa mặc định của bucket (ADR 0002, mục "Update 2026-12-24"). Tên bucket không có trong khối này; nó đến từ `backend.hcl` lúc `terraform init -backend-config=backend.hcl`. `scripts/check.ps1` chạy `terraform init -backend=false`, nên việc kiểm tra trên máy và trên CI không cần tên bucket.

`envs/dev/tests/dev.tftest.hcl`: 7 assertion kiểm tra CIDR của VPC, số subnet, `environment = "dev"`, thứ tự AZ, dải IP của public subnet, tiền tố tên `devop2-dev` và các output của root.

## Câu hỏi phỏng vấn

1. **Điều gì làm một subnet là public?**
   Gợi ý: route table gắn với subnet có route tới Internet Gateway. Subnet không có thuộc tính "public"; resource bên trong còn cần IP public mới ra Internet trực tiếp được.

2. **Vì sao `for_each` theo AZ an toàn hơn `count`?**
   Gợi ý: khóa ổn định. Với `count`, xóa một phần tử ở giữa danh sách làm các phần tử sau bị đánh số lại và bị tạo lại, có thể kéo theo downtime.

3. **Vì sao ALB cần subnet ở ít nhất 2 AZ?**
   Gợi ý: AWS bắt buộc như vậy để load balancer vẫn chạy khi một AZ gặp sự cố. ALB đặt node ở mỗi AZ được chọn.

4. **Vì sao phải khóa default security group?**
   Gợi ý: nhóm mặc định cho phép traffic nội bộ và mọi traffic đi ra. Resource quên chỉ định security group sẽ dùng nhóm này. Khóa lại thì sai sót đó làm resource không kết nối được, thay vì âm thầm mở cửa.

5. **Vì sao mỗi môi trường có state riêng?**
   Gợi ý: thu hẹp phạm vi ảnh hưởng. Lock riêng, quyền truy cập riêng; một lần apply sai ở dev không khóa hay ghi đè state của prod.

6. **Root module khác child module thế nào?**
   Gợi ý: root có backend, provider, tfvars và là nơi chạy lệnh. Child module chỉ có biến, resource và output, dùng lại được ở nhiều root.

## Bài tự làm

1. Thêm output `public_subnet_cidrs` cho module (`modules/network/outputs.tf`) và cho root (`envs/dev/outputs.tf`). Làm theo TDD: viết assertion trong test trước, chạy `terraform test` để thấy test fail, rồi thêm output cho đến khi pass.
2. Trong `envs/dev/terraform.tfvars`, tạm chỉ để 1 AZ và 1 CIDR, rồi chạy `terraform test` trong `envs/dev`. Đọc thông báo `At least two Availability Zones are required` mà validation in ra. Trả lại như cũ.
3. Sau khi apply: đảo thứ tự cả hai list (`azs = ["ap-southeast-1b", "ap-southeast-1a"]` và `public_subnet_cidrs = ["10.10.1.0/24", "10.10.0.0/24"]`), rồi chạy `terraform plan`. Plan báo gì, và vì sao? Sau đó thử chỉ đảo `azs`. (Gợi ý: `for_each` theo AZ; cặp AZ và CIDR có đổi không?)

## Báo lại cho agent

Dán vào chat (và vào `docs/evidence/task-03.md`):

- Dòng `Plan: ...` và `Apply complete! ...` của `envs/dev`.
- Output của `terraform output`.
- Ảnh tab Resource map của VPC. Thanh trên cùng của console có hiện account ID, nhớ che đi.
- Link PR có job `checks` xanh.
