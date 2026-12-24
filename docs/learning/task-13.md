# Task 13: CI cho pull request với OIDC

## Mục tiêu

Sau task này:

- `bootstrap/` có một **OIDC provider** cho GitHub Actions (`https://token.actions.githubusercontent.com`, audience `sts.amazonaws.com`) và role **`devop2-ci-plan`** chỉ đọc.
- Trust policy của role chỉ nhận đúng 2 `sub`, viết bằng `StringEquals`, không wildcard:
  - `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:pull_request`;
  - `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:ref:refs/heads/main`.
- Role có `ReadOnlyAccess` và một inline policy cho state: đọc state của dev và prod, đọc, ghi, xóa object `.tflock`. Role không ghi được state.
- `.github/workflows/ci.yml` có job mới **`plan`**, chạy sau `checks`, cho dev và prod. Job lấy credential tạm bằng OIDC token, không có access key nào trong GitHub. Plan được ghi vào **job summary**, account ID đã che.
- ADR 0005 ghi lý do chọn OIDC và các phương án đã cân nhắc.

Task này giải quyết vấn đề 8 trong `README.md` (thay đổi không được review): mọi PR đều có check tự động và plan để người duyệt đọc. Nó cũng xử lý vấn đề 4 (dùng chung access key) cho CI.

## Agent đã tạo những file nào

| File | Dùng để |
|---|---|
| `bootstrap/main.tf` | Mục "CI with GitHub Actions OIDC (Task 13)": `aws_iam_openid_connect_provider.github`, `aws_iam_role.ci_plan`, `aws_iam_role_policy_attachment.ci_plan_read_only`, `aws_iam_role_policy.ci_plan_state`, hai resource exclusive |
| `bootstrap/variables.tf` | Biến `github_oidc_subject_prefix` có validation |
| `bootstrap/terraform.tfvars` | Giá trị của prefix, kèm nguồn của 2 ID |
| `bootstrap/outputs.tf` | `github_oidc_provider_arn`, `ci_plan_role_arn` (đánh dấu sensitive vì có account ID) |
| `bootstrap/tests/ci_oidc.tftest.hcl` | 12 run: provider, trust policy, quyền của role, 2 prefix hợp lệ, 7 prefix sai |
| `bootstrap/tests/artifacts.tftest.hcl`, `bootstrap.tftest.hcl`, `budget_amount_edge_cases.tftest.hcl` | Thêm mock `aws_partition`, vì provider kiểm dạng ARN của `ReadOnlyAccess` |
| `.github/workflows/ci.yml` | Job `plan` |
| `docs/adr/0005-github-oidc-for-ci.md` | Quyết định OIDC |
| `docs/runbook.md` | Mục mới "CI plans for pull requests (Task 13)": đặt repository variable, xử lý lỗi |

Sửa từ QA Task 12 (commit ghi `task 12`):

| File | Sửa |
|---|---|
| `modules/monitoring/main.tf`, `tests/evaluation_window.tftest.hcl` | Precondition: period nhân evaluation periods tối đa 86.400 giây khi period dưới 3.600 giây, tối đa 604.800 giây trong mọi trường hợp (R12-03); 9 run test |
| `modules/monitoring/README.md`, `docs/learning/task-12.md`, `docs/runbook.md` | Email OK sau mỗi lần deploy (R12-02); diễn tập tạm dừng `ReplaceUnhealthy` (R12-01); câu chữ về metric 5XX (R12-05) và bỏ chỗ nhắc lời giao việc (R12-08) |

Kết quả test trên máy: `bootstrap` ra `Success! 50 passed, 0 failed.` (38 trước task này + 12); `modules/monitoring` ra `Success! 39 passed, 0 failed.` (30 + 9).

Cập nhật ở Task 16 (rà soát cuối các workflow): ARN của role chuyển từ repository variable sang repository **secret** `AWS_PLAN_ROLE_ARN`, chỉ còn variable `TF_STATE_BUCKET` làm công tắc của job; plan của PR chạy với `-lock=false`; bước plan tắt workflow command trong lúc `terraform` in ra log. Lý do ở mục "Khái niệm chính" bên dưới; test ở `app/test/workflow-hardening.test.js`.

## Bạn cần làm

Điều kiện trước: đăng nhập AWS (`aws login --profile devop2`); làm trên branch `task-13-ci-oidc`, để số trong note này khớp với code; bootstrap đã deploy tới Task 12 và đã chuyển state lên S3 (có `bootstrap/backend.hcl`); ruleset của `main` đã bắt buộc check `checks` (Task 2).

### Bước 1. Plan và apply

```powershell
$env:AWS_PROFILE = "devop2"
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform\bootstrap"
$env:TF_VAR_budget_email = "<email của bạn>"
$env:TF_VAR_alert_email = "<email của bạn>"
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
```

| State của bootstrap | Dòng `Plan:` mong đợi |
|---|---|
| Đã deploy tới Task 12 (21 resource) | `Plan: 6 to add, 0 to change, 0 to destroy.` |
| Rỗng | `Plan: 27 to add, 0 to change, 0 to destroy.` |

Agent đo số 27 bằng mock provider: một file test nháp trong `bootstrap/build/` có 1 run `command = plan`, chạy bằng `terraform test -verbose -test-directory=build` rồi đọc dòng `Plan:`. Số 6 là suy ra (27 trừ 21 của Task 12): OIDC provider, role, policy attachment, inline policy và 2 resource exclusive. Nếu ở Task 12 bạn đã bật cost allocation tag bằng `-var="activate_cost_allocation_tags=true"`, thêm đúng `-var` đó vào lệnh plan, nếu không plan sẽ gỡ 2 tag (dòng `Plan:` khi đó có `2 to destroy`).

Kiểm trong plan:

- `aws_iam_openid_connect_provider.github`: `url = "https://token.actions.githubusercontent.com"`, `client_id_list = ["sts.amazonaws.com"]`.
- `aws_iam_role.ci_plan`: `name = "devop2-ci-plan"`, `max_session_duration = 3600`. `assume_role_policy` hiện `(known after apply)`, vì nó chứa ARN của OIDC provider, mà ARN đó chỉ có sau khi provider được tạo. Trust policy được kiểm sau khi deploy, bằng lệnh `aws iam get-role` bên dưới.
- `aws_iam_role_policy.ci_plan_state`: `name = "terraform-state-lock"`, 3 statement, resource là bucket state và các key `dev/...`, `prod/...` (khi state trống, cả policy hiện `(known after apply)` vì tên bucket chưa có).
- Output `ci_plan_role_arn` và `github_oidc_provider_arn` hiện `(sensitive value)`.

Nếu plan có in account ID (trong một ARN), che nó trước khi dán vào evidence.

```powershell
terraform apply tfplan
```

Mong đợi: `Apply complete! Resources: 6 added, 0 changed, 0 destroyed.` (hoặc 27 nếu state rỗng).

Kiểm trên AWS (các lệnh chỉ đọc):

```powershell
aws iam get-role --role-name devop2-ci-plan --query "Role.AssumeRolePolicyDocument.Statement[].Condition" --output json
aws iam list-attached-role-policies --role-name devop2-ci-plan --query "AttachedPolicies[].PolicyName" --output text
aws iam list-role-policies --role-name devop2-ci-plan --query "PolicyNames" --output text
```

Mong đợi: lệnh đầu in một khối `StringEquals` có `aud` là `sts.amazonaws.com` và đúng 2 `sub`; lệnh hai in `ReadOnlyAccess`; lệnh ba in `terraform-state-lock`.

Kiểm role không ghi được state, chỉ ghi được lock (lệnh chỉ đọc, `simulate-principal-policy` chỉ tính toán, không gọi S3):

```powershell
$role = terraform output -raw ci_plan_role_arn
$bucket = terraform output -raw state_bucket_name
aws iam simulate-principal-policy --policy-source-arn $role --action-names s3:PutObject --resource-arns "arn:aws:s3:::$bucket/dev/terraform.tfstate" "arn:aws:s3:::$bucket/dev/terraform.tfstate.tflock" --query "EvaluationResults[].[EvalResourceName,EvalDecision]" --output table
```

Mong đợi: dòng của `dev/terraform.tfstate` là `implicitDeny`, dòng của `.tflock` là `allowed`. `$role` chứa account ID: đừng dán nó.

### Bước 2. Lưu repository secret và repository variable trên GitHub

GitHub, repo, **Settings**, **Secrets and variables**, **Actions**. Tạo secret trước, variable sau: variable là công tắc bật job `plan`, nên nếu có variable mà chưa có secret thì job chạy và lỗi ở bước **Configure AWS credentials**.

1. Mở tab **Secrets**, **New repository secret**:

   | Tên | Giá trị |
   |---|---|
   | `AWS_PLAN_ROLE_ARN` | Kết quả của `terraform output -raw ci_plan_role_arn` trong `bootstrap/` |

2. Mở tab **Variables**, **New repository variable**:

   | Tên | Giá trị |
   |---|---|
   | `TF_STATE_BUCKET` | Kết quả của `terraform output -raw state_bucket_name` trong `bootstrap/` |

Chép thẳng từ terminal vào ô của GitHub, không lưu vào file nào. ARN của role không phải mật khẩu, nhưng nó chứa account ID, và trước khi một action chạy, runner in các input của bước (`with:`) ở đầu log. Log của repo public thì ai cũng đọc được, và action `configure-aws-credentials` chỉ đăng ký che account ID sau khi đã lấy credential, tức là sau dòng đó. GitHub che giá trị của secret trong log, còn variable thì in nguyên văn (tài liệu GitHub "Variables": "variables render unmasked in your build outputs", tra ngày 2026-12-24). Vì vậy ARN là **secret**. Tên bucket không chứa account ID nên vẫn là **variable**. Chụp ảnh tab Variables và tab Secrets cho evidence; tab Secrets chỉ hiện tên, không bao giờ hiện giá trị.

### Bước 3. Mở PR và xem job summary

Push branch theo thứ tự task (`docs/team.md` mục 4), rồi mở PR của Task 13 vào `main`, có `Closes #<số issue của Task 13>`.

- Nếu bạn mở PR trước khi tạo secret và variable: `checks` xanh, `plan` hiện là **Skipped**. Ghi lại cho evidence, tạo secret rồi variable, rồi chạy lại workflow (**Re-run all jobs**) hoặc push một commit.
- Sau khi có secret và variable: có 2 job `plan (dev)` và `plan (prod)`, cả hai xanh.
- Mở từng job, phần **Summary**: tiêu đề `Terraform plan: dev` (hoặc `prod`), dòng `Plan:`, và khối **Full plan of envs/dev** bấm để mở. Khi state của dev và prod rỗng (đã gỡ cuối buổi), dòng `Plan:` là `Plan: 43 to add, 0 to change, 0 to destroy.` cho dev và `Plan: 45 to add, 0 to change, 0 to destroy.` cho prod (đo bằng mock ở Task 12; Task 13 không đổi gì trong `envs/`).
- Tìm account ID của bạn (Ctrl+F) trong summary và trong log của job: không thấy. Trong evidence chỉ ghi "not found", không ghi số.
- Đầu log của bước **Configure AWS credentials** in các input của action: dòng `role-to-assume` hiện `***`, vì ARN là secret.

Nếu job lỗi, xem runbook mục "CI plans for pull requests (Task 13)".

### Bước 4. Demo: PR có lỗi `terraform fmt` không merge được

```powershell
Set-Location "C:\Users\a\Downloads\New folder\devop2-aws-terraform"
git switch -c demo-fmt-error
```

Mở một file `.tf`, ví dụ `modules/network/outputs.tf`, thêm vài dấu cách trước một dòng `value = ...`, lưu lại.

```powershell
git commit -am "test: badly formatted file for the ruleset demo"
git push -u origin demo-fmt-error
```

Mở PR từ `demo-fmt-error` vào `main`. Mong đợi:

- `checks` đỏ ở bước `terraform fmt -check -recursive` (log có `-diff` chỉ đúng dòng bạn sửa).
- `plan` bị bỏ qua, vì nó chạy sau `checks` (`needs: checks`).
- Ô merge báo không merge được vì required check `checks` chưa đạt. Chụp ảnh.

Đóng PR, không merge, xóa branch trên GitHub (nút **Delete branch**), rồi trên máy:

```powershell
git switch task-13-ci-oidc
git branch -D demo-fmt-error
```

Trong ruleset của `main`, required check chỉ có `checks`. Đừng thêm `plan`. Tài liệu GitHub ghi: job bị `if` bỏ qua báo trạng thái "Success" và không chặn merge, kể cả khi nó là required check ([Using conditions to control job execution](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-jobs-with-conditions), tra ngày 2026-12-24). Vậy khi `plan` bị bỏ qua (chưa có variable, PR từ fork, PR của Dependabot, `checks` đỏ), một required `plan` không bảo vệ được gì; còn khi nó chạy, mọi lần merge, kể cả PR chỉ sửa tài liệu, sẽ phụ thuộc vào việc AWS và role plan có hoạt động hay không.

### Bước 5. Kiểm token bị từ chối

Không có cách chạy thật một token "sai" trong task này: muốn có token từ branch khác thì phải thêm trigger mới (ví dụ `workflow_dispatch`), mà task này không thêm trigger. Bằng chứng là test `terraform test` và việc đọc trust policy. Mở IAM console, role `devop2-ci-plan`, tab **Trust relationships**, chụp ảnh (che account ID trong ARN của provider), rồi đối chiếu bảng sau:

| Token đến từ | `sub` của token | Kết quả |
|---|---|---|
| PR vào `main` của repo này | `<prefix>:pull_request` | Nhận |
| Job trên `main`, không dùng environment (Task 14, 15) | `<prefix>:ref:refs/heads/main` | Nhận |
| Push lên branch khác, ví dụ `feature-x` | `<prefix>:ref:refs/heads/feature-x` | Từ chối: không có trong danh sách |
| Tag `v1.0` | `<prefix>:ref:refs/tags/v1.0` | Từ chối |
| Job có `environment: prod` | `<prefix>:environment:prod` | Từ chối (dành cho role apply ở Task 14) |
| Repo khác, kể cả của bạn | `repo:Chibao78-code@193848033/<repo khác>@<ID khác>:...` | Từ chối: repository ID khác |
| Repo tạo lại cùng tên sau khi xóa | Cùng tên nhưng repository ID mới | Từ chối |
| Token có audience khác `sts.amazonaws.com` | | Từ chối: điều kiện `aud` |
| PR từ fork | GitHub không cấp OIDC token cho run từ fork, vì run đó không có quyền ghi (`id-token: write`) | Job bị bỏ qua |

### Bước 6. Xem trong CloudTrail lần role được assume

ADR 0005 ghi CloudTrail lưu mỗi lần gọi `AssumeRoleWithWebIdentity`, nhưng trường nào chứa claim của token thì cần kiểm chứng ở sự kiện đầu tiên. Bước này kiểm điều đó. Làm sau khi 2 job `plan` đầu tiên xanh (bước 3). Mọi lệnh ở đây chỉ đọc.

1. Trên trang run của PR, ghi giờ bắt đầu của job `plan (dev)` và `plan (prod)`, kèm múi giờ. Mỗi job gọi `AssumeRoleWithWebIdentity` một lần, nên một run có 2 sự kiện.
2. Console: **CloudTrail**, **Event history**, Region `ap-southeast-1` (Region của bước **Configure AWS credentials**; sự kiện có hiện ở Region này không: cần kiểm chứng), **Lookup attributes** = **Event name**, giá trị `AssumeRoleWithWebIdentity`, khoảng thời gian quanh giờ của run. Event history giữ sự kiện quản lý 90 ngày, không cần trail, miễn phí. Hoặc lệnh chỉ đọc:

   ```powershell
   aws cloudtrail lookup-events --region ap-southeast-1 --lookup-attributes AttributeKey=EventName,AttributeValue=AssumeRoleWithWebIdentity --max-items 10 --query "Events[].[EventTime,EventName,Username]" --output table
   ```

   Tùy chọn của lệnh theo tài liệu AWS CLI của `lookup-events` (tra ngày 2026-12-22). Mong đợi: 2 dòng có giờ khớp với giờ của 2 job.
3. Mở từng sự kiện trên console, xem bản ghi (event record), rồi điền bảng trong `docs/evidence/task-13.md`, mục "CloudTrail: the role assumption of a plan run":
   - `eventTime`, và job nào (`plan (dev)` hay `plan (prod)`) gọi;
   - tên role trong `requestParameters.roleArn` (chỉ ghi tên, mong đợi `devop2-ci-plan`) và `requestParameters.roleSessionName`;
   - **`sub` của token**: ví dụ `AssumeRoleWithWebIdentity` trong IAM User Guide, mục "Logging IAM and AWS STS API calls with AWS CloudTrail", đặt nó ở `responseElements.subjectFromWebIdentityToken`, có thể cả ở `userIdentity.userName`. Sự kiện của GitHub có đúng các trường đó không thì cần kiểm chứng: ghi tên trường bạn thật sự thấy. Mong đợi giá trị `repo:Chibao78-code@193848033/devop2-aws-terraform@1500449476:pull_request`;
   - audience (`responseElements.audience`, mong đợi `sts.amazonaws.com`), host của OIDC provider và `additionalEventData.identityProviderConnectionVerificationMethod`.
4. Trước khi dán bất cứ gì từ sự kiện: che account ID 12 chữ số ở mọi chỗ (`recipientAccountId`, `resources`, mọi ARN, `principalId`), và cắt bỏ cả khối `credentials` trong `responseElements` (access key ID và session token). Credential này hết hạn sau tối đa 1 giờ, nhưng đừng bao giờ dán nó.

## Khái niệm chính

**OIDC token là gì.** OpenID Connect là chuẩn để một bên (identity provider) chứng nhận "đây là ai" bằng một token có chữ ký (JWT). Mỗi job GitHub Actions có quyền `id-token: write` xin được một token như vậy, ký bởi `https://token.actions.githubusercontent.com`. Trong token có các **claim**: repo nào, branch nào, sự kiện gì, environment nào. Token sống vài phút và chỉ dùng cho job đó.

**AWS dùng token thế nào.** Trong IAM, bạn khai báo GitHub là một **OIDC provider** (resource `aws_iam_openid_connect_provider`). Action `configure-aws-credentials` gửi token tới AWS STS bằng API `AssumeRoleWithWebIdentity`. STS kiểm chữ ký với provider, rồi đọc **trust policy** của role: token khớp điều kiện thì STS trả credential tạm (mặc định 1 giờ). Không có access key nào được tạo hay lưu.

**`aud` và `sub`.** `aud` (audience) nói token được làm ra cho ai; action AWS xin `sts.amazonaws.com`, nên trust policy đòi đúng giá trị đó. `sub` (subject) nói token đến từ đâu: `repo:<owner>/<repo>:pull_request` cho PR, `...:ref:refs/heads/main` cho job trên `main`, `...:environment:prod` cho job trong environment `prod`. `sub` là chỗ quyết định repo nào, branch nào được dùng role.

**Vì sao `sub` phải chính xác, không wildcard.** Với `StringLike` và `repo:Chibao78-code/*`, mọi repo của bạn, mọi branch, mọi environment đều lấy được role. Một repo thử nghiệm bị lộ là đủ để đọc toàn bộ tài khoản AWS. `StringEquals` với danh sách 2 giá trị nghĩa là token phải khớp **từng ký tự** với một trong hai. Muốn cho một workflow mới dùng role thì phải thêm `sub` có chủ đích và qua review.

**Định dạng `sub` bất biến.** Repo tạo sau 2026-07-15 dùng `repo:<owner>@<owner ID>/<repo>@<repo ID>:...`. Trước đó `sub` chỉ có tên. Nếu bạn xóa repo rồi người khác tạo repo trùng tên, token của họ có cùng `sub` cũ với bạn. ID thì không bao giờ được cấp lại, nên định dạng mới chặn được trường hợp này. Vì vậy biến `github_oidc_subject_prefix` phải có cả 2 ID; validation từ chối dạng cũ không có ID.

**`id-token: write`.** Mặc định job không xin được OIDC token. Quyền này chỉ cho phép xin token, không cho ghi gì vào repo. Workflow đặt `contents: read` cho cả file, và chỉ job `plan` có thêm `id-token: write`, nên job `checks` không bao giờ có token AWS. Khi một job khai báo `permissions`, khối đó thay hẳn khối của workflow, nên phải ghi lại `contents: read`.

**Plan tới job summary thế nào.** Bước `terraform plan` ghi plan dạng chữ vào log và vào `plan.txt` (lệnh `tee`). Bước cuối thay mọi dãy 12 chữ số bằng `************`, lấy dòng `Plan:`, rồi ghi Markdown vào file mà biến `$GITHUB_STEP_SUMMARY` trỏ tới. GitHub hiện file đó ở trang **Summary** của run. Mỗi bước được ghi tối đa 1 MiB, nên plan dài hơn 900.000 byte bị cắt và có dòng ghi chú. Không có file plan nhị phân nào được lưu hay upload.

**Vì sao che account ID.** Account ID không phải mật khẩu, nhưng repo này public: log và summary của Actions ai cũng xem được. Biết account ID, người khác dễ đoán ARN, dò tên role, hay gửi email lừa đảo nhắm vào tài khoản. Job che theo hai lớp: `::add-mask::` (và `mask-aws-account-id: true` của action) làm GitHub thay số đó bằng `***` trong log; bước summary tự thay mọi dãy 12 chữ số, để không phụ thuộc vào việc GitHub có che summary hay không.

**Vì sao `plan` không là required check.** Theo tài liệu GitHub, job bị `if` bỏ qua (Skipped) báo trạng thái "Success" và không chặn merge, kể cả khi là required check ([Using conditions to control job execution](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-jobs-with-conditions), tra ngày 2026-12-24). `plan` bị bỏ qua khi chưa có variable, với PR từ fork, PR của Dependabot và khi `checks` đỏ; lúc đó bắt buộc nó cũng không bảo vệ gì. Khi `plan` chạy, bắt buộc nó lại làm mọi lần merge phụ thuộc vào AWS (một khóa state kẹt, AWS lỗi, `AccessDenied` sẽ chặn cả PR chỉ sửa tài liệu). Chỉ `checks` là bắt buộc; `plan` là thông tin cho người duyệt.

**Vì sao ARN của role là secret, không phải variable.** ARN không phải mật khẩu, nhưng có account ID. Trước khi một action chạy, runner in các input đã tính của bước (`with:`) ở đầu log. Variable được in nguyên văn, secret được che thành `***` (tài liệu GitHub "Variables"). Action `configure-aws-credentials` chỉ che account ID sau khi đã lấy credential, tức là sau dòng đó. Vì vậy cả 3 ARN (role plan và 2 role deploy của Task 14) là secret. Cái giá: `if` của job không đọc được secret (tài liệu GitHub "Contexts reference", mục "Context availability": `jobs.<job_id>.if` chỉ có `github`, `needs`, `vars`, `inputs`), nên công tắc của job là variable `TF_STATE_BUCKET`. Có variable mà thiếu secret thì job không bị bỏ qua, mà lỗi ở bước **Configure AWS credentials**.

**`-lock=false` cho plan của PR.** Workflow có `cancel-in-progress: true`: push mới vào PR hủy plan đang chạy. Khi hủy, runner gửi `SIGINT` cho tiến trình đầu của bước là `bash`, không phải `terraform`; sau 7,5 giây gửi `SIGTERM`, rồi 2,5 giây sau giết cả cây tiến trình (tài liệu GitHub "Workflow cancellation reference", tra ngày 2026-12-24). Terraform không kịp trả khóa, và object `.tflock` nằm lại trong bucket, chặn mọi lần plan và deploy sau. Plan của PR không lưu file plan và không ghi gì, nên không cần khóa: chạy với `-lock=false` thì hủy lúc nào cũng không để lại gì. Cái giá: nếu plan chạy đúng lúc một deployment của cùng môi trường đang ghi state, plan có thể hiện những thay đổi mà deployment đó đang làm; chạy lại job sau khi deployment xong. `plan-prod` của Task 14 vẫn giữ khóa, vì file plan của nó được deploy.

**Tắt workflow command khi in plan.** Plan in giá trị đọc từ AWS. Runner coi một dòng bắt đầu bằng `::` (sau khi bỏ khoảng trắng đầu dòng) là workflow command, và một giá trị nhiều dòng trong plan được in thành nhiều dòng. Vì vậy bước plan tắt command bằng `::stop-commands::<token ngẫu nhiên>` trước khi chạy `terraform` và bật lại bằng `::<token>::` sau đó (tài liệu GitHub "Workflow commands", mục "Stopping and starting workflow commands"). Runner giữ trạng thái tắt cho tới khi gặp token, kể cả ở các bước sau, nên script giữ mã thoát của `terraform` (`|| exit_code=$?`), bật lại command, rồi mới `exit "${exit_code}"`.

## Giải thích code

`bootstrap/main.tf`, trust policy:

```hcl
Condition = {
  StringEquals = {
    "${local.github_oidc_host}:aud" = "sts.amazonaws.com"
    "${local.github_oidc_host}:sub" = local.ci_plan_subjects
  }
}
```

Trong IAM, một condition key có nhiều giá trị nghĩa là "khớp một trong các giá trị" (OR); hai key khác nhau trong cùng operator phải cùng đúng (AND). Vậy: `aud` đúng **và** `sub` là một trong hai giá trị.

Inline policy `terraform-state-lock`: tài liệu S3 backend của Terraform ghi plan cần `s3:ListBucket` trên bucket, `s3:GetObject` trên state, và `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject` trên `<key>.tflock` khi bật `use_lockfile`. Plan có khóa thì lấy khóa (ghi object `.tflock`) rồi trả khóa (xóa object), nhưng không bao giờ ghi state. Plan của PR chạy với `-lock=false` nên không đụng tới `.tflock`; `plan-prod` của Task 14 thì có khóa, nên role vẫn giữ quyền này. Role không có `s3:PutObject` trên `dev/terraform.tfstate`. `ReadOnlyAccess` đã cho đọc S3; inline policy vẫn ghi quyền đọc để role không mất quyền nếu AWS đổi policy đó.

`thumbprint_list` không được đặt. Tài liệu provider v6.75.0 ghi đây là tham số **Optional**, và với GitHub AWS kiểm chứng chỉ bằng danh sách CA tin cậy của chính AWS, bỏ qua thumbprint. `terraform validate` pass khi không có nó.

Hai resource `aws_iam_role_policy_attachments_exclusive` và `aws_iam_role_policies_exclusive` (giống `modules/app-iam`): ai gắn thêm policy cho role trên console thì plan sau hiện thay đổi, và lần deploy sau gỡ policy đó.

`.github/workflows/ci.yml`, điều kiện chạy:

```yaml
if: >-
  vars.TF_STATE_BUCKET != '' &&
  github.event.pull_request.head.repo.full_name == github.repository &&
  github.actor != 'dependabot[bot]'
```

Theo tài liệu GitHub, `if` của job dùng được context `vars` (không dùng được `matrix` và `secrets`), và variable chưa đặt đọc ra chuỗi rỗng. Job còn bị bỏ qua khi `checks` đỏ, vì `needs: checks`. ARN chỉ được đọc ở một chỗ, input của action: `role-to-assume: ${{ secrets.AWS_PLAN_ROLE_ARN }}`. Tên bucket đi vào lệnh `terraform init` qua `env:` (`TF_STATE_BUCKET`), không chèn thẳng `${{ vars.TF_STATE_BUCKET }}` vào script: nếu ai đó đặt giá trị có `"; lệnh khác`, shell chỉ thấy một biến, không chạy lệnh lạ (tài liệu GitHub "Secure use reference").

Bước plan:

```bash
stop_token="$(openssl rand -hex 16)"
echo "::stop-commands::${stop_token}"
exit_code=0
terraform plan -input=false -no-color -lock=false | tee plan.txt || exit_code=$?
echo "::${stop_token}::"
exit "${exit_code}"
```

`shell: bash` chạy `bash -eo pipefail`, nên mã thoát của cả ống là của `terraform`. `|| exit_code=$?` giữ mã đó để `-e` không dừng script trước dòng bật lại command; dòng cuối vẫn làm bước đỏ khi plan lỗi.

Action `aws-actions/configure-aws-credentials` pin theo commit `789683517d297d8e6dae7a179e3ab5483a61a739`, là commit của tag `v6.3.3` (bản mới nhất, phát hành 2026-12-15, tra qua GitHub API ngày 2026-12-22; tag trỏ thẳng tới commit, không phải tag annotated).

**Thử phá** (rồi trả lại như cũ):

| Sửa tạm | Kết quả |
|---|---|
| `bootstrap/main.tf`: `StringEquals` thành `StringLike` | Run `plan_role_trusts_only_two_exact_subjects` fail: "must use StringEquals only, never StringLike" |
| `bootstrap/main.tf`: `ref:refs/heads/main` thành `ref:refs/heads/*` | Cùng run fail ở 2 assert: "exactly two subjects" và "No subject ... may contain a wildcard" |
| `bootstrap/main.tf`: thêm `s3:PutObject` vào statement đọc state | Run `plan_role_reads_everything_and_writes_only_lock_objects` fail: "may apply to .tflock objects only" |
| `modules/monitoring/main.tf`: bỏ giới hạn 1 ngày, chỉ giữ 604.800 giây | Run `rejects_cpu_window_over_one_day` fail ("Missing expected failure") |

**Checkov.** Không có skip mới. Quét Terraform ở gốc repo: 122 passed, 0 failed, 25 skipped (trước task này 107, 0, 25). Workflow không nằm trong phạm vi quét của `.checkov.yaml`; agent chạy thêm `checkov -f .github/workflows/ci.yml --framework github_actions`: 136 passed, 0 failed. Lệnh này không phải kiểm cú pháp YAML (với một file YAML hỏng nó vẫn báo passed), nên cú pháp workflow được kiểm lần đầu khi PR chạy trên GitHub.

**Chi phí.** IAM role, OIDC provider và lời gọi STS: không tính phí (cần kiểm chứng trong tài liệu IAM). Runner chuẩn của GitHub cho repo public: miễn phí (cần kiểm chứng trên trang billing của GitHub Actions). Mỗi plan đọc state từ S3 vài request, chưa tới 1 cent. Role không tạo được tài nguyên, nên PR không thêm chi phí theo giờ.

## Câu hỏi phỏng vấn

1. **Vì sao dùng OIDC thay vì lưu access key của AWS trong GitHub secret?**
   Gợi ý: access key sống lâu, phải tự xoay vòng, lộ ở đâu cũng dùng được từ mọi nơi. OIDC cho mỗi job một token ngắn hạn có chữ ký; STS đổi nó lấy credential tạm (tối đa 1 giờ ở đây) khi trust policy khớp `aud` và `sub`. Không có bí mật nào nằm trong GitHub để lộ.

2. **Trust policy của role CI nên viết thế nào để repo khác hay branch khác không dùng được?**
   Gợi ý: principal là OIDC provider của GitHub; `StringEquals` cho `aud = sts.amazonaws.com` và `sub` là danh sách giá trị chính xác (PR, `main`, hay từng environment). Không `StringLike`, không `*`. Dùng định dạng `sub` có owner ID và repo ID để tên bị tái sử dụng không khớp. Tách role: role chỉ đọc cho plan, role ghi cho apply, mỗi role chỉ tin `sub` của environment có người duyệt.

3. **Job plan trên PR chạy code của PR với credential AWS. Rủi ro là gì và giảm thế nào?**
   Gợi ý: code Terraform của PR có thể đọc bất cứ thứ gì role đọc được. Giảm bằng: role chỉ đọc; không chạy cho PR từ fork (GitHub không cấp `id-token: write` cho fork); bỏ qua PR của Dependabot; pin action theo SHA; state không chứa bí mật mà role plan không nên thấy; chỉ người có quyền ghi repo mới tạo được branch.

## Bài tự làm

1. Đọc `docs/runbook.md`, mục "A deployment job was cancelled or timed out (Task 16)". Vì sao plan của PR chạy với `-lock=false` mà `deploy-dev` thì không? Nếu một `deploy-dev` bị hủy giữa chừng, bạn thấy gì ở lần plan sau, và kiểm thế nào là không còn ai chạy trước khi gỡ khóa?
2. Task 14 cần role ghi cho environment `prod`. Viết ra giấy giá trị `sub` mà trust policy của role đó phải có. Vì sao không thêm giá trị đó vào role `devop2-ci-plan`?
3. Đổi tạm `github_oidc_subject_prefix` trong một run test mới thành `repo:Chibao78-code/devop2-aws-terraform`. Validation báo gì, và vì sao token thật của repo này sẽ không khớp với prefix đó?

## Báo lại cho agent

Dán vào chat (và vào `docs/evidence/task-13.md`), nhớ che account ID:

- Dòng `Plan: ...` và `Apply complete! ...` của bootstrap (để so với `6 to add` hoặc `27 to add`).
- Kết quả của `aws iam get-role ... Condition` (không có ARN, không cần che) và của `simulate-principal-policy` (`implicitDeny` cho state, `allowed` cho `.tflock`).
- Ảnh tab Variables (có `TF_STATE_BUCKET`) và tab Secrets (chỉ hiện tên `AWS_PLAN_ROLE_ARN`).
- Link PR của Task 13; dòng `Plan:` trong summary của `plan (dev)` và `plan (prod)`; xác nhận tìm account ID trong summary và log là "not found".
- Link PR demo lỗi `terraform fmt`, ảnh ô merge bị chặn.
- Ảnh tab **Trust relationships** của `devop2-ci-plan`, đã che account ID.
- Sự kiện `AssumeRoleWithWebIdentity` của một run plan (bước 6): giờ, tên trường thật sự chứa `sub` và giá trị của nó, đã che account ID và bỏ khối `credentials`.
