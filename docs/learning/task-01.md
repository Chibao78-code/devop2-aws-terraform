# Task 01: Chuẩn bị tài khoản, công cụ và khung repo

## Mục tiêu

Sau task này bạn có:

- Tài khoản AWS an toàn: root có MFA, công việc hằng ngày dùng IAM user `devop2-admin`.
- Đủ công cụ trên Windows: Terraform, AWS CLI, Git, Node.js, TFLint, Checkov, VS Code.
- AWS CLI đăng nhập bằng credential tạm, không tạo access key.
- Repo public trên GitHub có khung project và script kiểm tra chạy được.

## Agent đã tạo những file nào

| File | Dùng để |
|---|---|
| `README.md` | Trang đầu của repo: bối cảnh, 10 vấn đề, sơ đồ, lộ trình |
| `.gitignore` | Chặn commit state, file plan, thư mục `.terraform/`, secret, file build |
| `.gitattributes` | Buộc Git lưu mọi file text với ký tự xuống dòng LF |
| `.editorconfig`, `.vscode/settings.json` | Buộc editor viết LF, thụt lề 2 dấu cách, tự format Terraform khi lưu |
| `.vscode/extensions.json` | Gợi ý cài extension HashiCorp Terraform và EditorConfig |
| `.tflint.hcl` | Cấu hình TFLint: bộ luật `recommended`, plugin AWS 0.50.0, luật bắt buộc có description |
| `.checkov.yaml` | Cấu hình Checkov: quét Terraform, in kết quả gọn |
| `scripts/check.ps1` | Chạy mọi bước kiểm tra theo thứ tự, dừng ở bước lỗi đầu tiên |
| `docs/conventions.md` | Quy ước đặt tên, tag, dải IP, quy trình làm việc |
| `docs/runbook.md` | Cách đăng nhập AWS, thứ tự apply và destroy |
| `docs/adr/0001-...md` | Quyết định dùng ADR để ghi lại lý do của các lựa chọn thiết kế |
| `docs/evidence/task-01.md` | Khung để bạn dán kết quả làm bằng chứng |
| `docs/learning/task-01.md` | Hướng dẫn này |
| File kế hoạch chi tiết của project (chỉ có trên máy) | Nằm trong `.gitignore` nên không được commit, vì có thông tin cá nhân và quy tắc cho agent |

## Bạn cần làm

### Bước 1. Bảo vệ tài khoản AWS (trên console)

1. Đăng nhập console bằng **root** (email của tài khoản).
2. Bấm tên tài khoản ở góc trên bên phải, chọn **Security credentials**, rồi **Assign MFA device**. Chọn **Authenticator app** và quét mã QR bằng Google Authenticator hoặc Microsoft Authenticator.
3. Vẫn bằng root: bấm tên tài khoản, chọn **Account**. Ở mục **IAM user and role access to Billing information**, bấm **Edit**, tick **Activate IAM Access**, rồi **Update**. Nếu thiếu bước này, IAM user không xem được Billing và Budgets.
4. Vào **IAM, Users, Create user**:
   - User name: `devop2-admin`.
   - Tick **Provide user access to the AWS Management Console**, chọn **I want to create an IAM user**, đặt mật khẩu mạnh.
   - Ở bước quyền, chọn **Attach policies directly**, tick `AdministratorAccess`, rồi **Create user**.
   - Lưu lại **Console sign-in URL**, có dạng `https://<account-id>.signin.aws.amazon.com/console`.
   - **Không** tạo access key cho user này.
5. Đăng xuất root. Đăng nhập bằng `devop2-admin` qua URL ở trên. Vào **IAM, Users, devop2-admin, Security credentials, Assign MFA device** để bật MFA cho user này.
6. Từ giờ chỉ dùng `devop2-admin`. Root chỉ dùng cho những việc mà chỉ root làm được, như đổi gói hoặc đóng tài khoản.
7. Nếu console báo tài khoản đang bị giới hạn tính năng, bật **advanced features**. Việc này miễn phí nhưng không quay lại được. Tài khoản Paid plan thường đã có đủ tính năng.

### Bước 2. Cài công cụ

Mở PowerShell bình thường (không cần quyền admin) và chạy:

```powershell
winget install -e --id Hashicorp.Terraform --version 1.17.3
winget install -e --id Amazon.AWSCLI
winget install -e --id TerraformLinters.tflint
winget install -e --id Python.Python.3.13
```

Máy bạn có vẻ đã có Git và Node.js. Nếu `git --version` hoặc `node --version` báo lỗi thì cài thêm:

```powershell
winget install -e --id Git.Git
winget install -e --id OpenJS.NodeJS.LTS
```

VS Code và extension (bỏ dòng đầu nếu đã có VS Code):

```powershell
winget install -e --id Microsoft.VisualStudioCode
code --install-extension hashicorp.terraform
code --install-extension editorconfig.editorconfig
```

Checkov là công cụ viết bằng Python. Trên Windows, cài bằng pip vào thư mục của user:

```powershell
py -m pip install --user checkov
```

pip đặt lệnh `checkov` vào `%APPDATA%\Python\Python313\Scripts`. Nếu pip báo thư mục này chưa có trong PATH, thêm nó vào biến môi trường Path của user rồi mở PowerShell mới.

Không cài Checkov bằng pipx trên Windows. File `checkov.cmd` chạy bằng lệnh `python` đầu tiên tìm thấy trong PATH, không phải Python trong môi trường riêng của pipx, nên sẽ báo `ModuleNotFoundError: No module named 'checkov'`. Mỗi lần chạy, Checkov có thể in thêm dòng `File association not found for extension .py`. Dòng này vô hại.

GitHub CLI là tùy chọn, giúp tạo repo và cấu hình GitHub bằng lệnh ở các task sau:

```powershell
winget install -e --id GitHub.cli
```

Mở một PowerShell mới để PATH được cập nhật, rồi kiểm tra:

```powershell
terraform version   # Terraform v1.17.3 on windows_amd64
aws --version       # aws-cli/2.32.0 trở lên
git --version
node --version      # v20 trở lên
tflint --version
checkov --version
```

### Bước 3. Đăng nhập AWS CLI bằng credential tạm

```powershell
aws login --profile devop2
```

- Khi CLI hỏi region, nhập `ap-southeast-1`.
- Trình duyệt mở ra. Đăng nhập bằng `devop2-admin`, không dùng root.

```powershell
$env:AWS_PROFILE = "devop2"
aws sts get-caller-identity
```

Kết quả đúng có dòng `"Arn": "arn:aws:iam::<12 chữ số>:user/devop2-admin"`. Nếu Arn kết thúc bằng `:root` nghĩa là bạn đã đăng nhập nhầm bằng root: chạy `aws logout --profile devop2` rồi đăng nhập lại.

Lệnh `$env:AWS_PROFILE` chỉ có tác dụng trong cửa sổ PowerShell hiện tại. Muốn mọi cửa sổ mới tự dùng profile này thì chạy thêm:

```powershell
[Environment]::SetEnvironmentVariable("AWS_PROFILE", "devop2", "User")
```

### Bước 4. Kiểm tra quota EC2 và giá

Quota này là số vCPU tối đa cho máy On-Demand loại thường (t3 thuộc nhóm này) ở region Singapore:

```powershell
aws service-quotas get-service-quota --service-code ec2 --quota-code L-1216C47A --region ap-southeast-1 --query "Quota.Value"
```

Prod có tối đa 6 máy t3.small (12 vCPU), dev có tối đa 4 máy t3.micro (8 vCPU), và khi cập nhật app thì ASG tạm bật thêm máy mới trước khi tắt máy cũ, tới 200% số máy đang chạy. Nếu kết quả nhỏ hơn 32, xin tăng lên 32 (prod ở mức tối đa 6 máy cần tới 12 máy t3.small, tức 24 vCPU, trong lúc cập nhật). Việc xin tăng miễn phí và thường được duyệt trong vài giờ:

```powershell
aws service-quotas request-service-quota-increase --service-code ec2 --quota-code L-1216C47A --desired-value 32 --region ap-southeast-1
```

Kiểm tra giá: mở [AWS Pricing Calculator](https://calculator.aws/), chọn region **Asia Pacific (Singapore)**, tra đơn giá NAT Gateway, Application Load Balancer, t3.micro, t3.small và public IPv4. Ghi vào bảng trong `docs/evidence/task-01.md`.

Task 2 sẽ tạo AWS Budgets $20/tháng bằng Terraform. Nếu trong Billing của Paid plan có mục giới hạn chi tiêu (spend limit), bạn có thể đặt thêm.

### Bước 5. Chạy script kiểm tra

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
powershell -ExecutionPolicy Bypass -File .\scripts\check.ps1
$LASTEXITCODE
```

Kết quả mong đợi: mọi bước đều `SKIP` vì chưa có code Terraform và app, dòng cuối là `All checks passed.`, và `$LASTEXITCODE` là `0`.

`-ExecutionPolicy Bypass` cho phép chạy script lần này mà không đổi cấu hình bảo mật của máy. Nếu muốn chạy gọn bằng `.\scripts\check.ps1`, đổi policy một lần cho user của bạn: `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.

### Bước 6. Khởi tạo Git và đưa lên GitHub

Repo để public nên email trong commit ai cũng thấy. Dùng email noreply của GitHub: vào GitHub, **Settings, Emails**, tick **Keep my email addresses private**, rồi copy địa chỉ dạng `12345678+username@users.noreply.github.com`.

Trong lúc bạn làm Task 1, nhóm agent đã viết sẵn file cho các task sau (ví dụ `modules/`, `bootstrap/`, `.github/`, `docs/backlog/`). Vì vậy **không chạy `git add .`**. Commit đầu tiên chỉ gồm các file của Task 1:

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
git init -b main
git config user.name "Dinh Chi Bao"
git config user.email "<địa chỉ noreply của bạn>"
git add -- .checkov.yaml .editorconfig .gitattributes .gitignore .tflint.hcl README.md .vscode/settings.json .vscode/extensions.json scripts/check.ps1 docs/conventions.md docs/runbook.md docs/adr/0001-record-architecture-decisions.md docs/evidence/task-01.md docs/learning/task-01.md
git status
```

Trong `git status`, mục "Changes to be committed" phải có đúng các file trên. Các file khác nằm ở mục "Untracked files" là đúng, vì chúng thuộc các task sau. Nếu thấy điều gì lạ thì dừng lại và báo agent. Sau đó commit:

```powershell
git commit -m "chore: bootstrap repository skeleton"
```

Trên GitHub, tạo repo **public** tên `devop2-aws-terraform`. **Không** tick thêm README, .gitignore hay license, vì repo đã có sẵn các file này. Rồi chạy:

```powershell
git remote add origin https://github.com/<username>/devop2-aws-terraform.git
git push -u origin main
```

Nếu đã cài GitHub CLI, bạn có thể thay các bước tạo repo và push bằng: `gh auth login`, rồi `gh repo create devop2-aws-terraform --public --source . --remote origin --push`.

Task 1 commit thẳng vào `main` vì repo mới chưa có gì để review. Từ Task 2, mỗi task làm trên một branch riêng và merge qua pull request.

## Khái niệm chính

**Root user và IAM user.** Root có toàn quyền và không bị giới hạn bởi IAM policy. Mất root là mất cả tài khoản. IAM user có thể bị thu hồi hoặc giới hạn quyền, có MFA riêng, và mọi hành động được CloudTrail ghi lại theo tên user. Vì vậy công ty chỉ dùng root để thiết lập ban đầu.

**MFA.** Ngoài mật khẩu, đăng nhập còn cần mã 6 số đổi mỗi 30 giây trên điện thoại. Kẻ lấy được mật khẩu (qua phishing hoặc rò rỉ dữ liệu) vẫn không đăng nhập được.

**Credential tạm và access key dài hạn.** Access key dài hạn tồn tại cho đến khi bạn xóa nó, và thường bị lộ qua Git, log, file `.env` hay ảnh chụp màn hình. `aws login` cấp credential tạm, được CLI tự gia hạn tối đa 12 giờ. Nếu bị lộ, kẻ xấu chỉ dùng được trong thời gian ngắn. Task 13 áp dụng cùng ý tưởng cho GitHub Actions bằng OIDC.

**Profile và region.** Profile `devop2` gom thông tin đăng nhập và region mặc định dưới một cái tên. Biến `AWS_PROFILE` cho AWS CLI và Terraform biết dùng profile nào.

**Vì sao bắt buộc LF.** Task 9 có script bash chạy khi EC2 khởi động (`user_data`). Nếu file có ký tự xuống dòng kiểu Windows (CRLF), bash đọc thêm ký tự `\r` ở cuối mỗi dòng và báo lỗi như `$'\r': command not found`. `.gitattributes` buộc Git lưu LF; `.editorconfig` và cài đặt VS Code buộc editor viết LF.

**Một script kiểm tra chung.** `scripts/check.ps1` chạy giống nhau trên máy bạn và trong CI (Task 13). Lỗi được bắt trước khi bạn mở pull request, và "máy tôi chạy được" cũng có nghĩa là CI chạy được.

**Ba lớp kiểm tra tĩnh.**

| Công cụ | Bắt được gì | Ví dụ |
|---|---|---|
| `terraform validate` | Sai cú pháp, sai kiểu, tham chiếu không tồn tại | Gõ sai tên biến |
| TFLint | Lỗi theo provider và vi phạm quy ước | Instance type không tồn tại, biến thiếu description |
| Checkov | Cấu hình thiếu an toàn | Security group mở port 22 ra Internet, bucket không mã hóa |

**ADR (Architecture Decision Record).** Một file ngắn ghi lại một quyết định thiết kế: bối cảnh, quyết định, hệ quả. Người đọc repo sau này hiểu vì sao hệ thống như vậy. Khi phỏng vấn, đây cũng là tài liệu để bạn giải thích các đánh đổi.

## Câu hỏi phỏng vấn

1. **Vì sao không dùng root hằng ngày?**
   Gợi ý: root có toàn quyền, không giới hạn được bằng policy, không thu hồi được như IAM user. Dùng root hằng ngày làm tăng khả năng lộ credential mạnh nhất của tài khoản. Best practice là khóa root bằng MFA và chỉ dùng cho vài việc đặc biệt.

2. **Credential tạm an toàn hơn access key dài hạn ở điểm nào?**
   Gợi ý: credential tạm tự hết hạn, nên khi bị lộ thì thời gian bị lợi dụng ngắn. Không có secret cố định nằm trong file hay biến môi trường để rò rỉ, và không phải nhớ xoay vòng key.

3. **Bạn sẽ cấp quyền AWS cho một nhóm 10 kỹ sư thế nào?**
   Gợi ý: dùng IAM Identity Center (SSO) với permission set theo vai trò, nhóm theo team, áp dụng quyền tối thiểu, bắt buộc MFA, tách tài khoản theo môi trường bằng AWS Organizations. Project này dùng 1 IAM user vì chỉ có một người học trong một tài khoản.

4. **Vì sao chạy lint và security scan trước khi merge, thay vì sau khi deploy?**
   Gợi ý: sửa lỗi ở bước code rẻ hơn nhiều so với sửa trên môi trường đang chạy (shift-left). Một security group mở port 22 bị chặn ở pull request thì không bao giờ lên được AWS.

## Bài tự làm

1. Sau khi commit, chạy `git ls-files --eol`. Cột đầu của mọi file text phải là `i/lf`.
2. Tạo file thử `test.tfstate` trong repo, chạy `git check-ignore -v test.tfstate` để xem dòng nào trong `.gitignore` chặn nó, rồi xóa file.
3. Đọc `scripts/check.ps1` và tự trả lời: script tìm thư mục Terraform ở đâu? Vì sao TFLint được truyền `--config` bằng đường dẫn tuyệt đối? (Gợi ý: đọc comment đầu file `.tflint.hcl`.)

## Báo lại cho agent

Dán vào chat (và vào `docs/evidence/task-01.md`):

- Output các lệnh kiểm tra phiên bản ở Bước 2.
- Arn từ `aws sts get-caller-identity`, che bớt account ID.
- Giá trị quota vCPU.
- Phần Summary của `check.ps1`.
- URL repo GitHub.
- Đơn giá từ Pricing Calculator, nếu đã tra.
