# Các bước bạn phải làm: devop2-aws-terraform

File này chỉ có trên máy (nằm trong `.gitignore`). TL viết ngày 2026-12-22, rà lại ngày 2026-12-23, sau khi code Task 1–16 đã xong và commit cục bộ. Cập nhật ngày 2026-12-24 theo các sửa đổi của đợt rà soát cuối (các commit sau `9294cdd` trên `task-16-wrap-up`): alarm `low-healthy-hosts`, state mã hóa bằng SSE-KMS mặc định của bucket, budget 3 cảnh báo, ARN của role CI là secret, plan của PR và drift không lấy khóa state. Làm từ trên xuống, đánh dấu `[x]` khi xong từng ô.

## Trước khi bắt đầu

### Hiện trạng

- Code của Task 1–16 nằm trên một chuỗi branch ở máy, chưa push. Task 3 đã có sẵn trên `main` nên không có branch riêng. Task 17 (HTTPS với domain riêng) không làm trong đợt này.
- Chưa có gì được tạo trên AWS từ code này. Test của repo dùng mock provider, không gọi AWS.
- Các file `docs/evidence/task-NN.md` là khung trống. Bạn điền khi làm các bước dưới đây.

### Cách làm đã chốt

1. Đưa toàn bộ code lên `main` trước (phần B). Việc này không tốn tiền.
2. Sau đó làm phần AWS **một lượt trên code cuối của `main`**, theo thứ tự task. Không chạy lại từng task trên branch riêng của nó.
3. Vì vậy số `Plan: N to add` trong learning note của Task 2–13 là số của branch task đó, không phải số bạn sẽ thấy. Trên code cuối, test mock đếm được:

   | Thư mục | Plan từ state rỗng |
   |---|---|
   | `bootstrap/` | 43 tài nguyên (thêm 2 nếu bật cost allocation tag) |
   | `envs/dev` | 43 |
   | `envs/prod` | 45 (thêm NAT gateway và Elastic IP thứ hai) |

   Số thật ghi vào `docs/evidence/task-16.md`, mục "Resource counts".
4. Bằng chứng (evidence) và thay đổi backend của `bootstrap/` được commit trên branch `task-16-evidence` tạo từ `main` (bước B10), rồi merge bằng PR. Vì vậy chỉ điền evidence sau bước B10, khi đã đứng trên branch đó; điền sớm hơn thì bước chuyển về `main` sẽ báo xung đột với file đang sửa dở.

### Các phần

| Phần | Nội dung | Tốn tiền |
|---|---|---|
| A | Chuẩn bị máy, đăng nhập | Không |
| B | GitHub: secret scanning, issue, push và merge chuỗi branch, ruleset, branch `task-16-evidence` | Không |
| C | Tài khoản AWS (Task 1), kiểm tài nguyên còn sót | Không |
| D | Bootstrap (Task 2, phần bootstrap của Task 7, 12, 13, 14) | Vài cent mỗi tháng, cộng key KMS 1 USD/tháng |
| E | GitHub: environment, secret, rồi biến cho CI/CD (`TF_STATE_BUCKET` sau cùng) | Không |
| F | Các buổi chạy dev (Task 3–10, 12) | dev khoảng 0,128 USD/giờ |
| G | CI/CD và prod (Task 11, 13, 14, 15) | dev và prod cùng chạy khoảng 0,346 USD/giờ |
| H | Chi phí: cost allocation tag, Cost Explorer | Không |
| I | Dọn dẹp cuối, merge evidence | Không |

Giá theo giờ lấy từ `docs/cost-estimate.md`, mục 2: dev 0,1277 USD/giờ, prod 0,2181 USD/giờ, giá on-demand ở `ap-southeast-1`. Chưa tính LCU của ALB, dữ liệu qua NAT và data transfer.

### Quy tắc trong mọi bước

- **Ký hiệu:** **(thay đổi AWS)** đánh dấu lệnh hoặc cú click tạo, sửa, xóa tài nguyên AWS (có thể tốn tiền). **(thay đổi GitHub)** đánh dấu thay đổi Settings của repo (biến, secret, environment, ruleset). Bước không có nhãn chỉ đọc, hoặc chỉ tạo commit, issue, pull request. `<...>` là chỗ bạn tự điền.
- **Chạy lệnh trong cửa sổ PowerShell của bạn,** không nhờ Kiro chạy. Hook của Kiro chặn agent chạy `terraform apply`, `terraform destroy`, migrate state, `git push` và lệnh AWS CLI có ghi.
- **Đọc plan trước khi chạy.** Luôn `terraform plan -out=tfplan`, đọc dòng `Plan:` và danh sách thay đổi, rồi mới chạy đúng file đó bằng `terraform apply tfplan`. Ngoại lệ: `terraform destroy` (F17, G12, G17) và demo khóa state (D10) tự in plan rồi hỏi `yes`; đọc plan đó trước khi trả lời. Nếu plan có `to change` hoặc `to destroy` mà bạn không chờ đợi, dừng lại và gửi plan cho TL.
- **Che account ID** (12 chữ số) trước khi dán output vào evidence, issue hay chat. ARN nào cũng chứa account ID. CI đã tự che; trên máy bạn phải tự che.
- **Không ghi email vào file.** Email chỉ nằm trong biến `$env:TF_VAR_budget_email` và `$env:TF_VAR_alert_email` của cửa sổ PowerShell đang dùng.
- **Không commit** `backend.hcl`, `tfplan`, `terraform.tfstate*` hay thư mục `build/`. `.gitignore` đã chặn các file này; khi `git status` liệt kê chúng thì dừng lại.
- **Mỗi buổi có dev hoặc prod đều kết thúc bằng teardown.** NAT gateway, load balancer và máy EC2 tính tiền theo giờ, kể cả khi không có ai dùng.
- **Không bao giờ hủy `deploy-dev` hay `deploy-prod` đang chạy** (nút **Cancel workflow**), kể cả khi có vẻ chậm. Runner chỉ cho Terraform khoảng 10 giây để dừng, nên khóa state nằm lại và tài nguyên vừa tạo có thể không có trong state. Job đã bị hủy hoặc chạy quá `timeout-minutes` 60: làm theo `docs/runbook.md`, "A deployment job was cancelled or timed out (Task 16)", trước khi chạy Terraform nào khác trong môi trường đó. Từ chối (**Reject**) một `deploy-prod` còn đang chờ duyệt thì không đổi gì trên AWS (nguồn: như trên).
- **Khi gặp lỗi:** chép nguyên văn thông báo lỗi (đã che account ID) gửi TL. Đừng sửa tay trên console để "cho chạy được", vì drift detection sẽ báo, và lần deploy sau có thể ghi đè.
- **Sau khi bạn đăng nhập AWS,** TL chạy được thêm lệnh chỉ đọc giúp bạn: kiểm tài nguyên còn sót, `terraform plan`, `aws iam simulate-principal-policy` (Task 8), `aws s3api head-object` (bước D8).

## Phần A. Chuẩn bị máy (một lần, không tốn tiền)

- [ ] **A1. Sửa đường dẫn trong hook của Kiro.**
  Hook bảo vệ thư mục `.kiro` của user cũ `ab`; máy này là user `a`. Agent bị cấm sửa hook, nên bạn tự sửa.
  1. Mở `C:\Users\a\Downloads\New folder\devop2-aws-terraform\.kiro\hooks\guard-config.json` bằng VS Code hoặc Notepad.
  2. Trong mảng `protectedPaths`, đổi dòng `"C:\\Users\\ab\\.kiro",` thành `"C:\\Users\\a\\.kiro",`. Giữ nguyên hai dấu `\\`, vì JSON cần viết mỗi dấu `\` thành `\\`.
  3. Lưu file, rồi kiểm tra JSON còn hợp lệ trong PowerShell của bạn:

     ```powershell
     Get-Content "C:\Users\a\Downloads\New folder\devop2-aws-terraform\.kiro\hooks\guard-config.json" -Raw | ConvertFrom-Json
     ```

     Mong đợi: lệnh in ra `protectedPaths`, `productionKubeContexts`, `blockedCommands`, không báo lỗi. File sai cú pháp làm hook chặn **mọi** lệnh shell của agent (`agent-kit/INSTALL.md`, bước 5).
  4. Hook mới có hiệu lực từ phiên chat mới.

- [ ] **A2. (Tùy chọn) Luật quyền của Kiro.**
  Mẫu ở `agent-kit/kiro/permissions.yaml` chỉ có các luật `deny` (xóa đệ quy, `git push --force`, `terraform apply`, `terraform destroy`, lệnh AWS xóa tài nguyên...). Đây là lớp chặn thứ hai, bên cạnh hook.
  1. Chép file đó tới `C:\Users\a\.kiro\settings\permissions.yaml`. Nếu file đã có thì gộp các luật vào, không ghi đè.
  2. Đối chiếu cú pháp với https://kiro.dev/docs/permissions như comment đầu mẫu yêu cầu.

  Mẫu ghi là dành cho Kiro IDE. Kiro CLI có đọc file này không: chưa kiểm chứng.

- [ ] **A3. Kiểm tra công cụ.** Các công cụ đã được cài trên máy này ngày 2026-12-21.

  ```powershell
  terraform version   # Terraform v1.17.3
  aws --version       # aws-cli/2.32.0 trở lên (máy đang có 2.44.5)
  gh --version        # 2.108.0
  git --version
  node --version      # máy đang có v26; CI và EC2 dùng Node 24
  tflint --version    # 0.66.0
  checkov --version   # 3.4.15
  ```

  Session Manager plugin (Task 9) và k6 (Task 10) cài ở bước F0.

- [ ] **A4. (Tùy chọn) Email của Git.**
  Repo này đã dùng email noreply trong `.git/config`. Cấu hình chung của Git trên máy vẫn dùng một email không phải noreply, nên các repo khác trên máy sẽ ghi email đó vào commit. Muốn đổi: GitHub Desktop, **File > Options > Git**, hoặc `git config --global user.email "<email noreply của bạn>"`.

- [ ] **A5. Đăng nhập AWS CLI** (nguồn: `docs/runbook.md`, "Sign in to AWS from the command line"; `docs/learning/task-01.md`, bước 3).

  ```powershell
  aws login --profile devop2        # mở trình duyệt; đăng nhập bằng devop2-admin, không dùng root
  $env:AWS_PROFILE = "devop2"       # chỉ có tác dụng trong cửa sổ này
  aws sts get-caller-identity
  ```

  - Nếu CLI hỏi region, nhập `ap-southeast-1`. Máy cài lại Windows nên profile `devop2` có thể chưa có.
  - Mong đợi: `Arn` kết thúc bằng `user/devop2-admin`. Nếu kết thúc bằng `:root` thì chạy `aws logout --profile devop2` rồi đăng nhập lại.
  - Phiên kéo dài tối đa 12 giờ; hết phiên thì chạy lại `aws login --profile devop2`.
  - Nếu Terraform báo không tìm thấy credential: `aws configure export-credentials --profile devop2 --format powershell | Invoke-Expression`, rồi chạy lại lệnh Terraform.

- [ ] **A6. Đăng nhập GitHub CLI.**

  ```powershell
  gh auth login
  gh auth status
  ```

  Cần cho bước tạo issue (B4) và để đọc biến của repo (`gh variable get`). Bạn cũng có thể dùng giao diện web cho mọi bước GitHub.

## Phần B. GitHub: đưa code lên `main` (không tốn tiền)

Điều kiện: phần A xong (`gh auth login`). Chưa cần AWS. Mỗi branch tạo từ branch trước (`docs/team.md`, mục 4), nên mở và merge PR **đúng thứ tự**, mỗi lần một PR.

- [ ] B1. **Bật secret scanning và push protection** **(thay đổi GitHub)**

Repo public, nên GitHub phải chặn secret lọt vào repo (`docs/backlog/task-02.md:112`; `docs/evidence/task-16.md:94`). Vào **Settings** của repo, phần bảo mật, bật secret scanning và push protection. Tên mục và tên nút trên giao diện: chưa kiểm chứng (không file nào trong repo ghi).
Mong đợi: cả hai đang bật. Ghi vào: không có mục evidence riêng. Sau bước B10 (đã đứng trên `task-16-evidence`) mới tick dòng GitHub (dòng 2) của bảng "Owner's checklist: main steps in order" trong `docs/evidence/task-16.md`; tick sớm hơn thì `git switch main` ở B10 báo xung đột.

- [ ] B2. **Kiểm trạng thái máy (chỉ đọc)**

Trước khi push, xem thật máy đang ở đâu (`AGENTS.md`, mục 4, bước 2).
```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
git status
git branch --list
gh auth status
```
Mong đợi: `nothing to commit, working tree clean`; danh sách có `main`, `chore/agent-team`, `task-02-test-gaps`, ..., `task-16-wrap-up` (16 branch); `gh` báo đã đăng nhập. Có thay đổi chưa commit thì dừng và hỏi TL.

- [ ] B3. **Xem trước các issue (không gọi GitHub)**

Script tạo một issue cho mỗi Task 2–17, tức 16 issue, có mục tiêu và tiêu chí nghiệm thu, để mỗi PR đóng đúng issue của nó (`scripts/create-task-issues.ps1:1-11`).
```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
.\scripts\create-task-issues.ps1 -WhatIf
```
Mong đợi: 16 khối, từ `=== Task 02: Secure state bucket, bootstrap layer, budget` tới `=== Task 17: Optional: HTTPS with ACM and a custom domain`, mỗi khối có `## Goal`, `## Acceptance criteria`, `## Definition of done`; không có dòng `Created:` (chỉ in khi chạy thật, `scripts/create-task-issues.ps1:316-319`).
Nếu PowerShell không cho chạy script (execution policy): `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\create-task-issues.ps1 -WhatIf` (cách gọi script của `AGENTS.md`, mục 2; chưa kiểm chứng với `-WhatIf` của script này).

- [ ] B4. **Tạo 16 issue**
```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
.\scripts\create-task-issues.ps1
gh issue list --state all --limit 500
```
Mong đợi: 16 dòng `CREATED Task NN: ...`, rồi `Created: 16, skipped: 0`. Chạy lại không tạo trùng: script đọc tiêu đề mọi issue, cả đang mở lẫn đã đóng (`--state all --limit 500`), và in `SKIP    <tiêu đề> (already exists)` cho tiêu đề đã có (`scripts/create-task-issues.ps1:276`, `:288-291`). Ghi lại số issue của từng tiêu đề để dùng cho `Closes #`.
Nếu lỗi (`scripts/create-task-issues.ps1:268-280`): `GitHub CLI (gh) was not found` thì cài gh; `gh is not signed in. Run: gh auth login` thì đăng nhập; `Could not list the existing issues` thì kiểm tên repo và quyền. Script tự in các thông báo này cả trên Windows PowerShell 5.1: nó gọi `gh` với `$ErrorActionPreference = 'Continue'` và chỉ xét exit code, nên khi `gh` chưa đăng nhập bạn thấy `gh is not signed in. Run: gh auth login`, không phải một lỗi `NativeCommandError` của PowerShell (`scripts/create-task-issues.ps1:227-239`).

- [ ] B5. **Cách làm một pull request (đọc một lần, dùng cho B6 và B7)**

Merge bằng **Create a merge commit**, không squash, để branch sau không lặp lại thay đổi của branch trước (`docs/team.md`, mục 4). Với `<branch>` là branch đến lượt:
```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
git push -u origin <branch>
gh pr create --base main --head <branch> --web
git fetch origin
git rev-list --count origin/main..<branch>
```
1. `--web` mở trang tạo PR trong trình duyệt (cờ lấy từ `gh pr create --help`, gh 2.108.0). GitHub có tự điền mẫu `.github/pull_request_template.md` vào ô mô tả không: chưa kiểm chứng; nếu không thì chép nội dung file đó vào.
2. Điền mẫu: **What changes** và **Why** (1–2 câu, lấy từ mục "Mục tiêu" của `docs/learning/task-NN.md`); dòng `Closes #<số issue>`; **How it was tested**: CI chạy đúng `scripts/check.ps1` như trên máy (`.github/workflows/ci.yml:3-5`); **Plan result**: chưa có AWS nên chưa chạy; **Risk**, **Rollback** (ví dụ của mẫu: revert PR); tick **Checklist**.
3. Số commit của PR phải bằng kết quả `git rev-list` (chạy sau khi PR trước đã merge): PR chỉ chứa commit của branch đó (tên tab trên trang PR: chưa kiểm chứng).
4. Chờ job `checks` xanh, chọn **Create a merge commit** rồi xác nhận (tên nút xác nhận: chưa kiểm chứng).
5. Lưu URL PR và phần Summary trong log bước `Run scripts/check.ps1` (`.github/workflows/ci.yml:77`) cho mục "Pull request" và "Local checks" của `docs/evidence/task-NN.md`. Evidence được sửa trên `task-16-evidence` (B10), nên lưu tạm vào một file trong `C:\Users\a\Downloads\New folder\devop2-aws-terraform\.terraform\owner-steps\` (Git bỏ qua thư mục này).

- [ ] B6. **PR của `chore/agent-team`**

Branch đầu chuỗi, chứa file của team (`docs/team.md`, mục 4). Làm B5 với `<branch>` = `chore/agent-team`. Script chỉ tạo issue cho Task 2–17, nên xóa dòng `Closes #` trong mẫu.
Mong đợi: `checks` xanh. Đây là lần đầu chuỗi branch chạy CI trên Linux. Đỏ thì làm B8.

- [ ] B7. **PR của 14 branch task, đúng thứ tự**

Làm B5 cho từng dòng; branch sau chỉ mở PR khi branch trước đã merge. Cột "Commit" đếm lúc viết hướng dẫn (`git rev-list --count <branch trước>..<branch>`, đếm lại cho mọi dòng ngày 2026-12-24; dòng 1 tính từ `chore/agent-team`); TL thêm commit thì số tăng.

| # | Branch | Issue cho `Closes #` | Commit | Evidence |
|---|---|---|---|---|
| 1 | `task-02-test-gaps` | `Task 02: Secure state bucket, bootstrap layer, budget` | 7 | `task-02.md` |
| 2 | `task-04-network-private` | `Task 04: Network, part 2: private subnets, NAT gateway, S3 gateway endpoint` | 23 | `task-04.md` |
| 3 | `task-05-security-groups` | `Task 05: Security groups` | 12 | `task-05.md` |
| 4 | `task-06-load-balancer` | `Task 06: Application Load Balancer` | 7 | `task-06.md` |
| 5 | `task-07-app-release` | `Task 07: Node.js app and versioned release artifact` | 9 | `task-07.md` |
| 6 | `task-08-app-iam` | `Task 08: IAM role for EC2` | 7 | `task-08.md` |
| 7 | `task-09-compute` | `Task 09: Launch template and Auto Scaling Group` | 7 | `task-09.md` |
| 8 | `task-10-scaling` | `Task 10: Scaling, self-healing, zero-downtime deploys` | 9 | `task-10.md` |
| 9 | `task-11-prod` | `Task 11: prod environment from the same modules` | 11 | `task-11.md` |
| 10 | `task-12-monitoring` | `Task 12: Monitoring, alerts, cost allocation tags` | 6 | `task-12.md` |
| 11 | `task-13-ci-oidc` | `Task 13: CI for pull requests with OIDC` | 8 | `task-13.md` |
| 12 | `task-14-cd` | `Task 14: CD with production approval` | 19 | `task-14.md` |
| 13 | `task-15-drift` | `Task 15: Drift detection` | 6 | `task-15.md` |
| 14 | `task-16-wrap-up` | `Task 16: Documentation, evidence, cleanup` | 56 | `task-16.md` |

Task 3 không có branch, vì code đã ở `main`. Khi merge, `Closes #` tự đóng issue (`scripts/create-task-issues.ps1:6-7`). Mong đợi thêm:
- Từ PR của `task-13-ci-oidc`: có thêm job `plan` (ma trận `dev`, `prod`), hiện **Skipped** vì chưa có repository variable `TF_STATE_BUCKET` (`.github/workflows/ci.yml:104-107`). Lúc bị bỏ qua, GitHub hiện một dòng `plan` hay hai dòng `plan (dev)`, `plan (prod)`: chưa kiểm chứng. Đúng thiết kế. Ghi vào `docs/evidence/task-13.md`, "Pull request before the variable".
- Sau khi merge `task-14-cd`: tab **Actions** có run **CD** với 3 job đều Skipped, vì chưa có `TF_STATE_BUCKET` (và `DEV_AUTO_APPLY` cho `deploy-dev`) (`.github/workflows/cd.yml:54-57`, `:187-191`, `:360-365`). AWS không đổi gì.
- Sau khi merge `task-15-drift`: có workflow **Drift detection**, lịch 01:17 UTC (`.github/workflows/drift.yml:41`); job bị bỏ qua cho tới khi có `TF_STATE_BUCKET` ở E6 (`drift.yml:57-59`).
- PR của `task-16-wrap-up`: Summary của `checks` có `PASS  markdown links`. Ghi vào `docs/evidence/task-16.md`, "Links step fails on a broken link", ô "CI".

- [ ] B8. **Nếu `checks` đỏ**

Không merge. Mở run đỏ, log bước `Run scripts/check.ps1`, chép phần Summary và các dòng lỗi phía trên, gửi cho TL (che account ID nếu có): lần chạy đầu trên Linux có thể lộ lỗi mà máy Windows không thấy. TL sửa, commit trên branch và báo branch cần push lại:
```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
git push origin <branch>
```
Mong đợi: push mới chạy lại `checks` trên cùng PR (trigger `pull_request`, `.github/workflows/ci.yml:27-30`). Xanh rồi mới merge.

- [ ] B9. **Ruleset cho `main`** **(thay đổi GitHub)**

Từ đây không ai merge vào `main` mà không qua PR có `checks` xanh. Check `checks` chỉ hiện trong danh sách sau khi CI đã chạy ít nhất một lần (`docs/learning/task-02.md`, bước 4). **Settings**, **Rules**, **Rulesets**, **New branch ruleset**. Target: default branch. Bật:
- **Restrict deletions**;
- **Require a pull request before merging**, số approval bắt buộc 0, vì bạn làm một mình (TL quyết; tên ô số approval: chưa kiểm chứng);
- **Require status checks to pass**, thêm `checks`. Đừng thêm `plan`: job bị `if` bỏ qua (chưa có `TF_STATE_BUCKET`, PR từ fork, PR của Dependabot, `checks` đỏ) báo trạng thái thành công và không chặn merge, kể cả khi là required check, nên một required `plan` không bảo vệ được gì lúc bị bỏ qua; còn khi nó chạy, mọi lần merge, kể cả PR chỉ sửa tài liệu, sẽ phụ thuộc vào AWS và role plan (`docs/learning/task-13.md`, bước 4; `docs/runbook.md`, "CI plans for pull requests (Task 13)"; `.github/workflows/ci.yml:16-21`);
- **Block force pushes**.

Tên ruleset, trạng thái áp dụng và nút lưu: chưa kiểm chứng. Mong đợi: ruleset áp cho `main`; G4 sẽ thử nó. Ghi vào: ảnh chụp ruleset cho `docs/evidence/task-13.md`, "A pull request with a terraform fmt error cannot be merged" (ô "The ruleset of `main` lists `checks` as the only required check").

- [ ] B10. **Cập nhật `main` và tạo branch `task-16-evidence`**

Branch này giữ evidence của các phase sau và thay đổi khối `backend "s3"` trong `bootstrap/terraform.tf` ở phần D; không ai commit thẳng lên `main` (`docs/team.md`, mục 4).
```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
git switch main
git pull
git status
git switch -c task-16-evidence
git branch --show-current
```
Mong đợi: `git pull` kéo về các merge commit; `git status` sạch; branch hiện tại là `task-16-evidence`. Chưa push (G1 mới push). Điền URL các PR đã lưu ở B5 vào evidence trên branch này.

## Phần C. Tài khoản AWS (Task 1)

Không tốn tiền. Làm xong phần này trước khi deploy bất cứ thứ gì.

- [ ] C1. Kiểm tra phiên bản công cụ

Công cụ đã cài sẵn; bước này chỉ ghi phiên bản thật của máy này. Mở một PowerShell mới:

```powershell
terraform version
aws --version
git --version
node --version
tflint --version
checkov --version
```

Mong đợi: `Terraform v1.17.3` `on windows_amd64`; `aws-cli/2.32.0` trở lên, vì `aws login` cần bản này; `TFLint version 0.66.0`; Checkov `3.4.15` (nguồn: docs/learning/task-01.md, Bước 2; docs/runbook.md, "Sign in to AWS from the command line"; docs/evidence/task-01.md). Node phải từ v24, vì app khai báo `"node": ">=24"` (nguồn: app/package.json); mốc "v20 trở lên" trong learning note Task 1 là của lúc làm Task 1. Dòng `File association not found for extension .py` của Checkov là vô hại.

Ghi vào: `docs/evidence/task-01.md`, mục "Tool versions". Khối này đã có số của lần cài trước (ví dụ `v26.15.0`); dòng nào khác output thật thì thay bằng output thật.

- [ ] C2. Xác nhận bảo mật tài khoản trên console

Root có toàn quyền và IAM không giới hạn được nó, nên phải có MFA. Thiếu "IAM Access" thì `devop2-admin` không xem được Billing và Budgets, mà phần D cần Budgets. Access key dài hạn hay bị lộ qua Git, log, ảnh chụp, nên dự án chỉ dùng credential tạm (nguồn: docs/learning/task-01.md, Bước 1 và "Khái niệm chính").

1. Đăng nhập bằng root. Bấm tên tài khoản ở góc trên bên phải, **Security credentials**: phải thấy một thiết bị MFA đã gán (tên mục liệt kê thiết bị: chưa kiểm chứng). Chưa có thì **Assign MFA device**, **Authenticator app**, quét mã QR.
2. Bấm tên tài khoản, **Account**, mục **IAM user and role access to Billing information**: phải đang bật. Chưa bật thì **Edit**, tick **Activate IAM Access**, **Update**. Đăng xuất root.
3. Đăng nhập bằng `devop2-admin` qua Console sign-in URL (dạng `https://<account-id>.signin.aws.amazon.com/console`). **IAM, Users, devop2-admin, Security credentials**: có thiết bị MFA, không có access key nào (tên mục access key: chưa kiểm chứng).
4. Mở **Billing and Cost Management, Budgets**: mở được nghĩa là IAM Access ở mục 2 đã có hiệu lực.

Ghi vào: `docs/evidence/task-01.md`, mục "Account hardening": tick 4 ô.

- [ ] C3. Đăng nhập AWS CLI và kiểm tra danh tính

Nếu đã đăng nhập ở A5 và phiên còn hạn, chỉ chạy hai dòng cuối. Khi CLI hỏi region, nhập `ap-southeast-1`; trình duyệt mở ra, đăng nhập bằng `devop2-admin`, không dùng root (nguồn: docs/learning/task-01.md, Bước 3; docs/runbook.md, "Sign in to AWS from the command line").

```powershell
aws login --profile devop2
$env:AWS_PROFILE = "devop2"
aws sts get-caller-identity --region ap-southeast-1
```

Mong đợi: `"Arn": "arn:aws:iam::<12 chữ số>:user/devop2-admin"`. Arn kết thúc bằng `:root` là đăng nhập nhầm root: chạy `aws logout --profile devop2` rồi đăng nhập lại. Phiên tự gia hạn tối đa 12 giờ; `$env:AWS_PROFILE` chỉ có tác dụng trong cửa sổ hiện tại.

Ghi vào: `docs/evidence/task-01.md`, mục "Caller identity", che account ID trong `Account` và `Arn`.

- [ ] C4. Kiểm tra quota vCPU `L-1216C47A`

Quota này là số vCPU tối đa cho máy On-Demand loại thường (t3 thuộc nhóm này) ở Singapore. Prod có tối đa 6 máy t3.small (12 vCPU), dev tối đa 4 máy t3.micro (8 vCPU), và khi cập nhật app thì ASG tạm bật thêm máy mới trước khi tắt máy cũ (nguồn: docs/learning/task-01.md, Bước 4).

```powershell
aws service-quotas get-service-quota --service-code ec2 --quota-code L-1216C47A --region ap-southeast-1 --query "Quota.Value"
```

Mong đợi: một con số. Nhỏ hơn 32 thì xin tăng lên 32: prod ở `max_size` 6 cần tới 12 máy t3.small, tức 24 vCPU, trong lúc instance refresh (nguồn: docs/learning/task-01.md, Bước 4; docs/evidence/task-16.md, "Owner's checklist", dòng 3). Việc này miễn phí và thường được duyệt trong vài giờ. **(thay đổi AWS)**:

```powershell
aws service-quotas request-service-quota-increase --service-code ec2 --quota-code L-1216C47A --desired-value 32 --region ap-southeast-1
```

Output có account ID (trong `QuotaArn` và `Requester`): đừng dán nguyên văn. Xem trạng thái yêu cầu (chỉ đọc; `--query` bỏ hai trường có account ID; lệnh và giá trị `Status` như `PENDING`, `CASE_OPENED`, `APPROVED` lấy từ AWS CLI reference của `list-requested-service-quota-change-history-by-quota`, tra ngày 2026-12-23):

```powershell
aws service-quotas list-requested-service-quota-change-history-by-quota --service-code ec2 --quota-code L-1216C47A --region ap-southeast-1 --query "RequestedQuotas[].[DesiredValue,Status]" --output table
```

Khi `Status` là `APPROVED`, chạy lại lệnh `get-service-quota` để thấy giá trị mới. Phần D không tạo máy EC2 nên không phải chờ. Buổi dev cần ít nhất 16 vCPU (F1); chưa đủ thì bỏ diễn tập 3 cho tới khi được duyệt (nguồn: docs/runbook.md, "Before the drills").

Ghi vào: `docs/evidence/task-01.md`, mục "EC2 vCPU quota in ap-southeast-1 (L-1216C47A)", dòng `Value:`; nếu đã xin tăng, ghi thêm giá trị đã xin.

- [ ] C5. Kiểm tra tài nguyên còn sót từ máy cũ (chỉ đọc)

Máy cũ có thể đã tạo bucket, budget `devop2-monthly-cost` hay tài nguyên khác mà state mới không biết. Phải biết trước lần deploy đầu của `bootstrap/` (nguồn: docs/evidence/task-16.md, "Leftover check").

```powershell
aws s3api list-buckets --prefix devop2- --query "Buckets[].Name" --output text --region ap-southeast-1
aws resourcegroupstaggingapi get-resources --region ap-southeast-1 --tag-filters Key=Project,Values=devop2 --query "ResourceTagMappingList[].Tags[?Key=='Environment'].Value[]" --output text
```

Mong đợi: cả hai lệnh không in gì, tức là không có bucket `devop2-tfstate-*` hay `devop2-artifacts-*` và không có tài nguyên mang tag `Project = devop2`. Tên bucket không chứa account ID. Trên console, **Billing and Cost Management, Budgets**: không có budget `devop2-monthly-cost`.

Có bất cứ thứ gì: dừng, báo TL trước khi làm phần D. Không tự xóa budget cũ; nó không có trong state mới, và nếu còn thì bạn nhận email cảnh báo hai lần (nguồn: docs/learning/task-02.md, Bước 1; docs/runbook.md, "Bootstrap and state migration (Task 2)", bước 3). API tag trả cả tài nguyên từng có tag; nó có còn liệt kê tài nguyên đã xóa trong một thời gian không: chưa kiểm chứng (nguồn: docs/evidence/task-16.md, "4. Check the account").

Ghi vào: `docs/evidence/task-16.md`, mục "Leftover check": dán output 2 lệnh, tick 4 ô.

- [ ] C6. Hoàn tất `docs/evidence/task-01.md`

- Soát lại mọi chỗ có account ID. Mục "Unit prices in ap-southeast-1" (tra ngày 2026-12-17) và "Repository" đã có giá trị; giữ nguyên.
- Mục "scripts/check.ps1" đang là kết quả lúc làm Task 1 trên máy cũ (`Repository: C:\Devops\Devop2`, mọi bước `SKIP`). Thay khối đó bằng phần Summary của một lần chạy `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check.ps1` trên code cuối, và ghi thêm một dòng "run on the final code of `main`, <ngày>". Trên code cuối các bước không còn `SKIP`; dòng cuối phải là `All checks passed.`.
- `docs/evidence/task-16.md`: tick dòng 3 của "Owner's checklist" và dòng Task 1 của bảng "Evidence files". File được commit trên branch `task-16-evidence` ở G1.

## Phần D. Bootstrap (Task 2, và phần bootstrap của Task 7, 12, 13, 14)

`bootstrap/` tạo những thứ cấp tài khoản mà mọi môi trường dùng chung: state bucket, artifacts bucket, SSM parameter, budget, SNS topic với key KMS, OIDC provider của GitHub, ba role CI và permissions boundary. Phải làm trước `envs/dev` và `envs/prod`, vì plan của hai môi trường đọc parameter và topic do bootstrap tạo. Giữ bootstrap tốn khoảng 1 USD/tháng cho key KMS, cộng vài cent cho bucket (nguồn: docs/runbook.md, "Order of operations" và "Alert topic and alarms (Task 12)").

Trên code cuối, bootstrap được deploy một lần từ state rỗng: mock đếm 43 resource, chưa tính 2 cost allocation tag bật ở phần H (nguồn: docs/evidence/task-16.md, "Resource counts"). Các số trong learning note (Task 2: `9 to add`, Task 7: `17`, Task 12: `21`, Task 13: `27`) là số của từng branch, không dùng ở đây; learning note Task 14 đã ghi đúng 43. Lần chạy đầu dùng state cục bộ vì state bucket chưa tồn tại; sau đó chuyển state lên chính bucket đó (nguồn: docs/learning/task-02.md, "Bài toán con gà và quả trứng").

- [ ] D1. Mở terminal, kiểm tra branch và đăng nhập

Thay đổi code duy nhất của phần này là khối backend ở D5. Bạn commit nó trên branch `task-16-evidence`, branch mà phần B đã tạo từ `main`; không commit vào `main`.

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
git branch --show-current
git status --short
$env:AWS_PROFILE = "devop2"
aws sts get-caller-identity --region ap-southeast-1
```

Mong đợi: `task-16-evidence`; `git status --short` không có file nào dưới `bootstrap/` hay `envs/` (chỉ có thể có các file `docs/evidence/` bạn đã điền); Arn kết thúc bằng `user/devop2-admin`. Phiên hết hạn thì `aws login --profile devop2`. Nếu Terraform báo không tìm thấy credential hợp lệ, chạy `aws configure export-credentials --profile devop2 --format powershell | Invoke-Expression` trong cùng terminal rồi chạy lại Terraform (nguồn: docs/runbook.md, "Sign in to AWS from the command line").

- [ ] D2. Kiểm tra `bootstrap/terraform.tfvars` và đặt hai email

`repository_url` đi vào tag `Repository` của mọi resource (nguồn: bootstrap/providers.tf). `github_oidc_subject_prefix` quyết định token GitHub nào được nhận role CI; sai thì job CI báo `Not authorized to perform sts:AssumeRoleWithWebIdentity` (nguồn: docs/runbook.md, "CI plans for pull requests (Task 13)"). Mở file và so:

- `repository_url = "https://github.com/Chibao78-code/devop2-aws-terraform"` phải là URL repo của bạn.
- `github_oidc_subject_prefix = "repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476"`. Mở `https://api.github.com/repos/Chibao78-code/devop2-aws-terraform` trong trình duyệt: `owner.id` phải là `193848033`, `id` phải là `1500449476`. Hai ID đổi khi repo bị đổi tên, chuyển chủ hoặc tạo lại (nguồn: bootstrap/terraform.tfvars; bootstrap/variables.tf, mô tả của biến).
- Không có dòng `activate_cost_allocation_tags`, và đừng bao giờ thêm: công tắc giữ mặc định `false`; phần H bật tag bằng `-var` hoặc trên console, vì `terraform test` đọc file này (nguồn: comment đầu bootstrap/terraform.tfvars; docs/runbook.md, "Activate the cost allocation tags").

Giá trị nào khác thì dừng và báo TL trước khi plan; giá trị nằm trong code nên phải sửa qua pull request. Rồi đặt email:

```powershell
$env:TF_VAR_budget_email = "<email của bạn>"
$env:TF_VAR_alert_email = "<email của bạn>"
```

`budget_email` nhận cảnh báo của budget, `alert_email` nhận email của CloudWatch alarm; có thể dùng cùng địa chỉ. Hai biến chỉ sống trong cửa sổ này (nguồn: docs/runbook.md, "Bootstrap and state migration (Task 2)", bước 2). Cả hai là `sensitive`, nên plan hiện `(sensitive value)`. `alert_email` sai dạng (không đúng một `@`, có dấu cách, tên miền không có dấu chấm) thì plan dừng với `alert_email must look like name@example.com` (nguồn: bootstrap/variables.tf).

- [ ] D3. `terraform init` với state cục bộ, plan ra file và đọc plan

Khối `backend "s3"` trong `bootstrap/terraform.tf` còn đang comment, nên init dùng state cục bộ; provider được tải theo `bootstrap/.terraform.lock.hcl`. `-out=tfplan` lưu đúng kế hoạch bạn đọc; D4 chạy chính file đó, không tính lại (nguồn: docs/learning/task-14.md, "Saved plan").

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
terraform init
terraform plan -out=tfplan
```

Init mong đợi `Terraform has been successfully initialized!`. Nếu init dừng với `wsarecv: An established connection was aborted`, chạy `$env:GODEBUG = "http2client=0"` rồi init lại (nguồn: docs/runbook.md, "Troubleshooting: provider download fails").

Những gì cần thấy (nguồn: phần "kiểm trong plan" của docs/learning/task-02.md, task-07.md, task-12.md, task-13.md, task-14.md; bootstrap/outputs.tf):

- Dòng cuối `Plan: 43 to add, 0 to change, 0 to destroy.` (nguồn: docs/evidence/task-16.md, "Resource counts"). Số khác, hoặc có `to destroy`: dừng, không làm D4, gửi plan cho TL (cách xử lý như docs/learning/task-12.md, Bước 1).
- Không có `aws_ce_cost_allocation_tag`, vì công tắc đang tắt. `aws_budgets_budget.monthly` có `name = "devop2-bootstrap-monthly-budget"` và 3 khối `notification`: `ACTUAL` 80, `ACTUAL` 100 và `FORECASTED` 100 (phần trăm); email hiện `(sensitive value)` (nguồn: bootstrap/main.tf:165-191). Cảnh báo `ACTUAL` 100 có vì AWS cần khoảng 5 tuần dữ liệu mới tính được dự báo, nên ở tài khoản mới cảnh báo `FORECASTED` chưa gửi được (nguồn: docs/learning/task-02.md, "Budget và credit").
- `module.state_bucket` và `module.artifacts_bucket`, mỗi module 7 resource: bucket, versioning, mã hóa, chặn public, ownership, policy, lifecycle. Policy của mỗi bucket có 2 statement trong code, `DenyInsecureTransport` và `DenyAccessPoints` (chặn mọi request đi qua S3 access point; nguồn: modules/secure-bucket/main.tf:55, :81); D12 kiểm chúng trên console. Tên bucket có hậu tố ngẫu nhiên, nên trên state rỗng tên bucket và các policy chứa nó hiện `(known after apply)`.
- `aws_ssm_parameter.artifacts_bucket_name`: `name = "/devop2/artifacts-bucket-name"`, `type = "String"`.
- `aws_kms_key.alerts`: `enable_key_rotation = true`, `deletion_window_in_days = 7`, policy có 2 statement `AccountManagesTheKey` và `CloudWatchAlarmsUseTheKey`. Policy này in account ID (`arn:aws:iam::<account>:root`): che trước khi dán. `aws_sns_topic.alerts`: `name = "devop2-alerts"`. `aws_sns_topic_subscription.alert_email`: `protocol = "email"`, `endpoint = (sensitive value)`.
- `aws_iam_openid_connect_provider.github`: `url = "https://token.actions.githubusercontent.com"`, `client_id_list = ["sts.amazonaws.com"]`. Role `devop2-ci-plan`, `devop2-ci-apply-dev`, `devop2-ci-apply-prod` có `max_session_duration = 3600`; `assume_role_policy` hiện `(known after apply)` vì chứa ARN của OIDC provider.
- Inline policy `terraform-state-lock` và `deny-bootstrap-state` cho `devop2-ci-plan`; `manage-workload-roles`, `terraform-state`, `protect-bootstrap` cho mỗi role apply; attachment `policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"`; `aws_iam_policy.workload_boundary` có `name = "devop2-workload-boundary"`.
- Output `ci_plan_role_arn`, `ci_apply_dev_role_arn`, `ci_apply_prod_role_arn`, `github_oidc_provider_arn`, `workload_boundary_policy_arn` hiện `(sensitive value)`, vì có account ID.

Ghi vào: dòng init vào `docs/evidence/task-12.md` và `docs/evidence/task-14.md`, mục "Bootstrap plan and apply" (hai file này đòi các dòng của lần deploy đầu). Dòng `Plan:` vào hai mục đó, vào `docs/evidence/task-02.md` ("Bootstrap apply"), và vào `docs/evidence/task-16.md` ("Resource counts", dòng `bootstrap/`, cột "Real "Plan:" line").

- [ ] D4. Chạy plan đã lưu, rồi đọc output **(thay đổi AWS)**

```powershell
terraform apply tfplan
terraform output -raw state_bucket_name
terraform output artifacts_bucket_name
terraform output alerts_topic_name
terraform output workload_boundary_policy_name
```

Mong đợi: `Apply complete! Resources: 43 added, 0 changed, 0 destroyed.` (nguồn: docs/learning/task-14.md, Bước 1). Output: `devop2-tfstate-<hex>` và `devop2-artifacts-<hex>` với cùng 6 ký tự hex (nguồn: bootstrap/main.tf, `random_id.suffix`; docs/learning/task-02.md, task-07.md); `devop2-alerts`; `devop2-workload-boundary`. Tên bucket không chứa account ID nên dán được. Các output chứa ARN là sensitive, nhưng `terraform output -raw <tên>` vẫn in ra; phần E chép chúng thẳng vào form, không dán vào file hay chat (nguồn: bootstrap/outputs.tf). AWS Notifications gửi email xác nhận tới `alert_email`. Chưa bấm gì trong email đó: đọc D9 trước. Nếu chọn cách xác nhận bằng AWS CLI (an toàn hơn), làm D9 ngay sau bước này, vì token trong link chỉ sống ngắn (nguồn: docs/runbook.md, "Optional: confirm so that unsubscribing needs AWS credentials"; thời hạn cụ thể: chưa kiểm chứng).

Ghi vào: dòng `Apply complete!` vào ba file như D3 (02, 12, 14). `state_bucket_name` vào `docs/evidence/task-02.md` ("Bootstrap apply"); `artifacts_bucket_name` vào `docs/evidence/task-07.md` ("Bootstrap plan and apply").

- [ ] D5. Viết `bootstrap/backend.hcl` và bỏ comment khối `backend "s3"`

Khối backend không đọc được biến, nên tên bucket được truyền lúc `init` bằng `backend.hcl` (partial backend configuration). File này nằm trong `.gitignore`, không bao giờ bị commit (nguồn: docs/runbook.md, "Backend configuration file (Task 2)").

```powershell
$bucket = terraform "-chdir=C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap" output -raw state_bucket_name
Set-Content -Path "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap\backend.hcl" -Value "bucket = `"$bucket`"" -Encoding ascii
Get-Content -Path "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap\backend.hcl"
```

Mong đợi: đúng một dòng `bucket = "devop2-tfstate-<hex>"`. Rồi mở `bootstrap/terraform.tf`, bỏ `# ` ở đầu 5 dòng của khối `backend "s3"`, giữ nguyên đoạn comment giải thích phía trên. Khối không có dòng `bucket`; tên bucket lấy từ `backend.hcl` (nguồn: bootstrap/terraform.tf; docs/runbook.md, "Bootstrap and state migration (Task 2)", bước 4). Khối cũng không có `encrypt` và `kms_key_id`, có chủ đích: không có chúng, S3 mã hóa state và file khóa bằng SSE-KMS mặc định của bucket; với `encrypt = true` mà không có `kms_key_id`, Terraform gửi header `AES256` và state thành SSE-S3. Đừng thêm dòng `encrypt` (nguồn: comment trong bootstrap/terraform.tf; docs/runbook.md, "Backend configuration file (Task 2)"; ADR 0002, "Update 2026-12-24"). Kết quả:

```hcl
  backend "s3" {
    key          = "bootstrap/terraform.tfstate"
    region       = "ap-southeast-1"
    use_lockfile = true
  }
```

```powershell
terraform fmt -check -recursive -diff
git status --short
```

Mong đợi: `terraform fmt` không in gì. Trong `git status --short`, file code duy nhất thay đổi là `terraform.tf` (Git in đường dẫn tính từ thư mục hiện tại, tức `bootstrap/terraform.tf`); file evidence đã điền hiện dạng `../docs/evidence/...`. `backend.hcl`, `tfplan` và file state không hiện ra vì `.gitignore` bỏ qua chúng.

- [ ] D6. Chuyển state lên S3, xóa bản cục bộ, commit khối backend **(thay đổi AWS)**

```powershell
terraform init -migrate-state -backend-config=backend.hcl
terraform state list
aws s3 ls s3://<tên state bucket>/bootstrap/ --region ap-southeast-1
```

Khi Terraform hỏi có chép state hiện có sang backend mới không, trả lời `yes`; lệnh này ghi object state vào bucket. Mong đợi: `terraform state list` liệt kê các resource; `aws s3 ls` có `terraform.tfstate` (nguồn: docs/runbook.md, "Bootstrap and state migration (Task 2)", bước 5).

Chỉ khi đã thấy `terraform.tfstate` trong bucket, xóa hai bản cục bộ. Git bỏ qua chúng, nhưng chúng vẫn chứa toàn bộ state, kể cả hai email ở dạng chữ thường (nguồn: như trên, bước 6; comment trong bootstrap/main.tf trên `deny_bootstrap_state_statement`). Nguồn chỉ ghi "xóa"; `Remove-Item` là lệnh PowerShell thường. Nếu không có `terraform.tfstate.backup`, lệnh thứ hai báo không tìm thấy file: bỏ qua lỗi đó.

```powershell
Remove-Item -LiteralPath "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap\terraform.tfstate"
Remove-Item -LiteralPath "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap\terraform.tfstate.backup"
terraform state list
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
git add -- bootstrap/terraform.tf
git commit -m "chore(bootstrap): enable the s3 backend"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
```

Mong đợi: `terraform state list` vẫn in danh sách như trên, vì giờ nó đọc từ S3. Commit nằm trên `task-16-evidence`; message theo Conventional Commits (`docs/conventions.md`), câu chữ là đề xuất.

Ghi vào: `docs/evidence/task-02.md`, mục "State migration": output của `init -migrate-state` và của `terraform state list`.

- [ ] D7. Plan lại trên state ở S3

Kiểm rằng state trên S3 khớp với AWS. Đây cũng là lần chạy sau khi chuyển state mà evidence Task 7 và 13 đòi (nguồn: docs/evidence/task-07.md và task-13.md, "Bootstrap plan and apply").

```powershell
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

Mong đợi: `Terraform has been successfully initialized!` và `No changes.`. Không có thay đổi thì không chạy file plan. Có thay đổi: dừng, gửi plan cho TL.

Ghi vào: `docs/evidence/task-07.md` và `docs/evidence/task-13.md`, mục "Bootstrap plan and apply": dòng init và `No changes.`; ở chỗ dòng `Apply complete!`, ghi "not run: no changes".

- [ ] D8. Kiểm mã hóa của object state (R2-08)

Các khối backend không đặt `encrypt`, nên S3 mã hóa object state và file khóa bằng mã hóa mặc định của state bucket: SSE-KMS với key `aws/s3` do AWS quản lý và S3 Bucket Key. Finding R2-08 ghi rằng `encrypt = true` có thể làm state được ghi bằng SSE-S3 thay vì SSE-KMS; khi không có `kms_key_id`, Terraform gửi header `AES256`, và đợt rà soát cuối đã bỏ `encrypt` khỏi các khối backend. `--query` bỏ trường `SSEKMSKeyId`, trường có account ID (nguồn: docs/evidence/task-16.md, "State encryption check"; docs/runbook.md, "Backend configuration file (Task 2)").

```powershell
aws s3api head-object --bucket <tên state bucket> --key bootstrap/terraform.tfstate --query "[ServerSideEncryption,BucketKeyEnabled]" --output text --region ap-southeast-1
```

Mong đợi: `aws:kms` và `True` (`BucketKeyEnabled` là `true`; `--output text` in thành `True`). Cột đầu là `AES256` (SSE-S3) nghĩa là backend vẫn gửi header mã hóa: báo TL, gửi kèm output.

Ghi vào: `docs/evidence/task-16.md`, mục "State encryption check": dán output, tick 2 ô.

- [ ] D9. Xác nhận email subscription của SNS

AWS chỉ gửi tới một địa chỉ khi chủ địa chỉ đồng ý; Terraform không bấm link thay bạn được (nguồn: docs/learning/task-12.md, Bước 2). Chọn một trong hai cách **trước khi** bấm gì trong email "AWS Notification - Subscription Confirmation" ở hộp thư của `alert_email` (nguồn: docs/runbook.md, "Confirm the email subscription"; docs/evidence/task-12.md, "Email subscription"):

- **Cách 1, link:** bấm **Confirm subscription** trong email **(thay đổi AWS)**. Đủ để cảnh báo hoạt động. Nhưng mọi email alarm đều có link unsubscribe, và sau khi xác nhận bằng link, một cú bấm vào link đó (của người, hoặc của bộ quét thư tự mở link) hủy subscription mà không cần credential; từ đó không còn email alarm nào tới. `Deny` của `sns:Unsubscribe` trong `protect-bootstrap` chỉ ràng buộc các role CI, không ràng buộc link đó.
- **Cách 2, AWS CLI (an toàn hơn, tùy chọn):** xác nhận qua API với `--authenticate-on-unsubscribe true`. Khi đó chỉ chủ topic và chủ subscription hủy được địa chỉ này, và việc hủy cần xác thực AWS (nguồn: docs/runbook.md, "Optional: confirm so that unsubscribing needs AWS credentials", theo AWS CLI reference của `confirm-subscription`, tra ngày 2026-12-24). Làm ngay sau D4, vì token sống ngắn:
  1. Trong email, chuột phải vào link **Confirm subscription**, chép địa chỉ link, **không mở nó**. Token là phần sau `Token=`, tới dấu `&` kế tiếp hoặc tới hết địa chỉ.
  2. Tìm ARN của topic (chỉ đọc). `$topic` chứa account ID: đừng dán.

     ```powershell
     $topic = aws sns list-topics --query "Topics[?ends_with(TopicArn, ':devop2-alerts')].TopicArn | [0]" --output text --region ap-southeast-1
     ```

  3. Xác nhận, đăng nhập bằng `devop2-admin` **(thay đổi AWS)**. Output là ARN của subscription, có account ID: đừng dán.

     ```powershell
     aws sns confirm-subscription --topic-arn $topic --token "<token ở bước 1>" --authenticate-on-unsubscribe true --region ap-southeast-1
     ```

  4. Kiểm (chỉ đọc); lệnh cuối phải in `true`:

     ```powershell
     $sub = aws sns list-subscriptions-by-topic --topic-arn $topic --query "Subscriptions[?Protocol=='email'].SubscriptionArn | [0]" --output text --region ap-southeast-1
     aws sns get-subscription-attributes --subscription-arn $sub --query "Attributes.ConfirmationWasAuthenticated" --output text --region ap-southeast-1
     ```

  Token hết hạn trước khi bạn kịp xác nhận: cách gửi lại email xác nhận chưa có trong tài liệu của repo (chưa kiểm chứng); báo TL.

Với cả hai cách, rồi chạy:

```powershell
aws sns list-subscriptions --region ap-southeast-1 --query "Subscriptions[?Protocol=='email'].[Protocol,contains(SubscriptionArn, 'PendingConfirmation')]" --output table
```

Mong đợi: cột thứ hai `False`. Còn `True` thì chưa email cảnh báo nào tới được (nguồn: docs/runbook.md, "Confirm the email subscription"). Đã xác nhận bằng link thì thỉnh thoảng chạy lại lệnh này để biết địa chỉ còn đăng ký không (nguồn: như trên). Thân email và ARN của subscription có account ID: che nếu chụp ảnh (nguồn: docs/evidence/task-12.md, đoạn đầu).

Ghi vào: `docs/evidence/task-12.md`, mục "Email subscription": dòng "Confirmed by (link or AWS CLI)", dán bảng, tick ô "The SNS console shows the subscription as Confirmed"; với cách 2, dán output `true` và tick ô `ConfirmationWasAuthenticated`.

- [ ] D10. Demo khóa state

Với `use_lockfile = true`, khóa là object `<key>.tflock` trong bucket: chỉ một tiến trình tạo được, tiến trình kia nhận lỗi (nguồn: docs/learning/task-02.md, "Locking"). Terminal 1 là cửa sổ đang dùng, trong `bootstrap/`. Sau D7 bootstrap không có thay đổi, nên `terraform apply` không có `-var` sẽ in `No changes.` rồi thoát mà không giữ khóa. `-var` dưới đây tạo đúng một thay đổi tại chỗ (số tiền của budget, 20 thành 25) để Terraform dừng ở prompt và giữ khóa (nguồn: docs/runbook.md, "Verify state locking (Task 2)", bước 1). Lệnh chỉ thay đổi AWS nếu bạn trả lời `yes`; ở đây bạn trả lời `no`:

```powershell
terraform apply -var="monthly_budget_usd=25"
```

Mong đợi: plan có `Plan: 0 to add, 1 to change, 0 to destroy.` (chỉ `aws_budgets_budget.monthly`), rồi prompt `Enter a value`. Để nó chờ ở đó. Mở terminal 2; biến môi trường chỉ sống trong từng cửa sổ, nên đặt lại:

```powershell
$env:AWS_PROFILE = "devop2"
$env:TF_VAR_budget_email = "<email của bạn>"
$env:TF_VAR_alert_email = "<email của bạn>"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
terraform plan
aws s3 ls s3://<tên state bucket>/bootstrap/ --region ap-southeast-1
```

Mong đợi: `terraform plan` lỗi `Error acquiring the state lock`, kèm lock ID và người đang giữ khóa; bucket có `terraform.tfstate.tflock`. Quay lại terminal 1, gõ `no`: Terraform không đổi gì trên AWS, trả khóa và xóa object `.tflock` (nguồn: docs/runbook.md, "Verify state locking (Task 2)"). Lỡ gõ `yes` thì budget thành 25 USD: chạy `terraform plan -out=tfplan` (không có `-var`), kiểm plan chỉ đổi budget về 20, rồi `terraform apply tfplan` **(thay đổi AWS)**.

Nếu một lần chạy bị treo để lại khóa cũ: kiểm không còn tiến trình Terraform nào, rồi người sở hữu lần chạy đó gỡ bằng `terraform force-unlock <LOCK_ID>` **(thay đổi AWS)** (nguồn: như trên).

Ghi vào: `docs/evidence/task-02.md`, mục "State lock": dán lỗi của terminal 2, tick ô `.tflock`. Chụp màn hình lỗi và object `.tflock` (nguồn: docs/learning/task-02.md, Bước 3).

- [ ] D11. Viết `backend.hcl` cho `envs/dev` và `envs/prod`

Hai môi trường dùng chung state bucket, mỗi root một key (`dev/terraform.tfstate`, `prod/terraform.tfstate`); không file `.tf` nào phải sửa (nguồn: envs/dev/terraform.tf; envs/prod/terraform.tf; docs/runbook.md, "Bootstrap and state migration (Task 2)", bước 7).

```powershell
$bucket = terraform "-chdir=C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap" output -raw state_bucket_name
Set-Content -Path "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev\backend.hcl" -Value "bucket = `"$bucket`"" -Encoding ascii
Set-Content -Path "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\prod\backend.hcl" -Value "bucket = `"$bucket`"" -Encoding ascii
Get-Content -Path "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev\backend.hcl", "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\prod\backend.hcl"
```

Mong đợi: hai dòng giống hệt dòng trong `bootstrap/backend.hcl`. `terraform init -backend-config=backend.hcl` của từng môi trường chạy ở các buổi dev và prod sau.

- [ ] D12. Console: hai bucket, budget, parameter, key và topic

- S3, state bucket, tab **Properties**: Bucket Versioning: Enabled; Default encryption: SSE-KMS, Bucket Key: Enabled. Tab **Permissions**: Block all public access: On; Object Ownership: Bucket owner enforced; bucket policy có `DenyInsecureTransport` và `DenyAccessPoints` (nguồn: docs/learning/task-02.md, Bước 1; docs/evidence/task-02.md). Ghi vào `docs/evidence/task-02.md`, "Bucket settings (console screenshots or CLI output)".
- **Billing and Cost Management, Budgets**: `devop2-bootstrap-monthly-budget`, 20 USD, 3 cảnh báo: 80% chi phí thật, 100% chi phí thật, 100% chi phí dự báo (nguồn: docs/evidence/task-02.md, "Budget"; bootstrap/main.tf:165-191). Ghi vào `docs/evidence/task-02.md`, "Budget".
- S3, bucket `devop2-artifacts-<hex>` cùng `<hex>` với state bucket, cùng 5 cài đặt trên, kể cả `DenyInsecureTransport` và `DenyAccessPoints` trong bucket policy. Systems Manager, **Parameter Store**: `/devop2/artifacts-bucket-name`, type String, giá trị bằng tên artifacts bucket. Ghi vào `docs/evidence/task-07.md`, "Artifacts bucket and parameter (console screenshots or CLI output)".
- KMS console, **Customer managed keys**: alias `alias/devop2-alerts`, key rotation enabled. SNS console, **Topics**: `devop2-alerts`, encryption enabled với key đó. Ghi vào `docs/evidence/task-12.md`, hai ô dưới "Bootstrap plan and apply"; ARN của topic và key có account ID, che trong ảnh.

Cách bằng CLI cho parameter; `--query` bỏ ARN có account ID (nguồn: docs/evidence/task-07.md):

```powershell
aws ssm get-parameter --region ap-southeast-1 --name /devop2/artifacts-bucket-name --query "Parameter.[Name,Type,Value]" --output table
```

- [ ] D13. IAM: OIDC provider và role `devop2-ci-plan`

Console (nguồn: docs/evidence/task-13.md, "IAM checks"): IAM, **Identity providers**: `token.actions.githubusercontent.com`, audience `sts.amazonaws.com`. IAM, **Roles**, `devop2-ci-plan`, **Permissions**: managed policy `ReadOnlyAccess` và hai inline policy `terraform-state-lock`, `deny-bootstrap-state`, không gì khác. **Trust relationships**: một statement `StringEquals`, audience `sts.amazonaws.com`, đúng hai subject `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:pull_request` và `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:ref:refs/heads/main`; không có `StringLike`, không có `*`.

```powershell
aws iam get-role --role-name devop2-ci-plan --query "Role.AssumeRolePolicyDocument.Statement[].Condition" --output json
aws iam list-attached-role-policies --role-name devop2-ci-plan --query "AttachedPolicies[].PolicyName" --output text
aws iam list-role-policies --role-name devop2-ci-plan --query "PolicyNames" --output text
```

Mong đợi: một khối `StringEquals` có `aud` là `sts.amazonaws.com` và đúng 2 `sub`; `ReadOnlyAccess`; `deny-bootstrap-state terraform-state-lock` (nguồn: docs/learning/task-14.md, Bước 1). Output lệnh đầu không có ARN, không cần che.

Ghi vào: `docs/evidence/task-13.md`, mục "IAM checks (console screenshots or CLI output)".

- [ ] D14. IAM: permissions boundary và hai role apply

Console (nguồn: docs/evidence/task-14.md, "IAM checks"): `devop2-workload-boundary` là customer managed policy (tên menu IAM chứa nó: chưa kiểm chứng). `devop2-ci-apply-dev` và `devop2-ci-apply-prod`, **Trust relationships**: mỗi role đúng một subject với `StringEquals`, kết thúc bằng `:environment:dev` hoặc `:environment:prod`. Mỗi role apply có `PowerUserAccess` là managed policy duy nhất và đúng 3 inline policy `manage-workload-roles`, `terraform-state`, `protect-bootstrap`.

Policy simulator chỉ tính toán, không tạo gì. Chạy trong `bootstrap/`, vì `terraform output` đọc state của bootstrap. `$roleArn` chứa account ID: không dán biến này hay dòng lệnh chưa che (nguồn: docs/evidence/task-14.md, "Deployment roles and bootstrap resources (policy simulation)").

```powershell
aws iam get-role --role-name devop2-ci-apply-dev --query "Role.AssumeRolePolicyDocument.Statement[].Condition" --output json
aws iam get-role --role-name devop2-ci-apply-prod --query "Role.AssumeRolePolicyDocument.Statement[].Condition" --output json
$roleArn = aws iam get-role --role-name devop2-ci-apply-prod --query "Role.Arn" --output text
$stateBucket = terraform output -raw state_bucket_name
$artifactsBucket = aws ssm get-parameter --region ap-southeast-1 --name /devop2/artifacts-bucket-name --query "Parameter.Value" --output text
aws iam simulate-principal-policy --policy-source-arn $roleArn --action-names s3:PutBucketPolicy --resource-arns "arn:aws:s3:::$stateBucket" "arn:aws:s3:::$artifactsBucket" --query "EvaluationResults[].ResourceSpecificResults[].[EvalResourceName,EvalResourceDecision]" --output table
aws iam simulate-principal-policy --policy-source-arn $roleArn --action-names s3:PutObject --resource-arns "arn:aws:s3:::$artifactsBucket/app/prod/app-test.zip" --query "EvaluationResults[].ResourceSpecificResults[].[EvalResourceName,EvalResourceDecision]" --output table
```

Mong đợi: hai khối `StringEquals`, mỗi khối một `sub`; `s3:PutBucketPolicy` trên cả hai bucket là `explicitDeny`; `s3:PutObject` dưới `app/prod/` là `allowed`. Muốn kiểm kỹ hơn: docs/learning/task-14.md, Bước 1, có 8 lệnh simulator kèm kết quả mong đợi.

Ghi vào: `docs/evidence/task-14.md`, mục "IAM checks (console screenshots or CLI output)" và "Deployment roles and bootstrap resources (policy simulation)".

- [ ] D15. Đánh dấu tiến độ

`docs/evidence/task-16.md`, "Owner's checklist": tick dòng 4. Bảng "Evidence files": tick Task 2 khi đã điền đủ, kể cả "Local checks" và "Pull request" ở phần evidence. Task 7, 12, 13, 14 còn các mục của dev, prod và GitHub ở các phần sau. Các file evidence được commit trên `task-16-evidence` ở G1; `backend.hcl` không bao giờ được commit. Từ 24 giờ sau D4, bạn có thể làm H1 sớm, không cần chờ tới phần H (lý do ở H1).

## Phần E. GitHub settings cho CI/CD (Task 13, 14; không tốn tiền)

Điều kiện: phần D xong: `bootstrap/` đã deploy và state đã ở S3 (có `bootstrap/backend.hcl`). Mọi trang ở đây: **Settings**, **Secrets and variables**, **Actions**, tab **Secrets** hoặc **Variables** (riêng environment: **Settings**, **Environments**).

**Thứ tự bắt buộc: environment, rồi secret, rồi `DEV_AUTO_APPLY`, `TF_STATE_BUCKET` sau cùng** (`docs/runbook.md`, "CI plans for pull requests (Task 13)" và "CD deployments (Task 14)", "One-time setup"). Lý do:
- `TF_STATE_BUCKET` là công tắc của mọi job cần AWS: `plan` của `ci.yml`, cả 3 job của `cd.yml` và `drift` (`.github/workflows/ci.yml:104-107`, `cd.yml:54-57`, `:187-191`, `:360-365`, `drift.yml:57-59`). `if` của job đọc được `vars` nhưng không đọc được `secrets`, nên một variable phải làm công tắc.
- Có variable mà chưa có secret thì job chạy và lỗi ở bước **Configure AWS credentials**, thay vì bị bỏ qua.
- Một job nêu tên environment chưa tồn tại sẽ tạo environment đó **không có** protection rule, nên một run CD chạy tay có thể tới `deploy-prod` mà không cần người duyệt.

Ba ARN của role là **repository secret**, không phải variable. ARN không phải credential nhưng chứa account ID, và runner in input của mọi bước ở đầu log công khai trước khi action kịp che account ID; GitHub che secret ở đó, còn variable thì in nguyên văn. Tên bucket không có account ID nên vẫn là variable (`docs/runbook.md`, "CI plans for pull requests (Task 13)"; `docs/learning/task-13.md`, bước 2). Chép ARN thẳng từ terminal vào ô của GitHub, không ghi vào file, không dán vào chat. GitHub không bao giờ hiện lại giá trị secret; muốn đổi thì lưu giá trị mới đè lên.

Dòng 5 của "Owner's checklist" trong `docs/evidence/task-16.md` liệt kê secret trước environment. Nguồn chỉ đòi cả hai có trước `TF_STATE_BUCKET`, nên thứ tự nào giữa hai nhóm đó cũng được; hướng dẫn này theo thứ tự "One-time setup" của runbook.

- [ ] E1. **Environment `dev`** **(thay đổi GitHub)**

Job `deploy-dev` chạy trong environment `dev`, nên token của nó có `sub` `<prefix>:environment:dev`, `sub` duy nhất mà role `devop2-ci-apply-dev` tin (`.github/workflows/cd.yml:60-63`). **Settings**, **Environments**, **New environment**, tên `dev`. Mục **Deployment branches and tags**: chọn **Selected branches and tags**, **Add deployment branch or tag rule**, nhập `main`. Không thêm reviewer (`docs/runbook.md`, "One-time setup", bước 1).

- [ ] E2. **Environment `prod`** **(thay đổi GitHub)**

**New environment**, tên `prod`. Bật **Required reviewers**, thêm chính bạn. Để trống **Prevent self-review**: bạn làm một mình, bật thì không ai duyệt được. Thêm rule branch `main` như `dev`. Bấm **Save protection rules**. Repo public nên gói Free dùng được environment và required reviewers (`docs/learning/task-14.md`, bước 2; `docs/runbook.md`, "One-time setup", bước 2).

- [ ] E3. **Ba secret ARN của role CI** **(thay đổi GitHub)**

```powershell
aws login --profile devop2
$env:AWS_PROFILE = "devop2"
aws sts get-caller-identity --region ap-southeast-1
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
terraform init -backend-config=backend.hcl
terraform output -raw ci_plan_role_arn
terraform output -raw ci_apply_dev_role_arn
terraform output -raw ci_apply_prod_role_arn
```
Mong đợi: `Arn` kết thúc bằng `user/devop2-admin`; ba ARN của role, mỗi lệnh một dòng. Output có ARN được đánh dấu sensitive, nhưng `-raw` vẫn in ra (`docs/runbook.md`, "CI plans for pull requests (Task 13)"). Tab **Secrets**, **New repository secret**, mỗi role một secret:

| Tên | Giá trị |
|---|---|
| `AWS_PLAN_ROLE_ARN` | output của `ci_plan_role_arn` |
| `AWS_APPLY_DEV_ROLE_ARN` | output của `ci_apply_dev_role_arn` |
| `AWS_APPLY_PROD_ROLE_ARN` | output của `ci_apply_prod_role_arn` |

Mong đợi: tab Secrets liệt kê ba tên, không hiện giá trị. Không tạo variable nào tên `AWS_*_ROLE_ARN`: workflow đọc ARN từ `secrets` (`.github/workflows/ci.yml:147`, `cd.yml:99`, `:226`, `:404`, `drift.yml:99`).

- [ ] E4. **Secret `PLAN_ENCRYPTION_KEY`** **(thay đổi GitHub)**

`plan-prod` mã hóa file plan của prod bằng key này trước khi upload, vì file plan chứa giá trị nhạy cảm ở dạng chữ thường (`docs/learning/task-14.md`, bước 3; `docs/runbook.md`, "One-time setup", bước 4). Tạo key ngẫu nhiên, chép thẳng vào clipboard, không hiện ra màn hình:
```powershell
$bytes = New-Object byte[] 32
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$rng.GetBytes($bytes)
$rng.Dispose()
[Convert]::ToBase64String($bytes) | Set-Clipboard
```
Tab **Secrets**, **New repository secret**, tên `PLAN_ENCRYPTION_KEY`, dán giá trị, **Add secret**. Rồi xóa clipboard:
```powershell
Set-Clipboard -Value " "
```
Mong đợi: tab Secrets có 4 tên: `AWS_PLAN_ROLE_ARN`, `AWS_APPLY_DEV_ROLE_ARN`, `AWS_APPLY_PROD_ROLE_ARN`, `PLAN_ENCRYPTION_KEY`; GitHub không bao giờ hiện lại giá trị. Thiếu secret này thì `plan-prod` báo `The repository secret PLAN_ENCRYPTION_KEY is not set` (`docs/runbook.md`, "If a job fails").

- [ ] E5. **Variable `DEV_AUTO_APPLY` = `false`** **(thay đổi GitHub)**

Tab **Variables**, **New repository variable**, tên `DEV_AUTO_APPLY`, giá trị `false` (`docs/runbook.md`, "One-time setup", bước 3). Kiểm:
```powershell
gh variable get DEV_AUTO_APPLY
```
Mong đợi: `false`. Với `false`, merge không dựng dev, nên không tốn tiền theo giờ (`docs/runbook.md`, "Turn dev deployments on and off").

- [ ] E6. **Variable `TF_STATE_BUCKET`, sau cùng** **(thay đổi GitHub)**

Chỉ làm khi E1–E5 đã xong: từ lúc có biến này, các job của CI, CD và drift bắt đầu chạy (xem lý do ở đầu phần E).
```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
terraform output -raw state_bucket_name
```
Mong đợi: `devop2-tfstate-<hex>`. Tab **Variables**, **New repository variable**, tên `TF_STATE_BUCKET`, dán tên bucket. Kiểm:
```powershell
gh variable get TF_STATE_BUCKET
```
Mong đợi: đúng tên bucket ở trên (tên bucket không chứa account ID). Tab Variables chỉ có `DEV_AUTO_APPLY` và `TF_STATE_BUCKET`. Từ giờ workflow **Drift detection** chạy theo lịch mỗi ngày lúc 01:17 UTC (08:17 giờ UTC+7); khi dev và prod đã gỡ, cả hai job ghi `skipped: <env> has no state (state is empty) ...` (`docs/runbook.md`, "Handling drift (Task 15)"). Push lên `main` cũng chạy CD; với `DEV_AUTO_APPLY` = `false` và prod rỗng, `deploy-dev` Skipped và `plan-prod` ghi `skipped: prod state is empty` (`docs/runbook.md`, "Build prod for the first time, or again after a teardown").

Ghi vào cho E1–E6:
- `docs/evidence/task-13.md`, "Repository secret and variable": tick ô "The secret `AWS_PLAN_ROLE_ARN` was created before the variable `TF_STATE_BUCKET`", ảnh tab **Secrets** (có `AWS_PLAN_ROLE_ARN`) và tab **Variables** (có `TF_STATE_BUCKET`, không có variable `AWS_*_ROLE_ARN`).
- `docs/evidence/task-14.md`, "GitHub settings": ảnh trang Environments (`dev`, `prod`), tab Variables (chỉ `TF_STATE_BUCKET` và `DEV_AUTO_APPLY`), tab Secrets (3 ARN và `PLAN_ENCRYPTION_KEY`, chỉ hiện tên).
- `docs/evidence/task-15.md`, "Workflow on main": ô "Before the first run: the variable `TF_STATE_BUCKET` and the secret `AWS_PLAN_ROLE_ARN` exist".
- Tick dòng 5 của "Owner's checklist" trong `docs/evidence/task-16.md`.

## Phần F. Các buổi chạy dev (Task 3–10 và 12)

Phần này dựng `envs/dev` một lần trên code cuối của `main`, chạy các kiểm tra và diễn tập của Task 3–10 và 12, điền evidence, rồi gỡ dev. Điều kiện trước: `bootstrap/` đã deploy (D4), email subscription đã xác nhận (D9), đã có `envs/dev/backend.hcl` (D11), `DEV_AUTO_APPLY` là `false` (E5). Bạn làm trên branch local `task-16-evidence` (tạo từ `main` ở phần B) và chỉ sửa file trong `docs/evidence/`, để code giống `main`.

Quy ước của phần này:
- Lệnh đánh dấu **(thay đổi AWS)** tạo, sửa hoặc xóa tài nguyên; bạn tự chạy. Mọi lệnh khác chỉ đọc.
- Output của AWS CLI và của `terraform plan` có thể chứa account ID 12 số (trong `Account`, ARN, `OwnerId`). Che nó, ví dụ `1234********`, trước khi dán vào evidence hay chat (nguồn: docs/runbook.md, đầu file). Thanh trên cùng của console cũng hiện account ID. Không dán địa chỉ email.
- Số `Plan:` trong `docs/learning/task-NN.md` là số của branch từng task. Trên code cuối, các file evidence ghi: `Plan: 43 to add, 0 to change, 0 to destroy.` khi state dev rỗng, `No changes.` khi dev đã chạy (nguồn: docs/evidence/task-16.md, "Resource counts").
- Từ E6, workflow **Drift detection** chạy mỗi ngày lúc 01:17 UTC trên `main`. Nếu run đó rơi vào lúc dev đang chạy, nó plan dev như mọi run khác; sau diễn tập 3 (F13, version của app chưa có trên `main`) nó có thể mở issue `Drift detected: dev`. Đó là code chưa deploy, không phải sửa tay trên console: ghi giờ và báo TL (suy ra từ `.github/workflows/drift.yml` và `docs/runbook.md`, "Handling drift (Task 15)", bước 3).

### Kế hoạch buổi

Chi phí khi dev chạy (nguồn: docs/cost-estimate.md, mục 2 và 3, giá tra ngày 2026-12-17): khoảng 0,128 USD mỗi giờ với 2 máy t3.micro; mỗi máy thêm kèm ổ 8 GB (scale out, instance refresh) khoảng 0,0143 USD mỗi giờ; khoảng 0,156 USD mỗi giờ với 4 máy (docs/evidence/task-10.md, "Cost note"). Quên gỡ cả tháng (730 giờ) là khoảng 93,6 USD, cao hơn nhiều budget 20 USD mỗi tháng. 4 alarm thêm 0,40 USD mỗi tháng khi còn tồn tại. Các số này chưa tính LCU của load balancer (k6 tạo thêm) và phí dữ liệu qua NAT (docs/cost-estimate.md, mục 6).

Thời gian theo nguồn: apply chờ tới 10 phút cho 2 máy `InService`, rồi thêm 3–5 phút cho app (docs/learning/task-09.md, Bước 1); ba diễn tập khoảng 2 giờ (docs/runbook.md, "Incident drills (Task 10)"). Thời gian cho các kiểm tra Task 3–9: chưa kiểm chứng. Dự án ước lượng một buổi dev đầy đủ là 8 giờ, khoảng 1,02 USD (docs/cost-estimate.md, mục 7).

- **Phương án 1 (đề xuất): một buổi**, F0 đến F17 theo thứ tự. Chỉ một lần dựng và một lần gỡ. Mỗi lần dựng có thời gian chờ vẫn bị tính tiền, và gửi thêm tới 4 email OK, có thể kèm một cặp email ALARM rồi OK của `devop2-dev-low-healthy-hosts` (docs/runbook.md, "Check the alarms of an environment").
- **Phương án 2: hai buổi**, khi không có một buổi dài. Buổi 1: F1–F9, rồi F17. Buổi 2: F1, F2, F10–F17. Buổi nào cũng kết thúc bằng F17; không để dev chạy qua đêm.

### Chuẩn bị

- [ ] F0. Cài công cụ cho phần này

Session Manager plugin cần cho F9 và F16 (vào máy không qua SSH); k6 cần cho diễn tập 2 và 3. Đây là cài phần mềm vào máy, không đụng AWS. Nếu đã cài từ trước thì chỉ chạy hai lệnh kiểm tra.

Session Manager plugin (cần quyền Administrator): tải và chạy `https://s3.amazonaws.com/session-manager-downloads/plugin/latest/windows/SessionManagerPluginSetup.exe`, để trống ô thư mục cài (nguồn: docs/runbook.md, "Connect to an app instance with Session Manager (Task 9)"; docs/learning/task-09.md, Bước 4; https://docs.aws.amazon.com/systems-manager/latest/userguide/install-plugin-windows.html, tra ngày 2026-12-22). k6: lệnh đầu của khối dưới (nguồn: docs/learning/task-10.md, Bước 2, theo https://grafana.com/docs/k6/latest/set-up/install-k6/, tra ngày 2026-12-22). Cài xong cả hai thì mở cửa sổ PowerShell mới và chạy hai lệnh kiểm tra còn lại:

```powershell
winget install k6 --source winget
session-manager-plugin
k6 version
```

Mong đợi: `The Session Manager plugin is installed successfully. Use the AWS CLI to start a session.`; không thấy lệnh thì thêm `C:\Program Files\Amazon\SessionManagerPlugin\bin\` vào `PATH`. `k6 version` in một dòng `k6 v1.x.x ...`; số version cụ thể chưa kiểm chứng. Cài xong cả hai thì tick dòng 1 của "Owner's checklist" trong `docs/evidence/task-16.md` (dòng đó gồm cả phần A).

- [ ] F1. Đăng nhập và kiểm tra trước khi dựng

Kiểm tra những thứ có thể làm hỏng buổi trước khi bắt đầu tính tiền: danh tính AWS, branch, `app/` sạch, subscription đã xác nhận, CD của dev đang tắt, quota vCPU đủ cho diễn tập.

```powershell
aws login --profile devop2
$env:AWS_PROFILE = "devop2"
aws sts get-caller-identity --region ap-southeast-1
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
git branch --show-current
git status --short app
aws sns list-subscriptions --region ap-southeast-1 --query "Subscriptions[?Protocol=='email'].[Protocol,contains(SubscriptionArn, 'PendingConfirmation')]" --output table
gh variable get DEV_AUTO_APPLY
aws service-quotas get-service-quota --region ap-southeast-1 --service-code ec2 --quota-code L-1216C47A --query "Quota.Value"
aws ec2 describe-instance-types --instance-types t3.micro --query "InstanceTypes[0].VCpuInfo.DefaultVCpus" --region ap-southeast-1
```

Mong đợi (nguồn: docs/runbook.md, "Sign in to AWS from the command line", "Confirm the email subscription", "Before the drills"; docs/evidence/task-16.md, "Final cleanup", bước 1; docs/evidence/task-10.md, "Quota check"):
- `Arn` kết thúc bằng `user/devop2-admin`, không bao giờ là root. Output có account ID.
- Branch là `task-16-evidence`; `git status --short app` không in gì (lệnh `git status app` không có `--short` vẫn in dòng `On branch ...`). Có file lạ trong `app/` thì version của app đổi (docs/learning/task-08.md, Bước 1).
- Cột thứ hai của bảng subscription là `False`. Còn `True` thì không email cảnh báo nào tới được.
- `DEV_AUTO_APPLY` là `false`. Là `true` thì một lần merge sẽ dựng lại dev sau khi bạn gỡ (docs/runbook.md, "End-of-session checklist").
- Quota ít nhất 16 vCPU, tức 8 lần số vCPU của t3.micro ở lệnh cuối: instance refresh có thể chạy 200% của `max_size` 4. Dưới 32 mà chưa xin tăng thì xin tăng lên 32 như C4; dưới 16 thì hoãn diễn tập 3 tới khi được duyệt. Ghi giá trị vào `docs/evidence/task-10.md`, mục "Quota check".

Phiên `aws login` tự gia hạn tối đa 12 giờ, sau đó chạy lại `aws login --profile devop2`. Nếu Terraform báo không tìm thấy credential hợp lệ, chạy `aws configure export-credentials --profile devop2 --format powershell | Invoke-Expression` trong cửa sổ đó (nguồn: docs/runbook.md, "Sign in to AWS from the command line"). Mỗi cửa sổ PowerShell mới cần lại `$env:AWS_PROFILE = "devop2"`.

### Dựng dev

- [ ] F2. Dựng dev: init, plan ra file, đọc plan, chạy đúng plan đã đọc

Một lần dựng tạo toàn bộ hạ tầng của Task 3–12. Lưu plan ra file rồi chạy đúng file đó, để AWS nhận đúng những gì bạn đã đọc.

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

Mong đợi: `Plan: 43 to add, 0 to change, 0 to destroy.` (nguồn: docs/evidence/task-16.md, "Resource counts", số đếm bằng mock provider). Thấy số khác, hoặc `to change`, `to destroy` khác 0, thì dừng và gửi plan cho TL. Plan có ARN của permissions boundary, chứa account ID (docs/learning/task-08.md, Bước 1). Lệnh `plan` cũng ghi file zip của app vào `envs/dev/build/`, nên plan và apply phải chạy trên cùng máy (docs/learning/task-07.md, Bước 1b).

Đọc plan, kiểm các điểm sau (nguồn: mục "Bạn cần làm", Bước 1 của docs/learning/task-03.md đến task-10.md và task-12.md; các giá trị này vẫn đúng trên code cuối):
- Tên resource bắt đầu bằng `devop2-dev-`. Mọi `aws_subnet` có `map_public_ip_on_launch = false`. Chỉ có `aws_nat_gateway.this["ap-southeast-1a"]`. `aws_vpc_endpoint.s3` có `service_name = "com.amazonaws.ap-southeast-1.s3"`, `vpc_endpoint_type = "Gateway"`.
- Security group: `alb_http` là `cidr_ipv4 = "0.0.0.0/0"`, cổng 80; `app_from_alb` và `alb_to_app` là cổng 3000 với `referenced_security_group_id`; `app_https` là cổng 443 tới `0.0.0.0/0`. Không có cổng `22`, không có `ip_protocol = "-1"`.
- `module.alb.aws_lb.this`: `internal = false`, `drop_invalid_header_fields = true`, `enable_deletion_protection = false`. Target group `devop2-dev-app`: `port = 3000`, `deregistration_delay = "30"`, health check `path = "/health"`, `matcher = "200"`. Listener `port = 80`, `type = "forward"`.
- `module.release.aws_s3_object.app`: `key = "app/dev/app-<version>.zip"`. Version trên code cuối khác số trong learning note của Task 7–10.
- `module.app_iam.aws_iam_role.this`: `name = "devop2-dev-app"`, principal `ec2.amazonaws.com`, có dòng `permissions_boundary` trỏ tới policy `devop2-workload-boundary` (docs/evidence/task-08.md).
- Launch template: `instance_type = "t3.micro"`, `http_tokens = "required"`, `http_put_response_hop_limit = 1`, `associate_public_ip_address = "false"`, ổ `gp3` với `encrypted = "true"`, không có `key_name`.
- ASG `devop2-dev-app`: `min_size = 2`, `max_size = 4`, `health_check_type = "ELB"`, `health_check_grace_period = 300`, `default_instance_warmup = 240`, `instance_refresh` với `strategy = "Rolling"`, `min_healthy_percentage = 100`, `max_healthy_percentage = 200`. `aws_autoscaling_policy.this`: `predefined_metric_type = "ALBRequestCountPerTarget"`, `target_value = 60`.
- 4 resource `module.monitoring.aws_cloudwatch_metric_alarm.this["..."]`; output `alarm_names` có 4 tên bắt đầu bằng `devop2-dev-`. Alarm `this["low_healthy_hosts"]`: `alarm_name = "devop2-dev-low-healthy-hosts"`, `metric_name = "HealthyHostCount"`, `comparison_operator = "LessThanThreshold"`, `threshold = 2` (bằng `asg_min_size`), `evaluation_periods = 2`, `period = 60` (modules/monitoring/main.tf:27-39; envs/dev/main.tf:144). Không còn alarm `unhealthy-hosts`.

Đọc xong thì chạy đúng file plan. Lệnh đầu **(thay đổi AWS)**, từ lúc này NAT gateway, load balancer và 2 máy tính tiền theo giờ; lệnh sau chỉ đọc:

```powershell
terraform apply tfplan
terraform output
```

Apply chờ tới khi ASG có đủ 2 máy `InService` (tối đa 10 phút). App cần thêm khoảng 3–5 phút để cài Node.js, tải zip và qua health check (docs/learning/task-09.md, Bước 1). Ghi giờ apply xong để dùng ở F9. Ghi lại:
- Dòng `Plan:` và `Apply complete!` vào mục "dev plan and apply" của `docs/evidence/task-03.md` đến `task-10.md` và `task-12.md`; dòng `Plan:` thật vào cột "Real "Plan:" line" của `envs/dev` trong `docs/evidence/task-16.md`, "Resource counts". Output của `terraform output` vào `docs/evidence/task-03.md`; các output này không chứa ARN (`envs/dev/outputs.tf`).
- Trong vài phút sau apply sẽ có tới 4 email OK, một cho mỗi alarm rời `INSUFFICIENT_DATA`: 2 email của hai alarm 5XX trong vài phút đầu, email của `devop2-dev-low-healthy-hosts` khi các máy đầu tiên qua health check, email của `devop2-dev-cpu-high` sau khoảng 10 phút. Chúng không báo sự cố. Lần dựng từ state rỗng còn có thể gửi **một email ALARM** của `devop2-dev-low-healthy-hosts`, rồi email OK của nó với trạng thái trước đó `ALARM`: máy đầu tiên được đăng ký vào target group khi còn đang boot, nên trong vài phút có ít hơn 2 target khỏe. Cặp email này thuộc về lần deploy, không phải sự cố. Ghi giờ, loại email (ALARM hay OK) và trạng thái trước đó (`OldStateValue`) vào bảng 5 dòng của `docs/evidence/task-12.md`, mục "OK emails after the deployment"; email OK mong đợi `INSUFFICIENT_DATA`, trừ email OK của `low-healthy-hosts` khi đã có email ALARM. Trạng thái trước đó nằm ở dòng nào trong email dạng chữ: chưa kiểm chứng (docs/learning/task-12.md, Bước 1; docs/runbook.md, "Check the alarms of an environment").

Nếu lỗi: `init` báo không tìm thấy bucket thì kiểm lại tên trong `backend.hcl` (docs/learning/task-03.md, Bước 2). `init` dừng với `wsarecv: An established connection was aborted...` thì chạy `$env:GODEBUG = "http2client=0"` rồi chạy lại (docs/runbook.md, "Troubleshooting: provider download fails"). Plan báo không tìm thấy SSM parameter `/devop2/artifacts-bucket-name`, topic `devop2-alerts` hay policy `devop2-workload-boundary` thì `bootstrap/` chưa deploy đủ, vì `envs/dev/main.tf` đọc cả ba bằng data source (docs/learning/task-07.md, Bước 1; docs/runbook.md, "Alert topic and alarms (Task 12)"); quay lại phần D.

### Kiểm tra Task 3–9

- [ ] F3. Task 3: VPC và public subnet

Chứng minh mạng dev trải 2 AZ và không subnet nào tự cấp IP public. VPC console (nguồn: docs/evidence/task-03.md, "Console checks"; docs/learning/task-03.md, Bước 3):
1. **Your VPCs**, `devop2-dev-vpc`: CIDR `10.10.0.0/16`, DNS resolution và DNS hostnames bật. Tab **Resource map**: 2 public subnet (`ap-southeast-1a`, `ap-southeast-1b`) và route table ra Internet Gateway; trên code cuối còn có 2 private subnet và 2 private route table của Task 4.
2. **Subnets**: mỗi public subnet có **Auto-assign public IPv4 address** là **No**.
3. **Route tables**, `devop2-dev-public`: tab **Routes** có `0.0.0.0/0` tới `igw-...`; tab **Subnet associations** có cả 2 public subnet.
4. **Security groups**, nhóm `default` (Name `devop2-dev-default-do-not-use`): không có inbound rule và outbound rule nào.
5. Tab **Tags** của VPC: `Project = devop2`, `Environment = dev`, `ManagedBy = terraform` (và `Owner`, `Repository`).
6. S3 console: state bucket có object `dev/terraform.tfstate`.

Ghi vào `docs/evidence/task-03.md`, mục "Console checks (screenshots or CLI output)". Ảnh Resource map: che account ID ở thanh trên.

- [ ] F4. Task 4: private subnet, NAT gateway, S3 gateway endpoint

Chứng minh private subnet ra Internet qua một NAT ở `ap-southeast-1a` và tới S3 qua endpoint miễn phí. VPC console (nguồn: docs/evidence/task-04.md, "Console checks"; docs/learning/task-04.md, Bước 2):
1. **Subnets**: `devop2-dev-private-ap-southeast-1a` (`10.10.10.0/24`) và `devop2-dev-private-ap-southeast-1b` (`10.10.11.0/24`), tag `Tier = private`, **Auto-assign public IPv4 address** là **No**.
2. **NAT gateways**: `devop2-dev-nat-ap-southeast-1a` ở **Available**, **Connectivity type** là **Public**, nằm trong `devop2-dev-public-ap-southeast-1a` (`10.10.0.0/24`), có Elastic IP.
3. **Route tables** `devop2-dev-private-ap-southeast-1a` và `-1b`: tab **Subnet associations** gắn private subnet cùng AZ; tab **Routes** có `10.10.0.0/16` tới `local`, `0.0.0.0/0` tới cùng một `nat-...`, prefix list `pl-...` tới `vpce-...`, không có route tới `igw-...`.
4. **Endpoints**, `devop2-dev-s3`: service name `com.amazonaws.ap-southeast-1.s3`, type **Gateway**, tab **Route tables** chỉ có 2 private route table.
5. Tab **Tags** của private subnet, private route table, NAT gateway, Elastic IP và endpoint có `Project = devop2`, `Environment = dev`, `ManagedBy = terraform`.

Thay cho ảnh, có thể dùng CLI. Các trường trong `--query` không có account ID; bỏ `--query` thì output có `OwnerId` và ARN:

```powershell
aws ec2 describe-route-tables --region ap-southeast-1 --filters "Name=tag:Name,Values=devop2-dev-private-ap-southeast-1a,devop2-dev-private-ap-southeast-1b" --query "RouteTables[].Routes[]" --output table
aws ec2 describe-nat-gateways --region ap-southeast-1 --filter "Name=tag:Name,Values=devop2-dev-nat-ap-southeast-1a" --query "NatGateways[].[NatGatewayId,State,ConnectivityType,SubnetId]" --output table
aws ec2 describe-vpc-endpoints --region ap-southeast-1 --filters "Name=tag:Name,Values=devop2-dev-s3" --query "VpcEndpoints[].[VpcEndpointId,VpcEndpointType,ServiceName,State,RouteTableIds]" --output json
```

`describe-nat-gateways` dùng `--filter` (số ít), hai lệnh kia dùng `--filters`. Ghi vào `docs/evidence/task-04.md`, mục "Console checks (screenshots or CLI output)".

- [ ] F5. Task 5: security group

Chứng minh chỉ có đúng 4 rule: Internet chỉ vào load balancer cổng 80, chỉ load balancer vào app cổng 3000, app chỉ ra ngoài cổng 443. VPC console, **Security groups**, lọc theo `devop2-dev-vpc` (nguồn: docs/evidence/task-05.md, "Console checks"; docs/learning/task-05.md, Bước 2):
1. `devop2-dev-alb`: **Inbound rules** đúng 1 rule TCP 80 từ `0.0.0.0/0`; **Outbound rules** đúng 1 rule TCP 3000 tới `sg-...` của `devop2-dev-app`. Mỗi rule có description.
2. `devop2-dev-app`: **Inbound rules** đúng 1 rule TCP 3000 từ `sg-...` của `devop2-dev-alb`; **Outbound rules** đúng 1 rule TCP 443 tới `0.0.0.0/0`.
3. Không rule nào dùng cổng 22 hay cho mọi cổng, mọi giao thức. Nhóm `default` vẫn không có rule. Tab **Tags** của 2 nhóm có `Project = devop2`, `Environment = dev`, `ManagedBy = terraform`. Ô **Owner** hiện account ID; che khi chụp.

CLI thay ảnh (thay hai giá trị bằng output `alb_sg_id` và `app_sg_id` của F2):

```powershell
aws ec2 describe-security-group-rules --region ap-southeast-1 --filters "Name=group-id,Values=<alb_sg_id>,<app_sg_id>" --query "SecurityGroupRules[].[GroupId,IsEgress,IpProtocol,FromPort,ToPort,CidrIpv4,ReferencedGroupInfo.GroupId,Description]" --output table
```

Mong đợi: 4 dòng, khớp 4 rule trên. Ghi vào `docs/evidence/task-05.md`, mục "Console checks (screenshots or CLI output)".

Tùy chọn, thử drift (docs/learning/task-05.md, Bước 3): trên console thêm vào `devop2-dev-app` một inbound rule TCP 22 từ IP của bạn **(thay đổi AWS)**, chạy `terraform plan` trong `envs/dev` (mong đợi `No changes.`, vì Terraform quản lý từng rule là một resource riêng), rồi xóa rule đó ngay **(thay đổi AWS)**.

- [ ] F6. Task 6: load balancer

Chứng minh load balancer nhận request từ Internet và chuyển tới target group. Trên code cuối, ASG đã đăng ký 2 máy, nên kết quả khác branch Task 6 (nguồn: docs/evidence/task-06.md, "HTTP check"):

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
$alb = terraform output -raw alb_dns_name
curl.exe -i "http://$alb/"
```

Mong đợi: `503` chỉ cho tới khi có một target healthy; sau đó `200` với JSON của app có `instanceId`, `availabilityZone`, `version`. Ghi mã bạn thấy và lúc nào. `curl.exe` báo không resolve được host thì chờ 1 phút rồi chạy lại.

EC2 console (nguồn: docs/evidence/task-06.md, "Console checks"):
1. **Load balancers**, `devop2-dev-alb`: type Application, scheme Internet-facing, state Active, IP address type IPv4. **Network mapping**: `ap-southeast-1a` với `devop2-dev-public-ap-southeast-1a`, `ap-southeast-1b` với `devop2-dev-public-ap-southeast-1b`. **Security**: chỉ SG `devop2-dev-alb`. **Attributes**: deletion protection Off, drop invalid header fields On, idle timeout 60 seconds. **Listeners and rules**: một listener HTTP:80, default action Forward to `devop2-dev-app`.
2. **Target groups**, `devop2-dev-app`: target type Instance, HTTP, port 3000, VPC `devop2-dev-vpc`; **Health checks** HTTP, path `/health`, port Traffic port, success codes 200; **Attributes** deregistration delay 30 seconds; **Targets**: 2 target, cả hai healthy khi máy đã boot xong.
3. Tags của cả hai có `Project = devop2`, `Environment = dev`, `ManagedBy = terraform`. Trang chi tiết có ARN chứa account ID; che khi chụp.

Tùy chọn, đếm IPv4 công khai của load balancer (docs/cost-estimate.md, mục 2 ghi "to verify"): VPC console, **Network interfaces**, lọc Description bắt đầu bằng `ELB app/devop2-dev-alb`; mỗi interface một Public IPv4 (docs/learning/task-06.md, Bước 3). Ghi vào `docs/evidence/task-06.md`, mục "HTTP check" và "Console checks (screenshots or CLI output)".

- [ ] F7. Task 7: bản release của app

Chứng minh zip của app có version ổn định, nằm trong artifacts bucket và được mã hóa. Artifacts bucket và parameter thuộc `bootstrap/`; nếu đã kiểm và ghi chúng ở D12 thì bỏ qua đoạn console ngay dưới, chỉ chạy các lệnh.

S3 console và Systems Manager console (nguồn: docs/evidence/task-07.md, "Artifacts bucket and parameter"): bucket `devop2-artifacts-<hex>` có cùng `<hex>` với state bucket; Bucket Versioning Enabled; Default encryption SSE-KMS, Bucket Key enabled; Block all public access On; Object Ownership Bucket owner enforced; bucket policy có `DenyInsecureTransport` và `DenyAccessPoints`; **Parameter Store** có `/devop2/artifacts-bucket-name`, type String, giá trị bằng tên bucket.

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
aws ssm get-parameter --region ap-southeast-1 --name /devop2/artifacts-bucket-name --query "Parameter.[Name,Type,Value]" --output table
terraform output app_version
terraform output artifact_key
terraform plan
$bucket = aws ssm get-parameter --region ap-southeast-1 --name /devop2/artifacts-bucket-name --query "Parameter.Value" --output text
$key = terraform output -raw artifact_key
aws s3api head-object --region ap-southeast-1 --bucket $bucket --key $key --query "[ContentLength,ServerSideEncryption]" --output text
Add-Type -AssemblyName System.IO.Compression.FileSystem
$version = terraform output -raw app_version
$zip = [System.IO.Compression.ZipFile]::OpenRead((Resolve-Path ".\build\app-$version.zip").Path)
$zip.Entries.FullName
$zip.Dispose()
```

Mong đợi (nguồn: docs/evidence/task-07.md, "dev plan and apply", "Artifact checks"; docs/learning/task-07.md, Bước 1b–1c):
- `artifact_key` có dạng `app/dev/app-<12 ký tự hex>.zip`, 12 ký tự bằng `app_version`.
- `terraform plan` lần này in `No changes.`: zip tạo lại giống hệt từng byte.
- `head-object` in kích thước vài KB và `aws:kms`. S3 console thấy object dưới `app/dev/`.
- Danh sách zip có `server.js` và `package.json`, không có mục nào dưới `test/`. Learning note của Task 7 liệt kê 7 mục; code cuối có thêm `app/src/stop.js`, nên danh sách có 8 mục: `package.json`, `server.js` và 6 file dưới `src/`. Provider chỉ ghi file, không ghi mục thư mục (suy ra từ thư mục `app/`, `excludes` trong `modules/release/variables.tf` và comment trong `modules/release/main.tf`; chưa chạy).

Không bỏ `--query` của `get-parameter`: output đầy đủ có ARN chứa account ID. Ghi vào `docs/evidence/task-07.md`, mục "Artifacts bucket and parameter", "dev plan and apply" (dòng `No changes.`) và "Artifact checks".

- [ ] F8. Task 8: IAM role của máy app

Chứng minh role chỉ có quyền Session Manager và quyền đọc release của dev, và có permissions boundary. Hai lệnh đầu in tên role và instance profile; các lệnh sau mô phỏng policy, chỉ đọc và không tính tiền. Agent cũng chạy được các lệnh mô phỏng cho bạn khi bạn đã đăng nhập AWS CLI trên máy; bảo agent nếu muốn (nguồn: docs/learning/task-08.md, Bước 3; docs/evidence/task-08.md, "Policy simulation"):

```powershell
terraform output app_role_name
terraform output app_instance_profile_name
$roleArn = aws iam get-role --role-name devop2-dev-app --query "Role.Arn" --output text
$bucket = aws ssm get-parameter --region ap-southeast-1 --name /devop2/artifacts-bucket-name --query "Parameter.Value" --output text
aws iam simulate-principal-policy --policy-source-arn $roleArn --action-names s3:GetObject --resource-arns "arn:aws:s3:::$bucket/app/dev/app-test.zip" "arn:aws:s3:::$bucket/app/prod/app-test.zip" --query "EvaluationResults[].ResourceSpecificResults[].[EvalResourceName,EvalResourceDecision]" --output table
aws iam simulate-principal-policy --policy-source-arn $roleArn --action-names s3:PutObject --resource-arns "arn:aws:s3:::$bucket/app/dev/app-test.zip" --query "EvaluationResults[].ResourceSpecificResults[].[EvalResourceName,EvalResourceDecision]" --output table
```

Mong đợi: hai output là `"devop2-dev-app"`. `s3:GetObject` dưới `app/dev/` là `allowed`; dưới `app/prod/` là `implicitDeny`; `s3:PutObject` dưới `app/dev/` là `implicitDeny`. Boundary không đổi ba kết quả này. Không dán `$roleArn` hay cả dòng lệnh: ARN có account ID.

IAM console, **Roles**, `devop2-dev-app` (nguồn: docs/evidence/task-08.md, "Console checks"): **Trust relationships** một statement, principal `ec2.amazonaws.com`, action `sts:AssumeRole`; **Permissions policies** chỉ có `AmazonSSMManagedInstanceCore` và inline policy `read-app-releases`, policy này chỉ cho `s3:GetObject` trên `arn:aws:s3:::devop2-artifacts-<hex>/app/dev/*`; **Permissions boundary** là `devop2-workload-boundary`; summary có instance profile `devop2-dev-app`; tags có `Project = devop2`, `Environment = dev`, `ManagedBy = terraform`. Learning note của Task 8 mô tả role trước Task 14, không có boundary; theo evidence. Ghi vào `docs/evidence/task-08.md`, mục "dev plan and apply" (2 output), "Console checks (screenshots or CLI output)" và "Policy simulation".

- [ ] F9. Task 9: Auto Scaling Group, máy app, Session Manager

Chứng minh 2 máy ở 2 AZ, không IP public, IMDSv2 bắt buộc, ổ mã hóa, app chạy và vào được máy không cần SSH. Mọi lệnh chỉ đọc (nguồn: docs/evidence/task-09.md):

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform output asg_name
terraform output app_version
$tg = aws elbv2 describe-target-groups --region ap-southeast-1 --names devop2-dev-app --query "TargetGroups[0].TargetGroupArn" --output text
aws elbv2 describe-target-health --region ap-southeast-1 --target-group-arn $tg --query "TargetHealthDescriptions[].[Target.Id,TargetHealth.State]" --output table
aws autoscaling describe-scaling-activities --region ap-southeast-1 --auto-scaling-group-name devop2-dev-app --max-items 10 --query "Activities[].[StartTime,StatusCode,Description]" --output table
aws ec2 describe-instances --region ap-southeast-1 --filters "Name=tag:aws:autoscaling:groupName,Values=devop2-dev-app" "Name=instance-state-name,Values=running" --query "Reservations[].Instances[].[InstanceId,Placement.AvailabilityZone,PublicIpAddress,MetadataOptions.HttpTokens,MetadataOptions.HttpPutResponseHopLimit]" --output table
aws ec2 describe-volumes --region ap-southeast-1 --filters "Name=tag:Project,Values=devop2" "Name=status,Values=in-use" --query "Volumes[].[VolumeId,VolumeType,Encrypted,Size]" --output table
$alb = terraform output -raw alb_dns_name
curl.exe -s "http://$alb/"
1..10 | ForEach-Object { (curl.exe -s "http://$alb/" | ConvertFrom-Json).availabilityZone }
curl.exe -s -o NUL -w "%{http_code}" "http://$alb/health"
```

Mong đợi:
- `asg_name` là `"devop2-dev-app"`. Target group có 2 target `healthy`; máy mới hiện `initial` trước. Ghi thời gian từ lúc apply xong (F2) tới lúc có 2 target healthy: số này cho biết grace period 300 giây có đủ không (docs/learning/task-09.md, Bước 1). Không dán `$tg`: ARN có account ID.
- Scaling activities chỉ có 2 lần launch. Có "Terminating ... unhealthy" ngay sau lần dựng đầu thì đọc journal user data của máy thay thế (Session Manager bên dưới) và báo TL.
- Mỗi máy: `PublicIpAddress` là `None`, `HttpTokens` là `required`, hop limit `1`. Mỗi ổ: `gp3`, `Encrypted` là `True`.
- 10 dòng AZ có cả `ap-southeast-1a` và `ap-southeast-1b`; `version` trong JSON bằng `app_version`; `/health` in `200`.

EC2 console, **Auto Scaling groups**, `devop2-dev-app`: Desired 2, minimum 2, maximum 4; **Instance management** 2 máy InService và Healthy ở 2 AZ; **Details** health check type ELB, launch template `devop2-dev-app` ở version mới nhất, subnet là 2 private subnet; **Integrations** target group `devop2-dev-app`. Mỗi máy: IAM role `devop2-dev-app`, chỉ SG app, không key pair; máy và ổ có tag `Project = devop2`, `Environment = dev`, `Owner`, `ManagedBy = terraform`, `Repository`.

Session Manager (nguồn: docs/evidence/task-09.md, "Session Manager"; docs/runbook.md, "Connect to an app instance with Session Manager (Task 9)"): mở phiên tới một instance ID ở bảng trên bằng lệnh PowerShell, rồi chạy các lệnh `bash` bên dưới trong phiên (shell `sh`, user `ssm-user`).

```powershell
aws ssm start-session --region ap-southeast-1 --target <instance-id>
```

```bash
sudo systemctl status app --no-pager
systemctl show app -p User
node-24 --version
curl -s http://localhost:3000/health
sudo journalctl -t devop2-user-data --no-pager
ls -l /opt/app
sudo systemctl restart app
sudo journalctl -u app --no-pager -n 20
exit
```

Mong đợi: phiên mở được không cần SSH key và cổng 22; `app.service` active (running), lệnh `/usr/bin/node-24 /opt/app/current/server.js`, `User=app`; `node-24` in version 24.x; `/health` trả `{"status":"ok"}`; journal user data theo thứ tự `installing Node.js 24 and unzip`, `downloading s3://devop2-artifacts-<hex>/app/dev/app-<version>.zip`, `unpacking release <version> into /opt/app/<version>`, `writing app.service`, `app.service started`, không có `failed at line` hay `giving up`. Script tải release tối đa 5 lần, cách nhau 10 giây, nên giữa `downloading` và `unpacking` có thể có dòng `release download attempt <n> of 5 failed, retrying in 10 seconds`; vậy vẫn đạt, ghi số dòng như thế vào evidence. Lần thứ 5 cũng lỗi thì journal in `release download failed 5 times, giving up` và máy boot hỏng (nguồn: modules/compute/templates/user_data.sh.tftpl:42-52; docs/evidence/task-09.md, "Session Manager"); `current -> /opt/app/<version>`, chủ là root; sau restart có `"event":"stopped","forced":false` rồi `"event":"started"` mới. Dòng `unpacking` ngay sau `downloading` (hoặc sau các dòng `release download attempt ...`) chứng minh role tải được zip mã hóa `aws/s3` bằng `s3:GetObject`, không có `kms:Decrypt` trong policy của chính role.

Nếu lỗi: `start-session` báo target chưa kết nối thì chờ vài phút sau khi máy bật, hoặc kiểm route NAT và egress 443 của SG app (docs/runbook.md, mục Session Manager). Sau `downloading` mà có `AccessDenied` nhắc `kms:Decrypt` thì gỡ dev (F17) và báo TL. Có `giving up`: `403 Access Denied` lúc tải thường là key sai, vì role không có `s3:ListBucket` (docs/runbook.md, mục Session Manager); chép journal gửi TL. Ghi vào `docs/evidence/task-09.md`, các mục "dev plan and apply", "Target health", "Group and instances", "Responses from both Availability Zones", "Session Manager".

Nếu theo phương án 2, buổi 1 dừng ở đây: sang F17.

### Task 10: tự phục hồi, scale, deploy dưới tải

Mọi lệnh AWS CLI trong mục này có `--region ap-southeast-1`, nên chạy được cả khi profile `devop2` không có Region (docs/runbook.md, "Incident drills (Task 10)"). Trên code cuối, 4 alarm của Task 12 cũng theo dõi dev. `devop2-dev-low-healthy-hosts` báo khi ít hơn 2 target khỏe (`asg_min_size`) trong 2 chu kỳ 60 giây liền. Diễn tập 1 được mong đợi gửi email ALARM rồi email OK của alarm này, vì một máy gánh một mình vài phút cho tới khi máy thay thế khỏe. Diễn tập 2 và 3 luôn giữ ít nhất 2 target khỏe (scale out, scale in, instance refresh 100%), nên không mong đợi email ALARM của alarm đó. Một diễn tập cũng có thể vượt ngưỡng của `devop2-dev-elb-5xx` (từ 5 câu trả lời 5XX của load balancer trong một chu kỳ 60 giây); có hay không: chưa kiểm chứng. Mọi email alarm tới thì ghi vào timeline của postmortem (docs/evidence/task-10.md, "Drill 1: instance failure"; docs/runbook.md, "Drill 1: an instance fails").

- [ ] F10. Trước khi diễn tập

Diễn tập chỉ có ý nghĩa khi có 2 target healthy và policy scale đúng. Cửa sổ 2, trong `envs/dev` (nguồn: docs/runbook.md, "Before the drills"; docs/evidence/task-10.md, "dev plan and apply"):

```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
$dns = terraform output -raw alb_dns_name
$asg = terraform output -raw asg_name
k6 version
aws autoscaling describe-policies --region ap-southeast-1 --auto-scaling-group-name devop2-dev-app --query "ScalingPolicies[].[PolicyName,PolicyType,TargetTrackingConfiguration.PredefinedMetricSpecification.PredefinedMetricType,TargetTrackingConfiguration.TargetValue]" --output table
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names $asg --query "AutoScalingGroups[0].{Desired:DesiredCapacity,Min:MinSize,Max:MaxSize,Instances:Instances[].[InstanceId,AvailabilityZone,LifecycleState,HealthStatus]}" --output json --region ap-southeast-1
$tg = aws elbv2 describe-target-groups --names devop2-dev-app --query "TargetGroups[0].TargetGroupArn" --output text --region ap-southeast-1
aws elbv2 describe-target-health --target-group-arn $tg --query "TargetHealthDescriptions[].[Target.Id,TargetHealth.State,TargetHealth.Reason]" --output table --region ap-southeast-1
```

Mong đợi: một policy `devop2-dev-app-requests-per-target`, `TargetTrackingScaling`, `ALBRequestCountPerTarget`, target 60; 2 target `healthy`. Quota đã kiểm ở F1. Ghi bảng policy vào `docs/evidence/task-10.md`, mục "dev plan and apply". Ba lệnh cuối dùng để theo dõi trong mọi diễn tập; xem thêm lệnh `describe-scaling-activities` ở F9.

- [ ] F11. Diễn tập 1: một máy hỏng

Chứng minh site vẫn trả lời từ máy còn lại và ASG tự thay máy mất. Chọn phương pháp A (CLI, gỡ có kế hoạch, mong đợi 0 hoặc rất ít request lỗi) hoặc B (console, giống máy sập, mong đợi vài request lỗi), hoặc làm cả hai, chờ lại 2 target healthy giữa hai lần (nguồn: docs/runbook.md, "Drill 1: an instance fails"; docs/evidence/task-10.md, "Drill 1: instance failure").

Cửa sổ 1, trong `envs/dev`, mỗi giây một request, log vào `envs/dev/build/` (Git bỏ qua). Làm cả hai phương pháp thì dùng tên log khác cho lần hai, ví dụ `drill1-console.log`:

```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
$dns = terraform output -raw alb_dns_name
$log = "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev\build\drill1.log"
while ($true) { $c = curl.exe -s -o NUL -m 5 -w "%{http_code}" "http://$dns/"; "$((Get-Date).ToUniversalTime().ToString('HH:mm:ss')) $c" | Tee-Object -FilePath $log -Append; Start-Sleep -Seconds 1 }
```

Cửa sổ 2: chọn một instance ID (lệnh `describe-auto-scaling-groups` ở F10), ghi giờ UTC. Phương pháp A, lệnh sau **(thay đổi AWS)**; `--no-should-decrement-desired-capacity` giữ desired capacity là 2 nên ASG bật máy thay. Output có thể có ARN của ASG, che account ID:

```powershell
aws autoscaling terminate-instance-in-auto-scaling-group --instance-id <instance-id> --no-should-decrement-desired-capacity --region ap-southeast-1
```

Phương pháp B **(thay đổi AWS)**: EC2 console, **Instances**, chọn máy, **Instance state**, **Terminate (delete) instance**.

Theo dõi bằng các lệnh chỉ đọc ở F10 và ghi giờ UTC: yêu cầu xóa, target `draining` (A) hoặc `unhealthy`/`draining` (B), máy dừng, activity `Launching a new EC2 instance`, máy mới `initial` rồi `healthy`, đủ 2 target healthy. Rồi ở cửa sổ 1 (nơi có biến `$log`), dừng vòng lặp bằng Ctrl+C và đếm request lỗi:

```powershell
(Select-String -Path $log -Pattern " 200$" -NotMatch).Count
aws autoscaling describe-scaling-activities --region ap-southeast-1 --auto-scaling-group-name devop2-dev-app --max-items 10 --query "Activities[].[StartTime,StatusCode,Description]" --output table
```

Mong đợi: A ra 0 hoặc rất ít; B có thể vài request lỗi, vì load balancer vẫn gửi request tới khi 2 lần health check fail (khoảng 20 giây). Khoảng 5 phút một máy gánh hết, rồi máy thay thế healthy ở cùng AZ với máy mất. Trong lúc đó chỉ còn 1 target khỏe, nên 2–3 phút sau khi máy mất có email **ALARM** của `devop2-dev-low-healthy-hosts`, và email **OK** khi máy thay thế healthy; ghi giờ của cả hai (docs/runbook.md, "Drill 1: an instance fails"). Làm cả hai phương pháp thì mỗi lần có thể có một cặp như vậy (suy ra). Với A, ghi target có `draining` trước khi máy dừng hay không (tài liệu AWS chỉ nói điều này cho scale-in). Ghi bảng giờ, số lỗi, bảng activity và các dòng log quanh lúc lỗi vào `docs/evidence/task-10.md`, mục "Method A: CLI" hoặc "Method B: EC2 console", và "Results for both methods".

- [ ] F12. Diễn tập 2: scale out và scale in

Chứng minh policy target tracking tăng số máy khi có tải và giảm về 2 sau tải. Profile `scale` tăng lên 5 request mỗi giây trong 1 phút, giữ 12 phút, giảm trong 1 phút: 150 request mỗi máy mỗi phút với 2 máy, trên ngưỡng 60, nên policy xin khoảng 5 máy và được tối đa 4 (nguồn: docs/runbook.md, "Drill 2: scale out and in"; `scripts/loadtest.js`). Cửa sổ 1:

```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
$dns = terraform output -raw alb_dns_name
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
k6 run -e BASE_URL=http://$dns -e PROFILE=scale scripts/loadtest.js
```

Cửa sổ 2, vài phút một lần trong lúc chạy và sau khi k6 dừng (chỉ đọc):

```powershell
aws autoscaling describe-auto-scaling-groups --region ap-southeast-1 --auto-scaling-group-names devop2-dev-app --query "AutoScalingGroups[0].[DesiredCapacity,length(Instances)]" --output text
aws autoscaling describe-policies --auto-scaling-group-name $asg --query "ScalingPolicies[].[PolicyName,PolicyType,TargetTrackingConfiguration.TargetValue,Alarms[].AlarmName]" --output json --region ap-southeast-1
aws cloudwatch describe-alarms --alarm-name-prefix "TargetTracking-$asg" --query "MetricAlarms[].[AlarmName,StateValue]" --output table --region ap-southeast-1
```

Mong đợi: desired capacity lên trên 2 (thường tới 4) trong lúc chạy; activity history có launch rồi terminate về 2; k6 báo `http_req_failed` dưới 1%; không có email ALARM của `devop2-dev-low-healthy-hosts`, vì scale out và scale in luôn giữ ít nhất 2 target khỏe (docs/evidence/task-10.md, "Drill 1: instance failure", đoạn về alarm). Email ALARM nào tới thì ghi giờ vào evidence và báo TL. Scale in chậm hơn scale out; độ trễ chính xác chưa kiểm chứng, tính khoảng 15 phút. Tiền tố `TargetTracking-<tên nhóm>` của alarm do AWS tạo chưa kiểm chứng; lệnh thứ ba không in gì thì lấy tên từ lệnh thứ hai.

Chụp metric: CloudWatch console, **Metrics**, `ApplicationELB`, **Per AppELB, per TG Metrics**, `RequestCountPerTarget` của `devop2-dev-app`, statistic Sum, period 1 minute. Ghi tóm tắt k6 (`http_reqs`, `http_req_failed`, `http_req_duration`), desired capacity lúc đỉnh và sau scale in, thời gian từ lúc k6 dừng tới khi còn 2 máy, và ảnh metric vào `docs/evidence/task-10.md`, mục "Drill 2: scale out and in".

- [ ] F13. Diễn tập 3: deploy dưới tải

Chứng minh instance refresh thay mọi máy mà k6 không đếm được request lỗi nào. Diễn tập cần một thay đổi vô hại trong `app/`. Làm thay đổi này trên branch local `task-16-evidence`, không commit, và hoàn tác ngay sau diễn tập theo learning note của Task 10 (nguồn: docs/runbook.md, "Drill 3: deploy under load"; docs/learning/task-10.md, Bước 3, mục 4).

1. Trong `app/package.json`, thêm ` Drill 3.` vào cuối giá trị `description`. Mọi thay đổi ở file ngoài `app/test/` cho ra version mới.
2. Cửa sổ 2, trong `envs/dev` (chỉ đọc):

   ```powershell
   terraform plan -out=tfplan
   ```

   Mong đợi: `Plan: 1 to add, 2 to change, 1 to destroy.`: object release mới (key mới, tạo trước rồi mới xóa object cũ), user data mới trong launch template, version template mới trong ASG. Số này suy ra từ code, chưa đo; trên code cuối vẫn là số này vì chỉ module `compute` dùng output của module `release` (docs/evidence/task-10.md, "Drill 3: deploy under load"). Có thay đổi nào khác thì dừng.
3. Cửa sổ 1, ở gốc repo (biến `$dns` của F12 vẫn còn trong cửa sổ này):

   ```powershell
   Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
   k6 run -e BASE_URL=http://$dns -e PROFILE=deploy -e DURATION=20m scripts/loadtest.js
   ```

4. Cửa sổ 2, khi k6 đã chạy, lệnh sau **(thay đổi AWS)**:

   ```powershell
   terraform apply tfplan
   ```

   Terraform không chờ refresh. Theo dõi bằng lệnh đầu tới khi `Status` là `Successful` (docs/runbook.md); lệnh thứ hai cho bảng cần dán vào evidence (docs/evidence/task-10.md). Cả hai chỉ đọc:

   ```powershell
   aws autoscaling describe-instance-refreshes --auto-scaling-group-name $asg --max-records 1 --query "InstanceRefreshes[0].[Status,StatusReason,PercentageComplete,InstancesToUpdate]" --output table --region ap-southeast-1
   aws autoscaling describe-instance-refreshes --region ap-southeast-1 --auto-scaling-group-name devop2-dev-app --query "InstanceRefreshes[].[InstanceRefreshId,Status,PercentageComplete,Preferences.MinHealthyPercentage,Preferences.MaxHealthyPercentage]" --output table
   ```

   Trình tự mong đợi: 2 máy mới bật (tổng 4), thành target healthy, refresh chờ warmup 240 giây, rồi 2 target cũ `draining` và 2 máy cũ bị xóa.
5. Khi refresh `Successful`, dừng k6 bằng Ctrl+C nếu còn chạy, hoặc để nó tự xong. Rồi trong cửa sổ 2:

   ```powershell
   1..10 | ForEach-Object { curl.exe -s "http://$dns/"; "" }
   terraform output app_version
   ```

6. Hoàn tác: `git restore app/package.json` (chỉ file này; không dùng `git restore .` vì các file evidence đang sửa chưa commit). Sau đó `git status --short app` không in gì.

Mong đợi: refresh có min 100%, max 200% và kết thúc `Successful`; k6 báo `http_req_failed` `0.00%`, cả hai threshold có dấu tích, exit code 0 (`$LASTEXITCODE`); mọi response có `version` mới bằng `terraform output app_version`; không có email ALARM của `devop2-dev-low-healthy-hosts`, vì instance refresh giữ tối thiểu 100% máy khỏe (docs/evidence/task-10.md, "Drill 1: instance failure", đoạn về alarm). Có request lỗi thì ghi chúng xảy ra lúc nào so với các bước refresh; nguyên nhân thường gặp là warmup ngắn hơn thời gian boot, hoặc thiếu graceful shutdown. Ghi plan, apply, bảng refresh, tóm tắt k6 và ô "The change in `app/` is reverted" vào `docs/evidence/task-10.md`, mục "Drill 3: deploy under load".

Sau khi hoàn tác, dev vẫn chạy version của diễn tập; lần deploy sau sẽ trả về version cũ bằng một instance refresh nữa (docs/runbook.md, Drill 3, bước 6). Trong buổi này không cần deploy lại, vì F17 gỡ toàn bộ dev (suy ra).

- [ ] F14. Viết postmortem của diễn tập 1

Postmortem blameless: mô tả hệ thống và quy trình đã làm gì, không nói ai sai; giờ theo UTC. Dùng mẫu ở docs/runbook.md, "Postmortem template", gồm: Date, Author, Status; Summary; Impact (thời gian, số request lỗi trên tổng, số máy healthy); Timeline (UTC) với lúc gây lỗi, lúc phát hiện, lúc bật máy thay, lúc phục hồi hẳn; Detection; Root cause (với diễn tập là lỗi cố ý tạo); Resolution and recovery; What went well; What went wrong; Action items có Owner và Due date. Ghi phương pháp đã dùng (A hay B) và mọi email alarm (mong đợi ALARM rồi OK của `devop2-dev-low-healthy-hosts`) vào timeline. Lưu vào `docs/evidence/task-10.md`, mục "Postmortem: instance failure drill". Có thể viết sau buổi, khi dev đã gỡ.

### Task 12: alarm và diễn tập alarm

- [ ] F15. Kiểm tra 4 alarm, topic và key

Chứng minh mỗi alarm gửi email khi vào ALARM và khi về OK, qua topic mã hóa. Lệnh chỉ đọc (nguồn: docs/runbook.md, "Check the alarms of an environment"; docs/evidence/task-12.md):

```powershell
aws cloudwatch describe-alarms --region ap-southeast-1 --alarm-name-prefix devop2-dev- --query "MetricAlarms[].[AlarmName,MetricName,StateValue,length(AlarmActions),length(OKActions)]" --output table
```

Mong đợi: 4 dòng, metric `HealthyHostCount`, `HTTPCode_Target_5XX_Count`, `HTTPCode_ELB_5XX_Count`, `CPUUtilization`; mỗi dòng 1 ALARM action và 1 OK action; khi máy đã healthy thì mọi alarm ở `OK`. `INSUFFICIENT_DATA` của alarm CPU trong 10 phút đầu là bình thường. Diễn tập của Task 10 làm alarm nào vào `ALARM` thì ghi vào postmortem (F14); F16 chỉ bắt đầu khi `devop2-dev-low-healthy-hosts` đã về `OK`.

**Kiểm 15 phút không có request.** Load balancer có gửi `HealthyHostCount` khi không có request nào không: chưa kiểm chứng. Sau diễn tập 3 (F13), không gửi request nào tới load balancer trong 15 phút; viết postmortem (F14) trong lúc chờ. Rồi chạy lại lệnh `describe-alarms` ở trên và ghi trạng thái của `devop2-dev-low-healthy-hosts`. `OK` nghĩa là metric vẫn tới khi không có traffic. `INSUFFICIENT_DATA` nghĩa là không, và khi đó alarm không gửi email nào trên một môi trường không có traffic: báo TL trước F16 (nguồn: docs/runbook.md, "Check the alarms of an environment"; docs/evidence/task-12.md, "OK emails after the deployment", ô cuối). Lúc nào dev đã chạy ổn mà 15 phút không có request (ví dụ trong lúc làm F3–F5, chỉ xem console) cũng làm được bước này.

Console: CloudWatch, mỗi alarm, tab **Actions** trỏ tới topic `devop2-alerts`; tab **History** sau một lần đổi trạng thái có `Successfully executed action arn:aws:sns:...` (che account ID). Lỗi nhắc tới encryption key nghĩa là key policy chưa cho CloudWatch dùng key (ADR 0008); gửi ảnh cho TL. KMS console, **Customer managed keys**: alias `alias/devop2-alerts`, key rotation enabled. SNS console, **Topics**: `devop2-alerts`, encryption bật với key đó; subscription ở trạng thái Confirmed.

Ghi bảng alarm vào `docs/evidence/task-12.md`, mục "dev plan and apply", và trạng thái sau 15 phút vào ô cuối của mục "OK emails after the deployment". Các ô KMS và SNS của mục "Bootstrap plan and apply" và ô Confirmed của mục "Email subscription" đã ghi ở D12 và D9; chỉ ghi lại nếu khi đó bỏ sót (bảng `list-subscriptions` của F1 dùng được).

- [ ] F16. Diễn tập alarm: dừng app trên một máy

Chứng minh khi một máy hỏng, team nhận email ALARM rồi email OK. Dev có `asg_min_size = 2`, và `devop2-dev-low-healthy-hosts` báo khi ít hơn 2 target khỏe trong 2 chu kỳ 60 giây; dừng app trên một máy thì còn 1 target khỏe. Phải tạm dừng `ReplaceUnhealthy`: ASG vẫn đánh dấu máy là Unhealthy nhưng không thay nó, nên số target khỏe giữ ở 1 cho tới khi bạn bật app lại, và email ALARM, OK đi theo đúng hai lệnh của bạn, không theo thời gian boot của máy thay thế (nguồn: docs/runbook.md, "Alarm drill: stop the app on one instance"; docs/learning/task-12.md, Bước 3). Chỉ bắt đầu khi `devop2-dev-low-healthy-hosts` ở `OK` và các email sau deploy (kể cả cặp ALARM, OK của lần dựng, nếu có) đã tới. Ghi giờ mọi sự kiện, một múi giờ cho cả bảng.

1. Lệnh đầu **(thay đổi AWS)**, lệnh sau chỉ đọc và phải in `ReplaceUnhealthy`:

   ```powershell
   aws autoscaling suspend-processes --auto-scaling-group-name devop2-dev-app --scaling-processes ReplaceUnhealthy --region ap-southeast-1
   aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names devop2-dev-app --query "AutoScalingGroups[0].SuspendedProcesses[].ProcessName" --output text --region ap-southeast-1
   ```

2. Cửa sổ khác, trong `envs/dev`, gửi request đều để load balancer có số liệu (`HealthyHostCount` có cần request hay không: chưa kiểm chứng, xem kết quả kiểm 15 phút ở F15):

   ```powershell
   $env:AWS_PROFILE = "devop2"
   Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
   $dns = terraform output -raw alb_dns_name
   while ($true) { curl.exe -s -o NUL -m 5 "http://$dns/"; Start-Sleep -Seconds 2 }
   ```

3. Mở Session Manager vào một máy (lệnh `start-session` ở F9, hoặc EC2 console, **Connect**, **Session Manager**), rồi:

   ```bash
   sudo systemctl stop app
   systemctl status app --no-pager
   ```

   Dòng `Active:` phải là `inactive (dead)`. Giữ phiên mở. Mong đợi: khoảng 20 giây sau target thành `unhealthy`, còn 1 target khỏe, dưới mức 2; 2–3 phút sau có email **ALARM** của `devop2-dev-low-healthy-hosts`. Email ALARM của `devop2-dev-target-5xx` hay `devop2-dev-elb-5xx` có thể tới hoặc không. Sau 5 phút chưa có email thì chụp tab **History** của alarm, chạy lệnh dưới (chỉ đọc; `--query` bỏ ARN của ASG), ghi cả hai vào evidence và gửi TL trước khi làm lại:

   ```powershell
   aws autoscaling describe-scaling-activities --auto-scaling-group-name devop2-dev-app --max-items 5 --query "Activities[].[StartTime,StatusCode,Description]" --output table --region ap-southeast-1
   ```

4. Sau email ALARM, trong cùng phiên: `sudo systemctl start app`, rồi `systemctl status app --no-pager` (mong đợi `active (running)`). Khoảng 20 giây sau target `healthy`, lại có 2 target khỏe; 1–2 phút sau có email **OK** của cùng alarm, với trạng thái trước đó là `ALARM`, không phải `INSUFFICIENT_DATA`. Gõ `exit`.
5. Ngay sau email OK, lệnh sau **(thay đổi AWS)**; rồi chạy lại lệnh `describe-auto-scaling-groups` của bước 1, lần này không in gì:

   ```powershell
   aws autoscaling resume-processes --auto-scaling-group-name devop2-dev-app --scaling-processes ReplaceUnhealthy --region ap-southeast-1
   ```

   ASG có thể thay máy vừa diễn tập, vì nó đã đánh dấu máy đó Unhealthy lúc tạm dừng. Nó xóa máy đó rồi mới bật máy mới, nên chỉ còn 1 target khỏe cho tới khi máy mới boot xong, và có thể có **cặp email ALARM, OK thứ hai** của `devop2-dev-low-healthy-hosts`. Việc này bình thường; ghi giờ vào hai dòng "Second ALARM email during the replacement, if any" và "Second OK email after the replacement is healthy, if any" của bảng "Times" (nguồn: docs/runbook.md, "Alarm drill: stop the app on one instance", bước 4; docs/evidence/task-12.md, "4. Resume the replacement"). Không bao giờ để process tạm dừng: một máy hỏng thật sẽ không được thay.
6. Dừng vòng `curl.exe` bằng Ctrl+C.

Ghi vào `docs/evidence/task-12.md`, mục "Alarm drill: stop the app on one instance": output từng bước, bảng "Times" (kể cả lần thay máy và cặp email thứ hai, nếu có), ảnh email ALARM và email OK (cắt địa chỉ email và account ID), tab **History** của alarm (chuyển ALARM, về OK, `Successfully executed action arn:aws:sns:...`).

Bật cost allocation tag (khoảng 24 giờ sau lần deploy đầu có tag) và Cost Explorer nằm ở phần H, không thuộc phần này.

### Gỡ dev cuối buổi

- [ ] F17. Gỡ `envs/dev` và kiểm tra tài khoản

NAT gateway, load balancer và máy tính tiền theo giờ kể cả khi không có traffic. Chỉ gỡ `envs/dev`; `bootstrap/` (bucket, topic, key, subscription) giữ lại (nguồn: docs/runbook.md, "End-of-session checklist"). `DEV_AUTO_APPLY` phải là `false` (F1). Cửa sổ mới hoặc đã xóa `.terraform/` thì chạy `terraform init -backend-config=backend.hcl` trước. Lệnh `terraform destroy` **(thay đổi AWS)** in danh sách sẽ xóa và hỏi xác nhận; gõ `yes`:

```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform destroy
```

Mong đợi: `Plan: 0 to add, 0 to change, 43 to destroy.` và `Destroy complete! Resources: 43 destroyed.` (docs/learning/task-12.md, Bước 6, suy ra; so với docs/evidence/task-16.md, "Resource counts"). ASG xóa máy trước khi tự xóa, nên bước này mất vài phút.

Kiểm tra, chỉ đọc (nguồn: docs/evidence/task-16.md, "Final cleanup", bước 3 và 4):

```powershell
terraform state list
aws ec2 describe-nat-gateways --filter "Name=tag:Project,Values=devop2" "Name=state,Values=pending,available,deleting" --query "NatGateways[].[NatGatewayId,State]" --output text --region ap-southeast-1
aws ec2 describe-addresses --filters "Name=tag:Project,Values=devop2" --query "Addresses[].[AllocationId,PublicIp]" --output text --region ap-southeast-1
aws ec2 describe-instances --filters "Name=tag:Project,Values=devop2" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query "Reservations[].Instances[].InstanceId" --output text --region ap-southeast-1
aws elbv2 describe-load-balancers --names devop2-dev-alb --query "LoadBalancers[].LoadBalancerName" --output text --region ap-southeast-1
```

Mong đợi: 4 lệnh đầu không in gì; lệnh cuối báo lỗi `LoadBalancerNotFound`. Console: VPC **NAT gateways** không còn NAT ở Available (NAT đã xóa vẫn hiện Deleted khoảng 1 giờ, bình thường); **Elastic IPs** không còn địa chỉ có tag `Project = devop2`; EC2 **Load balancers** không còn `devop2-dev-alb`, **Instances** không còn máy Running có tag `Project = devop2`; IAM không còn role `devop2-dev-app`; CloudWatch không còn alarm bắt đầu bằng `devop2-dev-`; S3 vẫn còn state bucket và artifacts bucket; SNS vẫn còn topic `devop2-alerts` và subscription.

Dán dòng `Destroy complete!` và đánh dấu các ô kiểm tương ứng vào mục "Destroy ..." của `docs/evidence/task-04.md` đến `task-10.md` và `task-12.md` (`task-03.md` không có mục này). Sau buổi cuối của phần F, tick dòng 6 của "Owner's checklist" trong `docs/evidence/task-16.md`. Hôm sau, mở Billing console kiểm không còn phí theo giờ, và xem chi phí thật của buổi diễn tập trong Cost Explorer (docs/evidence/task-10.md, "Cost note").

Nếu lỗi: các nguồn không mô tả cách xử lý khi `destroy` dừng giữa chừng (chưa kiểm chứng). Gửi lỗi cho TL, và đừng xóa tay tài nguyên nào trên console khi chưa hỏi.

## Phần G. CI/CD và prod (Task 11, 13, 14, 15)

Điều kiện: phần E xong; phần F xong và dev đã gỡ, nên state của dev và prod đều rỗng. Dev chạy và tính tiền theo giờ từ G5 tới G17 (khoảng 0,128 USD/giờ), prod thêm từ G9 tới G12 (khoảng 0,218 USD/giờ) (`docs/cost-estimate.md`, mục 2). Làm G5–G17 liền một buổi. Nếu phải dừng giữa chừng: đặt `DEV_AUTO_APPLY` = `false`, gỡ prod như G12 nếu prod đang chạy, gỡ dev như G17; buổi sau dựng lại dev từ máy như F2 rồi làm tiếp. Không để dev hay prod chạy qua đêm.

Trong cả phần này: không bao giờ bấm **Cancel workflow** trên một run có `deploy-dev` hay `deploy-prod` đang chạy, và đừng để job chạy tới `timeout-minutes` 60. Nhóm concurrency `cd-dev`, `cd-prod` không bao giờ hủy một deployment đang chạy, nhưng nút hủy và timeout thì có (`.github/workflows/cd.yml:64-72`, `:372-378`). Lỡ xảy ra: đặt `DEV_AUTO_APPLY` = `false` và làm cùng TL theo `docs/runbook.md`, "A deployment job was cancelled or timed out (Task 16)", trước khi chạy Terraform nào khác trong môi trường đó (Phụ lục 1 có tóm tắt). Ghi lại trong `docs/evidence/task-14.md`, "Approval of deploy-prod", ô cuối.

- [ ] G1. **Commit evidence hiện có, mở PR từ `task-16-evidence`**

PR này cho thấy job `plan` lấy credential tạm qua OIDC với role chỉ đọc và ghi plan vào job summary (Task 13).
```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
git branch --show-current
git status
git grep -n -E "[0-9]{4}-?[0-9]{4}-?[0-9]{4}" -- docs/evidence
git add docs/evidence bootstrap/terraform.tf
git commit -m "docs(evidence): add bootstrap and dev session evidence"
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
git push -u origin task-16-evidence
gh pr create --base main --head task-16-evidence --web
```
Mong đợi: branch `task-16-evidence`; `git grep` (biểu thức che account ID của `.github/workflows/ci.yml`) không in gì, hoặc chỉ in số không phải account ID, ví dụ số run trong URL: kiểm từng dòng; mọi dòng Summary của `check.ps1` là `PASS`. Issue Task 16 đã đóng khi merge `task-16-wrap-up`, nên xóa dòng `Closes #` trong mẫu.

- [ ] G2. **Đọc plan của dev và prod trong PR**

Mong đợi (`docs/learning/task-13.md`, bước 3): `checks`, `plan (dev)` và `plan (prod)` xanh. **Summary** của mỗi job có tiêu đề `Terraform plan: dev` (hoặc `prod`), dòng `Plan:` và khối **Full plan of envs/dev** gập lại. State rỗng nên dev `Plan: 43 to add, 0 to change, 0 to destroy.`, prod `Plan: 45 to add, 0 to change, 0 to destroy.`. Ctrl+F tìm account ID trong summary và log: không thấy. Đầu log của bước **Configure AWS credentials** in các input của action: dòng `role-to-assume` hiện `***`, không phải ARN, vì ARN là secret; log của bước đó cũng hiện phiên của role với account ID đã che (`docs/learning/task-13.md`, bước 3; `docs/evidence/task-13.md`, "Pull request plans").
Ghi vào: `docs/evidence/task-13.md`, "Pull request plans" (lần tìm account ID chỉ ghi "not found"; tick ô `role-to-assume: ***`); 2 dòng `Plan:` vào mục **Plan result** của PR.
Plan của PR chạy với `-lock=false`, nên không bao giờ lỗi vì khóa state. Đổi lại, plan chạy đúng lúc một deployment của cùng môi trường đang chạy có thể hiện thay đổi mà deployment đó đang làm: chạy lại job sau khi deployment xong (`.github/workflows/ci.yml:169-189`; `docs/runbook.md`, "CI plans for pull requests (Task 13)").
Nếu `plan` vẫn Skipped: thiếu variable `TF_STATE_BUCKET` (E6); tạo nó rồi **Re-run all jobs**. Nếu job lỗi (`docs/runbook.md`, "CI plans for pull requests (Task 13)", đoạn "If the job fails"): lỗi ở **Configure AWS credentials** không nêu tên role (nguyên văn: chưa kiểm chứng) thì secret `AWS_PLAN_ROLE_ARN` thiếu hoặc rỗng (E3); `Not authorized to perform sts:AssumeRoleWithWebIdentity` thì so trust policy của `devop2-ci-plan` với `github_oidc_subject_prefix` trong `bootstrap/terraform.tfvars`; `AccessDenied` thì ghi action, báo TL, không tự nới quyền role.

- [ ] G3. **CloudTrail: lần assume role của job plan (chỉ đọc)**

ADR 0005 ghi STS lưu mỗi lần `AssumeRoleWithWebIdentity`; bước này kiểm điều đó và xem trường nào chứa `sub` của token. Ghi giờ bắt đầu của `plan (dev)` và `plan (prod)`, kèm múi giờ. Console: **CloudTrail**, **Event history**, Region `ap-southeast-1` (sự kiện có hiện ở Region này không: chưa kiểm chứng), **Lookup attributes** = **Event name**, giá trị `AssumeRoleWithWebIdentity`. Hoặc:
```powershell
aws cloudtrail lookup-events --region ap-southeast-1 --lookup-attributes AttributeKey=EventName,AttributeValue=AssumeRoleWithWebIdentity --max-items 10 --query "Events[].[EventTime,EventName,Username]" --output table
```
Mong đợi: ít nhất 2 dòng, mỗi job `plan` một dòng, giờ khớp với 2 job; mỗi lần chạy lại job thêm dòng mới (`docs/evidence/task-13.md`, "CloudTrail: the role assumption of a plan run"). Mở từng sự kiện, điền bảng của `docs/evidence/task-13.md`, "CloudTrail: the role assumption of a plan run": `eventTime`; tên role (mong đợi `devop2-ci-plan`); `roleSessionName` (mong đợi `GitHubActions`, chưa kiểm chứng); `sub` (mong đợi `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:pull_request`; ghi tên trường bạn thật sự thấy); audience `sts.amazonaws.com`; host `token.actions.githubusercontent.com`; `additionalEventData.identityProviderConnectionVerificationMethod`. Trước khi dán: che account ID ở `recipientAccountId`, `resources`, mọi ARN và `principalId`; cắt bỏ cả khối `credentials` của `responseElements`.

- [ ] G4. **Demo: PR có lỗi `terraform fmt` không merge được**

Chứng minh ruleset chặn merge khi required check `checks` đỏ (`docs/learning/task-13.md`, bước 4; `docs/evidence/task-13.md:120-129`). Branch demo tạo từ `main`, để PR chỉ có một thay đổi. Trước khi chuyển branch, working tree phải sạch: evidence của G2, G3 đang sửa dở trong `docs/evidence/task-13.md` làm `git switch` báo lỗi, vì file này khác nhau giữa `main` và `task-16-evidence`. Nếu `git status --short` in file nào, commit chúng trên `task-16-evidence` trước (chưa push; G5 push).
```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
git status --short
git add docs/evidence
git commit -m "docs(evidence): add the Task 13 pull request evidence"
git status --short
git switch -c demo-fmt-error main
```
Mong đợi: lần `git status --short` thứ hai không in gì. Nếu lần đầu đã không in gì thì bỏ qua `git add` và `git commit`. Mở `modules/network/outputs.tf`, thêm vài dấu cách trước một dòng `value = ...`, lưu.
```powershell
git add -- modules/network/outputs.tf
git commit -m "test: badly formatted file for the ruleset demo"
git push -u origin demo-fmt-error
gh pr create --base main --head demo-fmt-error --web
```
Mong đợi: `checks` đỏ ở bước `terraform fmt -check -recursive`, log có `-diff` chỉ đúng dòng bạn sửa; `plan` bị bỏ qua vì `needs: checks` (`.github/workflows/ci.yml:86`); ô merge báo không merge được vì required check `checks` chưa đạt. Chụp ảnh ô merge. Đóng PR, không merge, bấm **Delete branch**, rồi trên máy:
```powershell
git switch task-16-evidence
git branch -D demo-fmt-error
```
Ghi vào: cùng mục của `docs/evidence/task-13.md` (URL PR demo, ảnh, các ô tick).

- [ ] G5. **Merge PR evidence với `DEV_AUTO_APPLY` = `true`: `deploy-dev` dựng dev** **(thay đổi GitHub)** **(thay đổi AWS)**

Task 14: merge vào `main` tự deploy dev. Trước tiên điền evidence của G2–G4 vào `docs/evidence/task-13.md`, rồi `git add docs/evidence`, `git commit -m "docs(evidence): add Task 13 evidence"`, `git push`, chờ `checks` xanh lại. Sửa biến `DEV_AUTO_APPLY` thành `true` trên tab **Variables** (tên nút sửa: chưa kiểm chứng), kiểm:
```powershell
gh variable get DEV_AUTO_APPLY
```
Mong đợi `true`. Merge PR bằng **Create a merge commit**; push vào `main` chạy **CD**. Mong đợi (`docs/learning/task-14.md`, bước 5):
- `deploy-dev`: trang run hiện deployment tới `dev`; đầu log bước **Configure AWS credentials** có `role-to-assume: ***`; log bước **Deploy the saved plan** kết thúc bằng `Apply complete!`; plan là `Plan: 43 to add, 0 to change, 0 to destroy.` vì state dev rỗng. Để job chạy xong, không bấm **Cancel workflow** dù có vẻ chậm (apply chờ tới 10 phút cho 2 máy `InService`, docs/learning/task-09.md, Bước 1).
- `plan-prod`: xanh, đầu log bước **Configure AWS credentials** có `role-to-assume: ***`, summary `skipped: prod state is empty`, không có artifact. `deploy-prod`: Skipped, không hỏi duyệt.
- Ctrl+F account ID trong summary và log: không thấy.
- Email: dev dựng từ state rỗng, nên như F2 có tới 4 email OK và có thể một cặp ALARM, OK của `devop2-dev-low-healthy-hosts` (`docs/runbook.md`, "Check the alarms of an environment"). Chúng thuộc về lần deploy. Evidence 12 chỉ có bảng cho lần dựng ở F2, nên lần này không có ô bắt buộc.

Ghi vào: `docs/evidence/task-14.md`, "Merge to main with DEV_AUTO_APPLY = true" (kể cả ô `role-to-assume: ***`). Từ đây dev tính tiền.
Nếu job lỗi (`docs/runbook.md`, "CD deployments (Task 14)", "If a job fails"): lỗi ở **Configure AWS credentials** không nêu tên role (nguyên văn: chưa kiểm chứng) thì secret của role đó thiếu hoặc rỗng (E3); `AccessDenied` cho action `iam:` thì ghi tên action và job, gửi lỗi cho TL (sửa ở `bootstrap/`, không nới policy bằng tay); `AccessDenied` có `explicit deny` trên tài nguyên của bootstrap là `protect-bootstrap` chặn có chủ đích; `Error acquiring the state lock` thì một deployment khác, `plan-prod` hoặc Terraform trên máy đang giữ khóa của môi trường đó (plan của PR và drift không lấy khóa): khi bên kia xong, mở run CD lỗi, **Re-run jobs**, **Re-run failed jobs**, không bấm **Run workflow** mới. Khóa vẫn còn sau khi run giữ nó đã kết thúc là do một job bị hủy hoặc quá giờ: xem `docs/runbook.md`, "A deployment job was cancelled or timed out (Task 16)".

- [ ] G6. **Run 1: `deploy-dev` lỗi thì không plan prod** **(thay đổi GitHub)**

Kiểm `if` của `plan-prod`: `deploy-dev` đỏ thì không plan prod (`.github/workflows/cd.yml:186-191`). `DEV_AUTO_APPLY` vẫn là `true`. Trong `bootstrap/` (đã `init` ở E3), in ARN thật:
```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
terraform output -raw ci_apply_dev_role_arn
```
Tab **Secrets**, sửa secret `AWS_APPLY_DEV_ROLE_ARN` (tên nút sửa: chưa kiểm chứng). GitHub không hiện giá trị cũ, nên gõ lại toàn bộ: dán nguyên output trên, thêm `-missing` vào cuối, lưu. Role tên đó không tồn tại. Không dán ARN vào file hay evidence. Rồi **Actions**, **CD**, **Run workflow**, branch `main`, **Run workflow**.
Mong đợi: `deploy-dev` lỗi ở **Configure AWS credentials**, trước `terraform init`, nên AWS không đổi; `plan-prod` Skipped, không plan, không artifact; `deploy-prod` Skipped, không hỏi duyệt. Nếu `deploy-prod` vẫn hỏi duyệt: **Reject**. Rồi sửa lại secret `AWS_APPLY_DEV_ROLE_ARN`: dán đúng output của lệnh trên, không có `-missing`, lưu đè **(thay đổi GitHub)**. GitHub không hiện được giá trị; lần `deploy-dev` sau qua được **Configure AWS credentials** là bằng chứng (`docs/evidence/task-14.md`, "Run 1"). Ghi vào: `docs/evidence/task-14.md`, "First prod deployment (manual run)", "Run 1".

- [ ] G7. **Run 2: `DEV_AUTO_APPLY` = `false`, chạy tay CD để plan prod từ state rỗng** **(thay đổi GitHub)**

Chạy tay là cách để plan prod khi state rỗng; push thì bỏ qua (`docs/runbook.md`, "Build prod for the first time, or again after a teardown"). Đặt `DEV_AUTO_APPLY` = `false`, kiểm bằng `gh variable get DEV_AUTO_APPLY` (mong đợi `false`), rồi **Run workflow** trên `main` như G6.
Mong đợi: `deploy-dev` Skipped; `plan-prod` chạy với role plan, summary `Plan: 45 to add, 0 to change, 0 to destroy.`; `deploy-prod` **Waiting**, có **Review deployments**. Nếu `deploy-prod` hiện **Skipped** thay vì **Waiting**: điều kiện `if` sai, dừng và báo TL. Ctrl+F account ID: không thấy. Ghi vào: `docs/evidence/task-14.md`, "Run 2"; ảnh **Waiting** cho "Approval of deploy-prod".

- [ ] G8. **Kiểm file plan đã mã hóa (chỉ đọc)**

Trang run, phần **Artifacts**, tải `prod-plan` (GitHub giao file zip; giả định trình duyệt lưu vào `C:\Users\a\Downloads`).
```powershell
Expand-Archive -Path "C:\Users\a\Downloads\prod-plan.zip" -DestinationPath "C:\Users\a\Downloads\plan-artifact"
Get-ChildItem "C:\Users\a\Downloads\plan-artifact" | Select-Object Name, Length
[System.Text.Encoding]::ASCII.GetString((Get-Content -Path "C:\Users\a\Downloads\plan-artifact\prod-plan.tar.gz.enc" -Encoding Byte -TotalCount 8))
Remove-Item -LiteralPath "C:\Users\a\Downloads\plan-artifact" -Recurse
Remove-Item -LiteralPath "C:\Users\a\Downloads\prod-plan.zip"
```
Mong đợi: một file `prod-plan.tar.gz.enc`; lệnh thứ ba in `Salted__`, phần đầu mà `openssl enc -salt` ghi; trang run ghi artifact giữ 1 ngày (`.github/workflows/cd.yml:347`). Ghi vào: `docs/evidence/task-14.md`, "Encrypted prod plan".

- [ ] G9. **Duyệt `deploy-prod` để dựng prod** **(thay đổi AWS)**

Đọc summary của `plan-prod` như đọc một PR, rồi **Review deployments**, đánh dấu `prod`, **Approve and deploy**. Duyệt trong vòng 1 ngày: artifact hết hạn sau 1 ngày, duyệt muộn thì bước tải lỗi và phải chạy tay lại.
Mong đợi: log của `deploy-prod` có `role-to-assume: ***` ở đầu bước **Configure AWS credentials**, rồi tải artifact, giải mã, `terraform init`, rồi bước **Deploy the approved plan** chạy file `tfplan`, không có bước plan; summary `Deployment: prod` có `Apply complete! Resources: 45 added, 0 changed, 0 destroyed.`, khớp dòng `Plan:` của G7. Không bấm **Cancel workflow** khi job đang chạy (xem đầu phần G). Prod dựng từ state rỗng, nên có tới 4 email OK và có thể một cặp ALARM, OK của `devop2-prod-low-healthy-hosts` (`docs/runbook.md`, "Check the alarms of an environment"); chúng thuộc về lần deploy. Ghi vào: `docs/evidence/task-14.md`, "Approval of deploy-prod" (kể cả ô `role-to-assume: ***` và ô "Nobody cancelled the run ...").
Nếu lỗi (`docs/runbook.md`, "If a job fails"): `Saved plan is stale` hoặc `bad decrypt` thì chạy lại workflow và duyệt plan mới; `AccessDenied` thì gửi nguyên văn lỗi (action, job) cho TL. Dự phòng: deploy prod từ máy theo `docs/learning/task-11.md`, bước 1 **(thay đổi AWS)**:
```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\prod"
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
terraform apply tfplan
```
Mong đợi: `Plan: 45 to add, 0 to change, 0 to destroy.` khi state rỗng; số khác thì dừng và gửi plan cho TL. Về sau, một bản deploy làm hỏng app hay hạ tầng: xem `docs/runbook.md`, "Rollback (Task 16)".

- [ ] G10. **Task 11: kiểm prod (chỉ đọc)**

Chứng minh prod dựng từ cùng module, khác đầu vào: 2 NAT gateway, `t3.small`, `10.20.0.0/16`, deletion protection (`docs/evidence/task-11.md`).
```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\prod"
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
terraform output
aws s3 ls s3://<tên state bucket>/prod/ --region ap-southeast-1
aws ec2 describe-nat-gateways --region ap-southeast-1 --filter "Name=tag:Environment,Values=prod" "Name=state,Values=available" --query "NatGateways[].[NatGatewayId,SubnetId]" --output table
aws ec2 describe-instances --region ap-southeast-1 --filters "Name=tag:Environment,Values=prod" "Name=instance-state-name,Values=running" --query "Reservations[].Instances[].[InstanceId,InstanceType,Placement.AvailabilityZone,PublicIpAddress]" --output table
$alb = terraform output -raw alb_dns_name
1..10 | ForEach-Object { curl.exe -s "http://$alb/" }
```
Mong đợi: plan `No changes.` vì CD đã deploy (`docs/evidence/task-11.md`, "prod plan and apply"); khi đó không chạy `terraform apply`, chỉ ghi "No changes." kèm URL run CD. Plan có thay đổi (ví dụ AMI mới) thì không deploy, hỏi TL. `artifact_key` dạng `app/prod/app-<12 ký tự hex>.zip`; bucket có `prod/terraform.tfstate`; 2 NAT gateway ở 2 subnet khác nhau; 2 máy `t3.small` ở `ap-southeast-1a` và `ap-southeast-1b`, cột cuối trống; 10 dòng JSON, `availabilityZone` có cả 2 AZ.
Console: VPC `devop2-prod-vpc` CIDR `10.20.0.0/16`; public `10.20.0.0/24`, `10.20.1.0/24`, private `10.20.10.0/24`, `10.20.11.0/24`; mỗi private route table gửi `0.0.0.0/0` tới NAT cùng AZ; `devop2-prod-alb` active, internet-facing, tab **Attributes**, "Deletion protection" bật; tag `Environment = prod`.
Ghi vào: `docs/evidence/task-11.md`, "prod plan and apply" và "Console checks". `terraform output` không in ARN (`envs/prod/outputs.tf` giống `envs/dev/outputs.tf`: chỉ ID, tên và DNS); trang chi tiết của load balancer trên console thì có ARN: che account ID khi chụp.

- [ ] G11. **Merge một thay đổi tài liệu khi `DEV_AUTO_APPLY` = `false`**

Merge không đụng prod thì không hỏi duyệt (`docs/learning/task-14.md`, bước 6). Prod vẫn chạy. Commit evidence của G5–G10, mở PR mới từ cùng branch:
```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
gh variable get DEV_AUTO_APPLY
git add docs/evidence
git commit -m "docs(evidence): add Task 11 and Task 14 evidence"
git push -u origin task-16-evidence
gh pr create --base main --head task-16-evidence --web
```
Mong đợi: biến là `false`; `checks` xanh; `plan (dev)` và `plan (prod)` báo `No changes.` (cả hai đang chạy). Merge bằng **Create a merge commit**. Run **CD**: `deploy-dev` Skipped; `plan-prod` báo `No changes.`; `deploy-prod` Skipped, không hỏi duyệt. Nếu plan prod có thay đổi (ví dụ AMI mới): không phải lỗi, **Reject**. Ghi vào: `docs/evidence/task-14.md`, "Merge with DEV_AUTO_APPLY = false".

- [ ] G12. **Gỡ prod** **(thay đổi AWS)**

Gỡ prod trước dev, ngược thứ tự lúc dựng (`docs/runbook.md`, "Order of operations"). Prod bật deletion protection, nên lệnh gỡ thường xóa một phần rồi lỗi ở load balancer, mà load balancer vẫn tính tiền. Tắt protection trước, qua plan đã lưu (`docs/runbook.md`, "Tear down prod (Task 11)", bước 1–5).
```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\prod"
terraform init -backend-config=backend.hcl
terraform plan -var="alb_deletion_protection=false" -out=tfplan
terraform apply tfplan
$lb = aws elbv2 describe-load-balancers --names devop2-prod-alb --query "LoadBalancers[0].LoadBalancerArn" --output text --region ap-southeast-1
aws elbv2 describe-load-balancer-attributes --load-balancer-arn $lb --query "Attributes[?Key=='deletion_protection.enabled'].Value" --output text --region ap-southeast-1
terraform destroy -var="alb_deletion_protection=false"
aws elbv2 describe-load-balancers --names devop2-prod-alb --query "LoadBalancers[].LoadBalancerName" --output text --region ap-southeast-1
aws ec2 describe-nat-gateways --filter "Name=tag:Environment,Values=prod" "Name=state,Values=pending,available,deleting" --query "NatGateways[].[NatGatewayId,State]" --output text --region ap-southeast-1
aws ec2 describe-addresses --filters "Name=tag:Environment,Values=prod" --query "Addresses[].[AllocationId,PublicIp]" --output text --region ap-southeast-1
aws ec2 describe-instances --filters "Name=tag:Environment,Values=prod" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query "Reservations[].Instances[].InstanceId" --output text --region ap-southeast-1
git status
```
Mong đợi: plan đầu `Plan: 0 to add, 1 to change, 0 to destroy.`, chỉ `module.alb.aws_lb.this` đổi `enable_deletion_protection = true -> false`; có thay đổi khác (ví dụ AMI mới) thì dừng. Lệnh đọc attribute in `false` (`$lb` chứa account ID, đừng dán). Lệnh gỡ: `Plan: 0 to add, 0 to change, 45 to destroy.`, trả lời `yes`, rồi `Destroy complete! Resources: 45 destroyed.`. Lệnh `describe-load-balancers` lỗi `LoadBalancerNotFound`, 3 lệnh sau không in gì; `git status` không có thay đổi ở `envs/prod/terraform.tfvars` (vẫn `alb_deletion_protection = true`).
Ghi vào: `docs/evidence/task-11.md`, "Tear down prod"; `docs/evidence/task-14.md`, "Teardown at the end of the session", phần 1 và 2.

- [ ] G13. **Task 15: lần drift đầu khi dev đang chạy (chỉ đọc)**

Dev chạy từ G5, prod đã gỡ. Kiểm một lần cài đặt **Watch** của repo và thông báo của GitHub, để issue mới gửi thông báo cho bạn (`docs/runbook.md`, "Handling drift (Task 15)").
```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```
Mong đợi: `No changes.`. Trước khi chạy drift, xem tab **Actions**: không có run **CD** nào đang chạy. Plan drift không lấy khóa state (`-lock=false`), nên chạy đúng lúc một `deploy-dev` hay `deploy-prod` đang chạy có thể hiện thay đổi mà deployment đó đang làm; khi đó chạy lại drift sau khi deployment xong (`.github/workflows/drift.yml:149-154`; `docs/runbook.md`, "Handling drift (Task 15)", bước 3). Rồi **Actions**, **Drift detection**, **Run workflow**, branch `main`, **Run workflow**. Mong đợi: `drift (dev)` xanh, summary `No drift: the resources match the code on main.`; `drift (prod)` xanh, summary `skipped: prod has no state (state is empty), so there is nothing to compare. No plan, no issue.`. Dev báo drift khi bạn chưa sửa gì: đọc runbook, "Handling drift (Task 15)", bước 3 (code chưa deploy, AMI mới, deployment chạy cùng lúc).
Ghi vào: `docs/evidence/task-15.md`, "Drift drill", bước 1: dev do run CD của G5 dựng (URL), plan trên máy `No changes.`.

- [ ] G14. **Sửa tag trên console, chạy drift, thấy issue** **(thay đổi AWS)**

VPC console, Region `ap-southeast-1`, **Your VPCs**, chọn `devop2-dev-vpc`, tab **Tags**, **Manage tags**, đổi giá trị tag `Owner` thành `drift-test`, **Save**. Ghi giờ. Chạy tay **Drift detection** trên `main`.
Mong đợi (`docs/learning/task-15.md`, bước 2): `drift (dev)` **xanh**, summary có dòng `Plan:` và `Drift found. New issue: <URL>`; `drift (prod)` skipped; tab **Issues** có `Drift detected: dev`; trong **Plan of envs/dev (account ID masked)**: `module.network.aws_vpc.this` cập nhật tại chỗ (`~`), dòng `"Owner" = "drift-test" -> "<owner trong envs/dev/terraform.tfvars>"`, `Plan: 0 to add, 1 to change, 0 to destroy.`. Ghi dòng đó nằm dưới `tags_all`, `tags` hay cả hai (chưa kiểm chứng). Ctrl+F account ID trong issue: không thấy.
Chạy tay lần hai. Mong đợi: issue đó có thêm một comment, không có issue thứ hai; summary `Drift found. Comment added to the open issue #<number>.`. Ghi vào: `docs/evidence/task-15.md`, "Drift drill" (bảng giờ, URL issue, các ô tick, kể cả ô "No CD deployment of dev ran during the drift run": so giờ của run drift với các run CD trên **Actions**; có `deploy-dev` chạy cùng lúc thì chạy lại drift sau khi nó xong và dùng run đó).

- [ ] G15. **Tìm người sửa trong CloudTrail (chỉ đọc)**
```powershell
aws cloudtrail lookup-events --region ap-southeast-1 --lookup-attributes AttributeKey=EventName,AttributeValue=CreateTags --max-items 5 --query "Events[].[EventTime,EventName,Username]" --output table
```
Hoặc console: **CloudTrail**, **Event history**, **Lookup attributes** = **Event name**, `CreateTags`. Mong đợi: một dòng `CreateTags`, user `devop2-admin`, giờ khớp giờ bạn sửa tag; mở sự kiện để thấy `vpc-...` và tag mới trong `requestParameters`. Ghi sự kiện hiện ra sau bao lâu (chưa kiểm chứng). Bản ghi chứa account ID ở `userIdentity`, `recipientAccountId` và ARN: che trước khi dán. Ghi vào: `docs/evidence/task-15.md`, "CloudTrail: who made the change".

- [ ] G16. **Deploy lại code để trả tag, rồi đóng issue** **(thay đổi AWS)**

Code đúng, sửa trên console sai, nên chọn "revert": deploy lại code (`docs/runbook.md`, "Handling drift (Task 15)", bước 4).
```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform plan -out=tfplan
terraform apply tfplan
```
Mong đợi: `Plan: 0 to add, 1 to change, 0 to destroy.`, chỉ tag của VPC (có thay đổi khác thì dừng, đọc kỹ); `Apply complete! Resources: 0 added, 1 changed, 0 destroyed.`. Chạy tay **Drift detection**: dev `No drift: the resources match the code on main.`; issue vẫn mở, vì workflow không bao giờ đóng issue. Đóng bằng tay, kèm link run:
```powershell
gh issue close <số issue> --comment "Reverted from the laptop. Drift run <URL của run> reports No drift."
```
Ghi vào: `docs/evidence/task-15.md`, "Revert and close".

- [ ] G17. **Gỡ dev** **(thay đổi AWS)**

`DEV_AUTO_APPLY` phải là `false` trước khi gỡ dev, nếu không lần merge sau dựng lại dev (`docs/runbook.md`, "End-of-session checklist").
```powershell
gh variable get DEV_AUTO_APPLY
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform destroy
terraform state list
```
Mong đợi: `false`; trả lời `yes`, `Destroy complete! Resources: 43 destroyed.`; `terraform state list` không in gì. EC2 console: không còn `devop2-dev-alb`, không máy nào đang chạy có tag `Project = devop2`; VPC console: không NAT gateway nào Available. Ghi vào: `docs/evidence/task-15.md`, "Destroy at the end of the session"; `docs/evidence/task-14.md`, "Teardown at the end of the session", phần 3.

- [ ] G18. **Chạy drift lần cuối: cả hai bị bỏ qua**

**Actions**, **Drift detection**, **Run workflow** trên `main`. Mong đợi: `drift (dev)` và `drift (prod)` xanh, summary `skipped: dev has no state (state is empty), so there is nothing to compare. No plan, no issue.` và dòng tương tự với `prod`; không có issue mới. Hôm sau, run theo lịch 01:17 UTC cũng ghi `skipped` cho dev; ghi URL và giờ bắt đầu thật, hoặc ghi rằng hôm đó không có run theo lịch (`docs/learning/task-15.md`, bước 5).
Ghi vào: `docs/evidence/task-15.md`, "Workflow on main" (URL run) và "Destroy at the end of the session" (URL run theo lịch). Tick dòng 7 của "Owner's checklist" trong `docs/evidence/task-16.md`.

## Phần H. Chi phí (Task 12, 16)

- [ ] H1. **Bật cost allocation tag `Project` và `Environment`** **(thay đổi AWS)**

Billing chỉ nhóm chi phí theo tag đã bật, và AWS chỉ cho bật sau khi đã thấy tag trên tài nguyên, tới 24 giờ sau lần deploy đầu có dùng tag (`docs/runbook.md`, "Activate the cost allocation tags"). Bootstrap đã gắn cả hai tag (`bootstrap/providers.tf:4-10`), nên làm được từ 24 giờ sau lần deploy bootstrap ở phần D. Làm càng sớm càng tốt, kể cả trước phần F: chi phí trước lúc bật nằm ở nhóm "No tag key", vì việc bật chỉ áp dụng từ lúc đó (`docs/cost-estimate.md:94`, chưa kiểm chứng). Chọn **một** trong hai cách. TL đề xuất cách B (console): làm một lần, các lần plan `bootstrap/` sau không phải nhớ thêm `-var`.
Cách A, Terraform (khớp mẫu evidence của Task 12):
```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
$env:TF_VAR_budget_email = "<email của bạn>"
$env:TF_VAR_alert_email = "<email của bạn>"
terraform init -backend-config=backend.hcl
terraform plan -var="activate_cost_allocation_tags=true" -out=tfplan
terraform apply tfplan
```
Mong đợi: `Plan: 2 to add, 0 to change, 0 to destroy.` (`aws_ce_cost_allocation_tag.this["Environment"]` và `["Project"]`). AWS chưa liệt kê tag thì lệnh deploy lỗi (nội dung lỗi: chưa kiểm chứng): chờ rồi chạy lại. Mọi lần plan `bootstrap/` sau đó phải có cùng `-var`, nếu không plan gỡ 2 tài nguyên này (`2 to destroy`). Đừng ghi biến này vào `bootstrap/terraform.tfvars`: `terraform test` đọc file đó, và run `cost_allocation_tags_are_off_by_default` đòi giá trị `false` (`bootstrap/tests/alerts.tftest.hcl:150-162`), nên `checks` sẽ đỏ (đã thử trên máy ngày 2026-12-22, `docs/runbook.md`, "Activate the cost allocation tags").
Cách B, console: Billing console, **Cost allocation tags**, **User-defined cost allocation tags**, chọn `Project` và `Environment`, **Activate**. Giữ `activate_cost_allocation_tags` là `false`, để Terraform không quản lý tag.
Mong đợi cả hai cách: trang **Cost allocation tags** hiện cả hai là Active. Ghi vào: `docs/evidence/task-12.md`, "Cost allocation tags".

- [ ] H2. **Hôm sau: số thật trong Cost Explorer (chỉ đọc)**

Billing and Cost Management, **Cost Explorer** (`docs/cost-estimate.md`, mục 4):
1. Khoảng ngày: các tháng của dự án; granularity **Monthly**.
2. **Group by**: **Tag**, `Environment`.
3. **Filters**: **Tag** `Project` = `devop2`; loại credit: **Charge type**, exclude **Credit** (tên filter và giá trị: chưa kiểm chứng).
4. Chép tổng vào bảng mục 4: `bootstrap`, `dev`, `prod`, "Credits used", "Charged". Filter `Project` ở bước 3 loại các chi phí chưa có tag, nên đọc cột "No tag key" và "Total before credits" từ một báo cáo thứ hai: cùng cách nhóm, bỏ filter `Project` (`docs/cost-estimate.md`, mục 4, bước 4). Số này không chứa account ID. So với ví dụ ước lượng cuối mục 4 (khoảng 13,5 USD; đó là giả định về số buổi, không phải số đo).
5. Đổi sang **Daily**, đọc từng ngày có buổi làm, điền cột "Real per session (USD)" và "Reason for the difference" của bảng mục 7 (ví dụ LCU khi chạy k6, phí xử lý dữ liệu NAT, buổi dài hơn dự kiến). Cost Explorer hiện chi phí của một ngày vào hôm sau (chưa kiểm chứng).

Ghi vào: `docs/cost-estimate.md`, mục 4 và 7; `docs/evidence/task-16.md`, "Real cost" (bảng, ảnh chụp báo cáo, ô "copied into sections 4 and 7"); ô ảnh Cost Explorer trong `docs/evidence/task-12.md`, "Cost allocation tags". Tick dòng 8 của "Owner's checklist". Báo TL tên đúng của filter loại credit.

## Phần I. Kết thúc (Task 16)

- [ ] I1. **Kiểm dọn dẹp cuối cùng (chỉ đọc)**

Không được còn gì tính tiền theo giờ; chỉ còn `bootstrap/` (`docs/evidence/task-16.md`, "Final cleanup", phần 1–4). Prod và dev đã gỡ ở G12, G17, nên `terraform state list` phải rỗng.
```powershell
gh variable get DEV_AUTO_APPLY
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\prod"
terraform init -backend-config=backend.hcl
terraform state list
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
terraform init -backend-config=backend.hcl
terraform state list
aws resourcegroupstaggingapi get-resources --region ap-southeast-1 --tag-filters Key=Project,Values=devop2 --query "ResourceTagMappingList[].Tags[?Key=='Environment'].Value[]" --output text
aws ec2 describe-nat-gateways --filter "Name=tag:Project,Values=devop2" "Name=state,Values=pending,available,deleting" --query "NatGateways[].[NatGatewayId,State]" --output text --region ap-southeast-1
aws ec2 describe-addresses --filters "Name=tag:Project,Values=devop2" --query "Addresses[].[AllocationId,PublicIp]" --output text --region ap-southeast-1
aws ec2 describe-instances --filters "Name=tag:Project,Values=devop2" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query "Reservations[].Instances[].InstanceId" --output text --region ap-southeast-1
aws resourcegroupstaggingapi get-resources --region ap-southeast-1 --tag-filters Key=Project,Values=devop2 --resource-type-filters elasticloadbalancing:loadbalancer --query "ResourceTagMappingList[].Tags[?Key=='Environment'].Value[]" --output text
aws elbv2 describe-load-balancers --names devop2-dev-alb --query "LoadBalancers[].LoadBalancerName" --output text --region ap-southeast-1
aws elbv2 describe-load-balancers --names devop2-prod-alb --query "LoadBalancers[].LoadBalancerName" --output text --region ap-southeast-1
```
Mong đợi: `false`; hai lần `terraform state list` không in gì; lần tìm theo tag đầu chỉ in `bootstrap`; 4 lệnh kế không in gì; 2 lệnh cuối lỗi `LoadBalancerNotFound`. Thấy `dev` hoặc `prod`: mở console của tài nguyên đó trước khi làm gì (API tag có còn liệt kê tài nguyên đã xóa một thời gian không: chưa kiểm chứng). KMS console, Region `ap-southeast-1`, **Customer managed keys**: key alias `devop2-alerts` vẫn còn (giữ có chủ đích). Hôm sau, Billing không còn phí theo giờ của NAT gateway, load balancer, EC2. Ghi vào: `docs/evidence/task-16.md`, "Final cleanup" (output và các ô tick).

- [ ] I2. **Commit evidence cuối, PR, merge**

Trước khi commit, điền nốt `docs/evidence/task-16.md`: "Local checks" (Summary có `PASS  markdown links` và `PASS  compare envs (dev, prod)`), "Documentation review", bảng "Evidence files", cột "Real "Plan:" line" của "Resource counts", URL PR Task 16. Repo không quy định nơi lưu ảnh chụp (chưa kiểm chứng); nếu commit ảnh, `git add` ảnh trước khi chạy `check.ps1`, vì bước `markdown links` chỉ nhận link tới file Git theo dõi (`docs/learning/task-16.md`, "Giải thích code").
```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
git switch task-16-evidence
git status
git grep -n -E "[0-9]{4}-?[0-9]{4}-?[0-9]{4}" -- docs/evidence docs/cost-estimate.md
git add docs/evidence docs/cost-estimate.md
git commit -m "docs(evidence): add final cleanup and real cost"
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1
git push -u origin task-16-evidence
gh pr create --base main --head task-16-evidence --web
```
Mong đợi: `git grep` không in account ID; mọi dòng Summary là `PASS`. URL PR evidence chỉ có sau khi mở PR: thêm vào "Pull request" của `docs/evidence/task-16.md`, commit, `git push` thêm lần nữa. `checks` xanh thì merge bằng **Create a merge commit**. Run **CD** sau merge: `deploy-dev` Skipped, `plan-prod` ghi `skipped: prod state is empty`, `deploy-prod` Skipped; AWS không đổi. Cuối cùng:
```powershell
git switch main
git pull
```

- [ ] I3. **Đóng issue Task 2–16**

`Closes #` đã tự đóng issue của các PR ở B7. Issue Task 3 còn mở vì không có PR; kiểm cả các issue khác.
```powershell
gh issue list --state open --limit 1000
gh issue close <số issue> --comment "Evidence: docs/evidence/task-NN.md"
```
Mong đợi: chỉ còn `Task 17: Optional: HTTPS with ACM and a custom domain` mở. Issue `Drift detected: dev` đã đóng ở G16.

- [ ] I4. **Giữ `bootstrap/` và key KMS**

Không gỡ `bootstrap/`: nó giữ state bucket (cả các bản state cũ), artifacts bucket, topic cảnh báo, budget và role CI; hai bucket có `prevent_destroy`, nên plan gỡ chúng lỗi ngay (`docs/learning/task-16.md`, bước 3). Chi phí khi chỉ còn bootstrap: khoảng 1,01 USD/tháng trong năm đầu, phần lớn là key KMS 1 USD/tháng; xoay vòng key làm thành 2 USD/tháng năm thứ hai và 3 USD từ năm thứ ba (`docs/cost-estimate.md`, mục 3; `docs/evidence/task-16.md`, "Cost note"). Tick dòng 9 của "Owner's checklist".

- [ ] I5. **Khi đóng hẳn dự án: lên lịch xóa key** **(thay đổi AWS)**

Theo `docs/runbook.md`, "Delete the alerts key (Task 16)". Trong thời gian chờ, key không tính tiền và không dùng được: CloudWatch không gửi được vào `devop2-alerts`, không còn email cảnh báo. Plan kế tiếp của `bootstrap/` sẽ đề xuất tạo key mới (provider 6.75.0 coi key `PendingDeletion` như đã xóa); deploy plan đó là tạo lại một key tính tiền. Role CI không lên lịch xóa được (`protect-bootstrap` chặn `kms:ScheduleKeyDeletion`); chỉ bạn, đăng nhập bằng `devop2-admin`, làm được.
Console: KMS, Region `ap-southeast-1`, **Customer managed keys**, chọn key alias `devop2-alerts`, **Key actions**, **Schedule key deletion**, **Waiting period (in days)** `7`, tick ô xác nhận, **Schedule deletion**; trạng thái thành **Pending deletion**. Hoặc CLI:
```powershell
$env:AWS_PROFILE = "devop2"
$keyId = aws kms describe-key --key-id alias/devop2-alerts --query "KeyMetadata.KeyId" --output text --region ap-southeast-1
aws kms schedule-key-deletion --key-id $keyId --pending-window-in-days 7 --region ap-southeast-1
aws kms describe-key --key-id $keyId --query "KeyMetadata.[KeyState,DeletionDate]" --output text --region ap-southeast-1
```
Mong đợi: `KeyState` `PendingDeletion`, `PendingWindowInDays` `7` và `DeletionDate`; lệnh cuối in `PendingDeletion` và ngày. Thiếu `--pending-window-in-days` thì AWS chờ 30 ngày. Output có ARN của key, chứa account ID: đừng dán.
Đổi ý trong 7 ngày **(thay đổi AWS)**: key bị hủy lịch xóa ở trạng thái `Disabled`, nên phải bật lại, rồi chạy lại diễn tập cảnh báo (runbook, "Alarm drill: stop the app on one instance") để chắc email tới lại:
```powershell
aws kms cancel-key-deletion --key-id $keyId --region ap-southeast-1
aws kms enable-key --key-id $keyId --region ap-southeast-1
```

- [ ] I6. **Task 17 (tùy chọn)**

HTTPS với ACM cần domain và hosted zone có phí, nên không thuộc vòng này (`docs/cost-estimate.md`, mục 6). Issue Task 17 để mở; muốn làm thì báo TL để lên kế hoạch và báo chi phí trước.

## Phụ lục 1. Khi gặp sự cố

| Triệu chứng | Làm gì | Nguồn |
|---|---|---|
| `terraform init` hoặc `tflint --init` báo `wsarecv: An established connection was aborted` | `$env:GODEBUG = "http2client=0"` trong cửa sổ đó, rồi chạy lại | `docs/runbook.md`, "Troubleshooting: provider download fails" |
| Terraform báo không tìm thấy credential hợp lệ | `aws configure export-credentials --profile devop2 --format powershell \| Invoke-Expression`, rồi chạy lại | `docs/runbook.md`, "Sign in to AWS from the command line" |
| Phiên AWS hết hạn (sau tối đa 12 giờ) | `aws login --profile devop2` | như trên |
| `Error acquiring the state lock` trên máy | Chờ bên đang giữ khóa xong: một job CD (`deploy-dev`, `plan-prod`, `deploy-prod`) hoặc một Terraform khác trên máy. Plan của PR và drift chạy với `-lock=false`, nên không bao giờ giữ khóa. Chỉ khi chắc chắn không còn tiến trình Terraform nào đang chạy mới gỡ khóa bằng `terraform force-unlock <LOCK_ID>` **(thay đổi AWS)**. Khóa còn sau khi run CD giữ nó đã kết thúc: job đó bị hủy hoặc quá giờ, xem dòng "bị hủy" bên dưới | `docs/runbook.md`, "Verify state locking (Task 2)"; "CD deployments (Task 14)", "If a job fails" |
| `deploy-dev` trên GitHub lỗi `Error acquiring the state lock` | Khi bên giữ khóa xong, mở run CD bị lỗi, **Re-run jobs**, **Re-run failed jobs**. Không bấm **Run workflow** mới, vì run tay sẽ plan cả prod khi state prod rỗng | `docs/runbook.md`, "CD deployments (Task 14)", "If a job fails" |
| `deploy-dev` hoặc `deploy-prod` bị hủy (**Cancel workflow**) hoặc chạy quá `timeout-minutes` 60 | Không chạy Terraform nào khác trong môi trường đó. Làm cùng TL: kiểm không còn run CD hay drift nào đang chạy hoặc chờ, đặt `DEV_AUTO_APPLY` = `false`; `terraform plan` trên máy (chỉ đọc) lỗi khóa và in `ID`, `Who`, `Created` của khóa: kiểm `Created` khớp giờ job bị hủy và `Who` là runner của GitHub; gỡ khóa bằng `terraform force-unlock <ID>` **(thay đổi AWS)**; plan lại và đọc từng dòng với TL. Tài nguyên có trên AWS mà không có trong state hiện `+` create: dừng, không deploy plan đó (sẽ lỗi trùng tên hoặc tạo bản thứ hai tính tiền) | `docs/runbook.md`, "A deployment job was cancelled or timed out (Task 16)" |
| Job trên GitHub lỗi ở **Configure AWS credentials** mà không nêu tên role | Secret ARN của role đó (`AWS_PLAN_ROLE_ARN`, `AWS_APPLY_DEV_ROLE_ARN` hoặc `AWS_APPLY_PROD_ROLE_ARN`) thiếu hoặc rỗng trong khi `TF_STATE_BUCKET` đã có: tạo secret (E3), rồi chạy lại job lỗi. Nguyên văn lỗi: chưa kiểm chứng | `docs/runbook.md`, "CD deployments (Task 14)", "If a job fails" |
| Plan có thay đổi hay xóa bạn không chờ đợi | Không chạy plan đó. Gửi plan (đã che account ID) cho TL | |
| Job `plan` trên GitHub báo `Not authorized to perform sts:AssumeRoleWithWebIdentity` | So trust policy của role với `github_oidc_subject_prefix` trong `bootstrap/terraform.tfvars` | `docs/runbook.md`, "CI plans for pull requests (Task 13)" |
| `AccessDenied` trong job của CI | Ghi lại tên action trong lỗi, gửi TL. Không tự nới quyền role trên console: các resource `*_exclusive` sẽ gỡ policy thêm tay ở lần deploy sau | như trên |
| Instance refresh hỏng, máy mới không healthy | Xem và hủy theo runbook, rồi rollback release bằng PR revert | `docs/runbook.md`, "Rollback (Task 16)", "A failed instance refresh" |
| Journal user data có `release download failed 5 times, giving up`, ASG thay máy liên tục | Mở Session Manager vào một máy mới ngay và đọc `sudo journalctl -t devop2-user-data --no-pager`. `403 Access Denied` lúc tải thường là key sai, vì role không có `s3:ListBucket`. Chép journal gửi TL | `docs/runbook.md`, "Connect to an app instance with Session Manager (Task 9)" |
| Gỡ prod báo lỗi ở load balancer | Deletion protection còn bật. Làm lại đúng thứ tự của runbook | `docs/runbook.md`, "Tear down prod (Task 11)" |
| State hỏng hoặc mất | Không tự sửa. Làm cùng TL theo runbook | `docs/runbook.md`, "Rollback (Task 16)", "State: restore an earlier version (last resort)" |

## Phụ lục 2. Báo lại cho TL

Sau mỗi phần, gửi vào chat (đã che account ID, không có email):

- Dòng `Plan:` và kết quả chạy plan của mỗi lần deploy hoặc teardown.
- Tên state bucket (không chứa account ID), sau bước D4.
- Giá trị `ServerSideEncryption` và `BucketKeyEnabled` ở bước D8 (mong đợi `aws:kms` và `True`).
- Trạng thái của `devop2-dev-low-healthy-hosts` sau 15 phút không có request (F15).
- Lỗi bất kỳ, chép nguyên văn.
- Khi xong phần nào, nói "xong phần X"; TL kiểm evidence và cập nhật tài liệu nếu có gì khác với thực tế.

## Phụ lục 3. Tài liệu liên quan

| Cần gì | Đọc ở đâu |
|---|---|
| Lệnh chi tiết, bằng tiếng Anh | `docs/runbook.md` |
| Giải thích khái niệm, bằng tiếng Việt | `docs/learning/task-NN.md` |
| Ô cần điền làm bằng chứng | `docs/evidence/task-NN.md` |
| Kiến trúc và các luồng | `docs/architecture.md` |
| Vì sao chọn cách này | `docs/adr/` |
| Giá và ước tính | `docs/cost-estimate.md` |
| Danh sách ngắn theo thứ tự (bản công khai) | `docs/evidence/task-16.md`, "Owner's checklist: main steps in order" |
| Các skip Checkov cần bạn duyệt | `docs/adr/0007-checkov-exceptions.md` |
