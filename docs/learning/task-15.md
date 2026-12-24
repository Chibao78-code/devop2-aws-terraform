# Task 15: Phát hiện drift

## Mục tiêu

Sau task này:

- `.github/workflows/drift.yml` chạy mỗi ngày lúc 01:17 UTC (8 giờ 17 sáng giờ Việt Nam) và khi bạn chạy tay. Với dev và prod, nó chạy `terraform plan -detailed-exitcode` bằng role chỉ đọc `devop2-ci-plan`, so code trên `main` với tài nguyên thật trên AWS.
- Môi trường đã gỡ (state rỗng) thì bỏ qua: summary ghi `skipped: <env> has no state (state is empty)`, không plan, không issue.
- Có khác biệt thì mở issue `Drift detected: <env>`, hoặc thêm comment vào issue đó nếu nó còn mở. Thân issue có link tới run, dòng `Plan:` và plan đã che account ID.
- Workflow không bao giờ sửa AWS và không tự đóng issue. Bạn xử lý theo runbook, mục "Handling drift (Task 15)", rồi đóng issue bằng tay.
- ADR 0009 ghi các quyết định thiết kế.

Task này giải quyết vấn đề 5 trong `README.md`: sửa tay trên console mà không ai biết. Sửa tay giờ hiện thành issue trong vòng một ngày, và CloudTrail cho biết ai sửa, lúc nào.

## Agent đã tạo những file nào

| File | Dùng để |
|---|---|
| `.github/workflows/drift.yml` | Workflow phát hiện drift, 1 job `drift` với matrix `dev`, `prod` |
| `app/test/drift-workflow.test.js` | 18 test đọc `drift.yml` như văn bản: trigger, quyền, điều kiện, matrix, concurrency, pin SHA, không có `${{` trong `run`, bỏ qua state rỗng, `-detailed-exitcode` và 3 mã thoát, tiêu đề issue, `sed` che account ID, không có `gh issue close` |
| `docs/adr/0009-drift-detection.md` | Quyết định: plan thường thay vì `-refresh-only`, job xanh khi có drift, bỏ qua state rỗng, không tự đóng issue |
| `docs/runbook.md` | Mục "Handling drift (Task 15)" |

`scripts/check.ps1` không cần sửa: bước `node --test (app)` tự chạy mọi file `app/test/*.test.js`, kể cả file mới. Bước Checkov của script chỉ quét Terraform; quét GitHub Actions chạy riêng (mục "Checkov" bên dưới).

Sửa từ QA Task 14 (commit ghi `task 14`):

| ID | Sửa |
|---|---|
| R14-09 | `docs/learning/task-14.md`: "vòng 3" thành "vòng 2", cho khớp `docs/qa/review-task-14.md`; ghi thêm tổng `node --test` là 119 sau 7 test QA của vòng 2 |
| R14-10 | `docs/runbook.md`, mục "CD deployments (Task 14)", phần "If a job fails": khi nhóm concurrency `cd-dev` hủy một `deploy-dev` đang chờ, `plan-prod` và `deploy-prod` của run đó cũng bị bỏ qua; run mới hơn tự plan prod, còn muốn plan cho run cũ thì chạy tay workflow CD |
| R14-11 | `bootstrap/main.tf`, statement `DenyCostAllocationTagChanges` của `protect-bootstrap`: thêm `aws-portal:ModifyBilling` cạnh `ce:UpdateCostAllocationTagsStatus`. Test viết trước trong `bootstrap/tests/ci_apply.tftest.hcl`. ADR 0006 cập nhật |

Vì sao R14-11 thêm `aws-portal:ModifyBilling`: Service Authorization Reference của Cost Explorer ghi 2 action IAM cho cùng lời gọi API `UpdateCostAllocationTagsStatus`: `ce:UpdateCostAllocationTagsStatus` và `aws-portal:ModifyBilling`. `aws-portal` là nhóm action billing đời cũ. AWS Billing User Guide ghi các action `aws-portal` hết hỗ trợ chuẩn từ tháng 7/2023, và bảng chuyển đổi xếp `ce:UpdateCostAllocationTagsStatus` vào nhóm action mới thay cho `aws-portal:ModifyBilling` (tra ngày 2026-12-22). Account tạo từ 2023-03-06 dùng action mới, nên thêm action cũ chỉ là phòng hờ cho account vẫn xét action cũ. `PowerUserAccess` cho mọi action `aws-portal:*`, và không deployment nào cần sửa billing, nên Deny thêm không chặn gì cần thiết. Hai action nằm chung một statement vì chúng thuộc cùng một lời gọi API; test cũ "mỗi statement chỉ một service" giờ có đúng một ngoại lệ là statement này.

Kết quả test trên máy: `bootstrap` ra `Success! 89 passed, 0 failed.` (số run không đổi, 3 assert đã sửa); `node --test` 137 passed (119 cộng 18 test mới).

## Bạn cần làm

Điều kiện trước:

- Các branch đã merge vào `main` theo thứ tự task, tới branch này (`docs/team.md` mục 4). Lịch chạy (`schedule`) chỉ chạy trên default branch, và nút **Run workflow** chỉ hiện khi file workflow đã nằm trên default branch (tài liệu GitHub "Events that trigger workflows").
- Repository variable `TF_STATE_BUCKET` và repository secret `AWS_PLAN_ROLE_ARN` đã có (Task 13). Chưa có variable thì job bị bỏ qua (Skipped); có variable mà thiếu secret thì job lỗi ở bước **Configure AWS credentials**.
- Đăng nhập AWS trên máy: `aws login --profile devop2`, rồi `aws sts get-caller-identity` (Arn kết thúc bằng `user/devop2-admin`).

Ghi giờ của từng bước vào bảng trong `docs/evidence/task-15.md`, dùng một múi giờ và ghi rõ múi giờ đó.

### Bước 1. Chạy thử drift

1. Khi dev và prod đều đã gỡ: tab **Actions**, workflow **Drift detection**, **Run workflow**, branch `main`, **Run workflow**. Mong đợi: 2 job `drift (dev)` và `drift (prod)` đều xanh; summary của mỗi job có dòng `skipped: dev has no state (state is empty), so there is nothing to compare. No plan, no issue.` (hoặc `prod`). Không có issue mới.
2. Deploy dev từ máy (**thay đổi AWS**, tính tiền theo giờ):

   ```powershell
   $env:AWS_PROFILE = "devop2"
   Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\envs\dev"
   terraform init -backend-config=backend.hcl
   terraform plan -out=tfplan
   terraform apply tfplan
   ```

   Mong đợi khi state dev rỗng: `Plan: 43 to add, 0 to change, 0 to destroy.` (số đo bằng mock, `docs/learning/task-14.md` bước 5), rồi `Apply complete! Resources: 43 added, 0 changed, 0 destroyed.`. Cách khác: đặt `DEV_AUTO_APPLY` là `true` rồi merge (Task 14).
3. Chạy tay **Drift detection** lần nữa trên `main`. Mong đợi: job `drift (dev)` xanh, summary `No drift: the resources match the code on main.`; job `drift (prod)` vẫn `skipped`. Nếu dev báo drift ngay dù bạn chưa sửa gì, đọc runbook mục "Handling drift (Task 15)", bước 3: thường là code trên `main` chưa deploy, hoặc có AMI Amazon Linux mới.

### Bước 2. Sửa một tag trên console, chạy lại, thấy issue

1. VPC console (Region `ap-southeast-1`), **Your VPCs**, chọn `devop2-dev-vpc`, tab **Tags**, **Manage tags**. Đổi giá trị của tag `Owner` thành `drift-test`, **Save**. Ghi giờ.
2. **Actions**, **Drift detection**, **Run workflow** trên `main`. Mong đợi:
   - job `drift (dev)` **xanh** (drift không làm job đỏ), summary có dòng `Plan:` và `Drift found. New issue: <URL>`;
   - job `drift (prod)` xanh, `skipped`;
   - tab **Issues** có issue `Drift detected: dev`. Mở phần **Plan of envs/dev (account ID masked)**: `module.network.aws_vpc.this` được cập nhật tại chỗ (`~`), dòng `"Owner" = "drift-test" -> "<owner trong terraform.tfvars>"`, và `Plan: 0 to add, 1 to change, 0 to destroy.`. Ghi lại dòng đó nằm dưới `tags_all`, dưới `tags`, hay cả hai (runbook ghi là cần kiểm chứng).
   - Ctrl+F tìm account ID của bạn trong issue: không thấy.
3. Chạy tay lần thứ hai. Mong đợi: issue đó có thêm một comment với plan mới, không có issue thứ hai.

### Bước 3. Tìm sự kiện trong CloudTrail

Console: **CloudTrail**, **Event history**, **Lookup attributes** = **Event name**, giá trị `CreateTags`. Hoặc lệnh chỉ đọc:

```powershell
aws cloudtrail lookup-events --region ap-southeast-1 --lookup-attributes AttributeKey=EventName,AttributeValue=CreateTags --max-items 5 --query "Events[].[EventTime,EventName,Username]" --output table
```

`--max-items` là tùy chọn có trong tài liệu AWS CLI của `lookup-events` (tra ngày 2026-12-22); bản trước của note này ghi `--max-results`, tên tham số của API, không có trong danh sách tùy chọn của lệnh CLI.

Mong đợi: một dòng `CreateTags` với user `devop2-admin` và giờ khớp với giờ bạn sửa tag. Mở sự kiện trên console để xem tài nguyên (`vpc-...`) và tag mới trong `requestParameters`. Ghi lại sự kiện xuất hiện sau bao lâu: tài liệu CloudTrail chưa cho con số chắc chắn, nên đây là chỗ kiểm chứng. Bản ghi sự kiện chứa account ID (`userIdentity`, `recipientAccountId`, ARN): che trước khi dán vào evidence.

### Bước 4. Deploy lại code để sửa drift, đóng issue

1. Trong `envs/dev` (**thay đổi AWS**):

   ```powershell
   terraform plan -out=tfplan
   terraform apply tfplan
   ```

   Mong đợi: `Plan: 0 to add, 1 to change, 0 to destroy.`, chỉ có tag của VPC; rồi `Apply complete! Resources: 0 added, 1 changed, 0 destroyed.`. Nếu plan có thay đổi khác, dừng lại đọc kỹ trước khi chạy.
2. Chạy tay **Drift detection**. Mong đợi: dev `No drift`. Issue vẫn mở, vì workflow không bao giờ đóng issue.
3. Đóng issue bằng tay, kèm comment trỏ tới run vừa rồi. Trên trang issue, hoặc:

   ```powershell
   gh issue close <số issue> --comment "Reverted from the laptop. Drift run <URL của run> reports No drift."
   ```

### Bước 5. Gỡ dev

Theo runbook, mục "End-of-session checklist" (**thay đổi AWS**):

```powershell
terraform destroy
```

Mong đợi: `Destroy complete! Resources: 43 destroyed.`. Lần chạy theo lịch kế tiếp (01:17 UTC) ghi `skipped` cho dev. Ghi URL của run đó vào evidence, kèm giờ bắt đầu thật của run; nếu hôm đó không có run theo lịch nào, ghi lại điều đó.

## Khái niệm chính

**Drift là gì.** Drift là khác biệt giữa trạng thái mong muốn (code Terraform trên `main`) và trạng thái thật (tài nguyên trên AWS). Nguyên nhân thường gặp: ai đó sửa trên console, một script hay dịch vụ khác đổi cài đặt, hoặc code đã merge mà chưa deploy. Drift nguy hiểm vì code không còn mô tả đúng hạ tầng: lần deploy sau có thể xóa mất một sửa đổi khẩn cấp mà không ai biết, hoặc lỗi vì gặp thứ không lường trước.

**Plan thường và `-refresh-only`.** Plan thường so cả hai chiều: đọc lại tài nguyên thật (refresh), rồi so với code và cho biết lần deploy sau sẽ đổi gì. `-refresh-only` chỉ báo những gì đã đổi bên ngoài Terraform so với state, không so với code. Workflow dùng plan thường vì câu hỏi cần trả lời là "nếu deploy bây giờ thì có gì thay đổi không?". Cái giá: issue cũng mở khi code trên `main` chưa được deploy (ví dụ `DEV_AUTO_APPLY` đang tắt lúc merge), hoặc khi có AMI mới. Runbook bước 3 dạy cách phân biệt: sửa tay thì CloudTrail có sự kiện của một người; code chưa deploy thì không.

**`-detailed-exitcode`.** Bình thường `terraform plan` trả 0 khi chạy được, dù có thay đổi hay không. Với `-detailed-exitcode`: 0 là không có thay đổi, 1 là lỗi, 2 là có thay đổi (tài liệu `terraform plan`). Nhờ đó script biết có drift mà không phải đọc chữ. Khó ở chỗ: GitHub chạy bash với `-e`, nên mã 2 làm script dừng ngay. Script tắt `-e` đúng quanh lệnh plan (`set +e`), lưu mã thoát, rồi bật lại (`set -e`).

**Vì sao bỏ qua state rỗng.** Cuối mỗi buổi bạn gỡ dev và prod để tiết kiệm tiền. Khi đó state rỗng, và plan nào cũng là "tạo toàn bộ môi trường": mỗi ngày sẽ có một issue báo nhầm. Job chạy `terraform state list` trước; không có resource nào (hoặc chưa có object state) thì ghi `skipped` và kết thúc xanh.

**Vì sao job xanh khi có drift.** Issue mới là cảnh báo. Nếu drift làm job đỏ, mỗi lần đổi một tag sẽ gửi email "workflow failed", và một lỗi thật của chính bước kiểm (ví dụ hết quyền, `AccessDenied`) trông y hệt một drift. Ở đây chỉ lỗi của chính bước kiểm, ví dụ plan trả mã 1, mới làm job đỏ, nên job đỏ luôn nghĩa là bước kiểm hỏng.

**`issues: write`.** Quyền mặc định của token trong workflow này chỉ là `contents: read`. Job thêm `id-token: write` (lấy OIDC token để vào AWS) và `issues: write` (tạo issue và comment). Token này chỉ sống trong thời gian chạy job. Secret duy nhất là ARN của role plan (`AWS_PLAN_ROLE_ARN`), vì ARN có account ID mà runner in input của bước ra log công khai (`docs/learning/task-13.md`).

**Lịch chạy của GitHub.** `cron: "17 1 * * *"` là 01:17 UTC mỗi ngày; GitHub chạy lịch theo UTC nếu không khai báo múi giờ. Phút 17 là có chủ đích: tài liệu GitHub ghi đầu mỗi giờ là lúc tải cao, khi đó run theo lịch có thể chạy trễ, và nếu tải đủ cao thì một số job đang xếp hàng bị bỏ (dropped); GitHub khuyên chọn một phút khác trong giờ (tài liệu "Events that trigger workflows", mục `schedule`, tra ngày 2026-12-22). Run bị bỏ không báo lỗi gì: nó chỉ không có trong danh sách run, và ngày đó không được kiểm. Thấy một ngày không có run theo lịch thì chạy tay. Lịch chạy trên commit mới nhất của default branch, nên `github.ref` là `refs/heads/main`, và OIDC token có `sub` là `<prefix>:ref:refs/heads/main`, đúng một trong hai `sub` mà role plan tin (ADR 0005). Với repo public, lịch bị tắt sau 60 ngày repo không có hoạt động; bật lại trên trang workflow.

**Ai nhận thông báo.** Thông báo của workflow chạy theo lịch gửi cho người tạo workflow; nếu người khác sửa cú pháp cron thì gửi cho người đó; nếu workflow bị tắt rồi bật lại thì gửi cho người bật lại (tài liệu "Notifications for workflow runs", tra ngày 2026-12-22). Repo này chỉ có bạn, nên người nhận luôn là bạn. Nhưng run có drift vẫn xanh, nên drift không gửi email báo lỗi nào; chỉ khi bước kiểm hỏng (run đỏ) mới có. Cảnh báo drift là issue mới, và issue chỉ tới bạn qua cài đặt **Watch** của repo và cài đặt thông báo của GitHub: kiểm một lần để issue mới gửi thông báo web hoặc email.

**CloudTrail Event history.** CloudTrail ghi mọi lời gọi API quản lý (tạo, sửa, xóa tài nguyên), kể cả từ console. Event history giữ 90 ngày, theo từng Region, miễn phí, không cần tạo trail. Mỗi lần tìm chỉ lọc được một thuộc tính (tên sự kiện, tên tài nguyên, user...).

**Giới hạn của drift detection.**

- Chỉ thấy tài nguyên có trong state. Tài nguyên tạo tay trên console không phải drift với Terraform. Ví dụ: thêm một rule vào security group trên console tạo ra một rule mới, không resource nào trong state giữ nó, nên plan không thấy (Task 5).
- Thuộc tính mà code không đặt có thể đổi mà không thành drift. Ví dụ: ASG không đặt `desired_capacity`, nên scaling đổi số máy mà plan không báo, đúng như mong muốn.
- Một lần mỗi ngày: sửa rồi trả lại trong cùng ngày thì không có issue (CloudTrail vẫn ghi).
- `bootstrap/` không được kiểm, vì CI không bao giờ đọc state của nó (ADR 0005).
- Muốn thấy cả tài nguyên ngoài Terraform thì cần dịch vụ khác, ví dụ AWS Config (tính phí), ngoài phạm vi dự án.

## Giải thích code

Điều kiện của job: chỉ chạy trên `main`, và chỉ khi variable `TF_STATE_BUCKET` đã có. Chưa có thì job bị bỏ qua thay vì đỏ. ARN của role là secret, mà `if` của job không đọc được secret, nên variable là công tắc.

```yaml
if: >-
  github.ref == 'refs/heads/main' &&
  vars.TF_STATE_BUCKET != ''
```

Bước plan giữ mã thoát:

```bash
stop_token="$(openssl rand -hex 16)"
echo "::stop-commands::${stop_token}"
set +e
terraform plan -detailed-exitcode -no-color -input=false -lock=false | tee plan.txt
exit_code="${PIPESTATUS[0]}"
set -e
echo "::${stop_token}::"

case "${exit_code}" in
  0) ... "No drift" ... ;;
  2) echo "drift=true" >> "${GITHUB_OUTPUT}" ;;
  *) echo "::error::..."; exit "${exit_code}" ;;
esac
```

- `| tee plan.txt` vừa in plan ra log (account ID đã được `::add-mask::` che), vừa ghi ra file cho bước sau.
- `PIPESTATUS[0]` là mã thoát của lệnh đầu tiên trong ống, tức `terraform`, không phải `tee`. Dòng này phải nằm ngay sau lệnh plan, vì lệnh nào chạy sau cũng ghi đè `PIPESTATUS`.
- `-lock=false`: plan drift không lưu file plan và không ghi gì, nên không cần khóa state. Nhờ vậy run drift bị hủy hay quá giờ không để lại khóa chặn lần deploy sau, và một deployment đang chạy cũng không làm drift lỗi vì khóa. Cái giá: plan chạy đúng lúc `deploy-dev` hay `deploy-prod` đang chạy có thể hiện những thay đổi mà deployment đó đang làm, và mở issue cho chúng. Khi đó so giờ của run drift với các run CD, chạy lại drift sau khi deployment xong; báo `No drift` thì đóng issue kèm link cả hai run (runbook, mục "Handling drift (Task 15)", bước 3).
- `::stop-commands::` và token ngẫu nhiên tắt workflow command trong lúc plan in giá trị đọc từ AWS; dòng `echo "::${stop_token}::"` bật lại trước `case`, để `::error::` vẫn hoạt động (giải thích ở `docs/learning/task-13.md`, mục "Tắt workflow command khi in plan").
- `drift=true` là output của bước; bước issue chỉ chạy khi `steps.plan.outputs.drift == 'true'`.

Bước issue:

```bash
sed -E 's/[0-9]{4}-?[0-9]{4}-?[0-9]{4}/************/g' plan.txt > plan-masked.txt
...
issue_number="$(gh issue list --state open --limit 1000 \
  --json number,title --jq "map(select(.title == \"${issue_title}\")) | .[0].number // empty")"
if [ -n "${issue_number}" ]; then
  gh issue comment "${issue_number}" --body-file issue-body.md
else
  gh issue create --title "${issue_title}" --body-file issue-body.md
fi
```

(Trong file, lệnh `gh issue list` nằm trên một dòng; ở đây ngắt dòng cho dễ đọc.)

- `sed` che account ID giống hệt `ci.yml`: 12 chữ số liền, hoặc dạng `1234-5678-9012` của console. Sau dòng này, script chỉ đọc `plan-masked.txt`.
- `gh issue list` đọc thẳng danh sách issue đang mở (tối đa 1000), không dùng tìm kiếm (`--search`). Chỉ mục tìm kiếm của GitHub có thể cập nhật chậm hơn lúc issue được tạo, nên nếu tìm kiếm, lần chạy thứ hai ngay sau lần đầu có thể mở issue trùng. `--jq` chỉ giữ issue có tiêu đề đúng bằng `Drift detected: dev`, nên `Drift detected: dev (old)` không khớp. `.[0].number // empty` trả rỗng khi không có issue nào.
- Trước đó script kiểm `ENVIRONMENT` chỉ là `dev` hoặc `prod`, vì giá trị này nằm trong chuỗi jq.
- Thân issue: link tới run (`${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}`), giờ UTC, dòng `Plan:`, plan trong khối `<details>` (gập lại), và hướng dẫn trỏ tới runbook. Plan bị cắt sau 60000 byte: GitHub từ chối thân issue hay comment dài quá 65536 ký tự (thông báo lỗi của API: "Body is too long (maximum is 65536 characters)"; tài liệu REST không ghi con số này).
- `GH_TOKEN: ${{ github.token }}` và `GH_REPO: ${{ github.repository }}` đi qua `env`, không nằm trong script. GitHub CLI có sẵn trên runner (GitHub CLI 2.107.0 trong danh sách phần mềm của image Ubuntu 26.04, repo `actions/runner-images`, tra ngày 2026-12-22).

Mọi action pin theo commit giống `ci.yml` và `cd.yml`; task này không thêm action mới:

| Action | Commit | Version |
|---|---|---|
| `actions/checkout` | `3d3c42e5aac5ba805825da76410c181273ba90b1` | `v7.0.1` |
| `hashicorp/setup-terraform` | `dfe3c3f87815947d99a8997f908cb6525fc44e9e` | `v4.0.1` |
| `aws-actions/configure-aws-credentials` | `789683517d297d8e6dae7a179e3ab5483a61a739` | `v6.3.3` |

**Thử phá** (rồi trả lại như cũ):

| Sửa tạm | Kết quả |
|---|---|
| `bootstrap/tests/ci_apply.tftest.hcl` viết trước, `bootstrap/main.tf` chưa có `aws-portal:ModifyBilling` | `Failure! 88 passed, 1 failed.`, run `protect_bootstrap_denies_the_account_level_settings` |
| `drift.yml` chưa có (test viết trước) | 17 trong 18 test fail (`ENOENT`); test còn lại là test của các hàm đọc file |
| Bỏ `-detailed-exitcode` | 1 test fail: "the plan uses -detailed-exitcode ..." (`terraform plan needs -detailed-exitcode`) |
| Thân issue đọc `plan.txt` thay cho `plan-masked.txt` | 2 test fail: "the issue text is built from the plan with the account ID masked ..." và "the issue body has the run link ..." |
| Thêm `gh issue close 1` vào nhánh mã 0, và dời `set +e` xuống sau lệnh plan | 7 test fail, trong đó "no step closes, reopens or edits an issue ..." (`drift.yml:150`) và "the plan uses -detailed-exitcode ..." (`set +e` không nằm ngay trước plan) |
| `cron: "0 2 * * *"` | 1 test fail: "the only triggers are a daily schedule at 01:00 UTC ..." (ở Task 16 test này đổi thành "... at 01:17 UTC ...") |
| Task 16: test sửa trước thành `17 1 * * *`, `drift.yml` còn `0 1 * * *` | 1 test fail: "the only triggers are a daily schedule at 01:17 UTC ..."; pass sau khi sửa `drift.yml` |

**Checkov.** Quét GitHub Actions ở gốc repo (`checkov -d .github --framework github_actions --compact --quiet`): 236 passed, 0 failed, 0 skipped (trước task này 196, 0, 0). Không skip mới. Quét riêng file (`checkov -f .github/workflows/drift.yml --framework github_actions`) in 276 passed, 0 failed; con số lớn hơn lần quét cả thư mục chưa giải thích được. Bước quét này không nằm trong `scripts/check.ps1`.

**Chi phí.** Một lần chạy drift chỉ đọc API và state, không tạo tài nguyên; phí request S3 rất nhỏ (cần kiểm chứng trên trang giá S3). Event history của CloudTrail: miễn phí (tài liệu CloudTrail, tra ngày 2026-12-22). Runner chuẩn của GitHub cho repo public: miễn phí (cần kiểm chứng trên trang billing của GitHub Actions). Chi phí thật là dev chạy trong lúc diễn tập: khoảng 0,128 USD/giờ (`docs/cost-estimate.md`, tra ngày 2026-12-17). Gỡ dev ngay sau bước 5.

## Câu hỏi phỏng vấn

1. **Làm sao phát hiện thay đổi tay trên hạ tầng do Terraform quản lý?**
   Gợi ý: chạy `terraform plan -detailed-exitcode` theo lịch trong CI, bằng role chỉ đọc qua OIDC; mã 2 nghĩa là có khác biệt, mở hoặc cập nhật một issue; tìm người sửa bằng CloudTrail. Nêu giới hạn: chỉ thấy tài nguyên có trong state; tài nguyên tạo ngoài Terraform cần AWS Config hoặc công cụ khác.

2. **Plan thường hay `-refresh-only` cho drift detection?**
   Gợi ý: `-refresh-only` chỉ báo thay đổi bên ngoài Terraform; plan thường còn báo code chưa deploy. Chọn plan thường khi câu hỏi là "lần deploy sau sẽ đổi gì", và dạy người trực cách phân biệt hai nguyên nhân (CloudTrail có sự kiện của người hay không).

3. **Vì sao workflow không tự sửa drift (tự apply) và không tự đóng issue?**
   Gợi ý: sửa tay có thể là sửa khẩn cấp đúng (ví dụ chặn một IP đang tấn công); tự apply sẽ xóa nó. Người phải quyết: trả lại theo code (revert) hay đưa thay đổi vào code (adopt). Đóng issue là khẳng định đã hiểu nguyên nhân, việc mà máy không làm thay được. Thêm nữa, role của drift chỉ đọc, nên dù muốn cũng không apply được.

4. **Job có drift nên xanh hay đỏ?**
   Gợi ý: xanh, vì issue là cảnh báo; đỏ chỉ dành cho lỗi của chính bước kiểm. Nếu không, lỗi thật bị lẫn trong các báo drift và mọi người quen bỏ qua job đỏ.

## Bài tự làm

1. Thêm tay một rule inbound vào security group `devop2-dev-app` trên console: TCP cổng 9999, nguồn là CIDR của VPC dev `10.10.0.0/16` (không mở ra Internet). Rồi chạy drift. Có issue không? Vì sao? Tìm sự kiện `AuthorizeSecurityGroupIngress` trong CloudTrail, rồi xóa rule đó bằng tay.
2. Merge một thay đổi nhỏ của `app/` khi `DEV_AUTO_APPLY` là `false` và dev đang chạy. Chạy drift. Issue có gì? Làm sao biết đây không phải sửa tay?
3. Đọc bước "Open or update the drift issue" trong `drift.yml`. Nếu có 2 issue cùng mở với đúng tiêu đề `Drift detected: dev` (ví dụ bạn tạo tay một issue), comment sẽ vào issue nào? Gợi ý: xem `.[0]` và thứ tự mặc định của `gh issue list`.

## Báo lại cho agent

- Dòng `Plan:` và `Apply complete!` khi deploy và khi revert dev.
- URL của run "skipped" đầu tiên, của run tạo issue và của run báo "No drift"; URL của issue.
- Dòng tag `Owner` trong plan nằm dưới `tags_all`, `tags` hay cả hai.
- Lần chạy thứ hai có thêm comment vào đúng issue không, hay tạo issue mới.
- Sự kiện `CreateTags` xuất hiện trong Event history sau bao lâu, và cột `Username`.
- Có lỗi nào trong log của job không (ví dụ `AccessDenied`, lỗi ở bước **Configure AWS credentials**, lỗi của `gh`).
