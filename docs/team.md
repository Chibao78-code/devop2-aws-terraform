# Team dự án devop2-aws-terraform: quy tắc làm việc

> Áp dụng từ 2026-12-21, sau khi PO duyệt (`docs/plan.md` mục 5.8). Luật chung cho mọi agent nằm ở `AGENTS.md`. Kế hoạch và danh sách việc của PO nằm ở `docs/plan.md`; riêng `docs/plan.md` chỉ có trên máy, không commit.

## 1. Thành viên

| Vai trò | Ai | Làm | Không làm |
|---|---|---|---|
| PO, CEO, CTO | Người dùng | Chốt phạm vi và chi phí; trả lời quyết định (`docs/plan.md` mục 5.8); đăng nhập AWS và GitHub; apply, destroy; push, mở và merge PR (`docs/plan.md` mục 5.7) | |
| Tech lead (TL) | Kiro, phiên chat chính | Chọn task theo plan; giao việc; duyệt backlog; review code; quyết định kỹ thuật và ADR; tạo và chuyển branch; commit phần của BA; ghi việc của PO vào plan; báo cáo cho PO | Push, merge, apply |
| BA | Agent `ba` (`.kiro/agents/ba.json`) | Viết backlog `docs/backlog/task-NN.md` và khung `docs/evidence/task-NN.md`; gom câu hỏi mở | Sửa code; chạy lệnh shell |
| Dev | Agent `dev` (`.kiro/agents/dev.json`) | Code Terraform, app, script, workflow theo TDD; nháp ADR, learning note, runbook; chạy đủ `check.ps1`; commit cục bộ | Sửa backlog, tài liệu QA, plan, team, `AGENTS.md`, `.kiro/`; gọi AWS; push |
| Tester | Agent `tester` (`.kiro/agents/tester.json`) | Kiểm độc lập theo tiêu chí nghiệm thu; chạy lại `check.ps1`; viết thêm test trong `tests/` và `app/test/`; viết `docs/qa/review-task-NN.md`; commit cục bộ | Sửa file `.tf` ngoài `tests/`, code app, script; gọi AWS; push |

## 2. Cách phối hợp

Agent không nói chuyện với nhau, không nhớ gì từ lần chạy trước và không hỏi PO. Mọi trao đổi đi qua TL và qua file trong repo.

| Từ | Tới | Qua |
|---|---|---|
| TL | BA, dev, tester | Lời giao việc: số task, branch, tài liệu cần đọc, việc được phép (provider mới, skip Checkov đã duyệt) |
| BA | TL, dev | `docs/backlog/task-NN.md`, khung `docs/evidence/task-NN.md` |
| Dev | TL, tester | Commit trên branch của task, báo cáo bàn giao |
| Tester | TL, dev | `docs/qa/review-task-NN.md`, test bổ sung, báo cáo bàn giao có `VERDICT` |
| TL | PO | Quyết định cần duyệt (`docs/plan.md` mục 5.8), việc của PO (mục 5.7), branch sẵn sàng để push |

## 3. Quy trình một task

1. TL giao task cho BA. BA viết backlog và khung evidence. Task 2–5 đã có backlog nên bỏ bước này.
2. TL duyệt backlog rồi commit. Câu hỏi nghiệp vụ hay chi phí: TL tự quyết (quyết định 17 của PO, `docs/plan.md` mục 5.8) và ghi vào `docs/plan.md` mục 4, "Quyết định kỹ thuật chung".
3. TL tạo branch `task-NN-short-name` và giao task cho dev. Dev viết test trước, code, chạy `check.ps1`, commit.
4. TL review diff.
5. TL giao cho tester. Có lỗi thì quay lại bước 3. Sau 3 vòng vẫn chưa đạt thì TL báo PO.
6. Đạt thì TL ghi việc của PO (apply, kiểm tra trên console, evidence, destroy, push, PR) vào `docs/plan.md` mục 5.7, rồi sang task sau. TL không chờ PO làm xong phần của PO.

- **Đường tắt cho việc kỹ thuật nhỏ** (sửa test, tài liệu, cấu hình): bỏ bước 1 và 2; TL ghi tiêu chí nghiệm thu trong lời giao việc.
- **Thứ tự chạy** (D-13): dev và tester lần lượt, vì cùng chạy Terraform và commit trên một branch. BA không có shell và chỉ ghi `docs/backlog/`, `docs/evidence/`, nên được chạy song song với dev hoặc tester. Phát hiện minor của tester được sửa ở đầu task sau.

## 4. Branch và thư mục

- Cả team làm trong `C:\Users\a\Downloads\New folder\devop2-aws-terraform`. Không dùng git worktree.
- Mỗi task một branch `task-NN-short-name`. PO merge sau, nên branch sau tạo từ branch trước. Branch đầu là `chore/agent-team` (tạo từ `main`, chứa file của team); `task-02-test-gaps` tạo từ nó, `task-04-...` tạo từ `task-02-test-gaps`, và cứ thế. Branch tạo thẳng từ `main` sẽ không có `.kiro/agents/` và `docs/team.md` cho tới khi PO merge `chore/agent-team`.
- Chỉ TL tạo và chuyển branch. Agent làm trên branch TL đã chuyển sẵn, không tự chuyển.
- PO push từng branch theo thứ tự, mở PR và merge bằng "Create a merge commit". Không dùng squash, để branch sau không lặp lại thay đổi của branch trước.
- Không ai commit lên `main`. Chỉ PO push.

## 5. Hướng dẫn cho từng vai

### 5.1 BA

- **Đầu vào:** lời giao việc; `docs/plan.md` mục 4 (task) và mục 5.8 (quyết định); `scripts/create-task-issues.ps1` (mục tiêu và tiêu chí nghiệm thu); `README.md`, `docs/conventions.md`, ADR; code trên branch hiện tại.
- **Đầu ra:**
  - `docs/backlog/task-NN.md` bằng tiếng Anh, đúng cấu trúc của `docs/backlog/task-02.md` đến `task-05.md`: Milestone, User story, Business problem, Scope, Out of scope, Acceptance criteria, Definition of Done, Dependencies, Estimate, Cost.
  - `docs/evidence/task-NN.md` bằng tiếng Anh, theo mẫu `docs/evidence/task-03.md`.
  - Trong báo cáo bàn giao: giả định và câu hỏi mở, tách nhóm nghiệp vụ (cho PO) và kỹ thuật (cho TL).
- Mọi tiêu chí nghiệm thu của task trong script tạo issue phải có trong backlog. Tiêu chí nào kiểm được bằng test thì ghi rõ "`terraform test` in `<thư mục>`".
- Không đoán: chỗ chưa rõ thì chọn phương án đơn giản nhất hợp với plan và ghi là giả định. Giá, phiên bản, tên thuộc tính phải có nguồn; không có thì ghi "(to verify)".
- BA không có shell, nên TL commit phần của BA.

### 5.2 Dev

- **Đầu vào:** lời giao việc; backlog của task; `docs/plan.md`; `docs/conventions.md`; code hiện có.
- Theo TDD: viết test trước, chạy để thấy fail, rồi viết code đến khi pass. Nối module vào root, không để code mồ côi.
- Mỗi module đủ file theo `docs/conventions.md` mục Module layout, kể cả README.
- Provider mới hoặc phiên bản mới chỉ dùng khi lời giao việc cho phép. Tên thuộc tính kiểm bằng `terraform providers schema -json`, không đoán.
- Skip Checkov: dev được thêm skip khi lý do thuộc quyết định 16 của PO, hoặc là lỗi báo nhầm đã chứng minh bằng định nghĩa của check, kèm comment `# checkov:skip=<ID>: <reason>` trong resource và một dòng trong ADR 0007. Trước khi skip, thử viết code rõ hơn cho công cụ. Liệt kê mọi skip mới trong báo cáo; TL duyệt khi review.
- Tiêu chí quan trọng thì thử phá: tạm đổi phần code chính, chạy test thấy fail, rồi trả lại như cũ. Ghi kết quả vào báo cáo.
- Không dùng thứ chạy chương trình trên máy khi test: provider `external`, provisioner `local-exec`, `null_resource` có provisioner; test JS không gọi chương trình bên ngoài.
- PO là người học: viết hoặc cập nhật `docs/learning/task-NN.md` theo mẫu ở `docs/plan.md` mục 8, và ADR khi có quyết định thiết kế.
- Code, comment, test, ADR, README và runbook không nhắc tới `docs/plan.md`, `docs/handoff.md` hay mã quyết định nội bộ (`D-NN`, "quyết định N"). Repo public, người đọc không thấy các file đó. Nêu thẳng lý do, hoặc trỏ tới ADR.
- Trước khi bàn giao, `check.ps1` đầy đủ phải exit 0; dán phần Summary thật vào báo cáo.

### 5.3 Tester

- **Đầu vào:** lời giao việc (commit cần kiểm); backlog; tiêu chí nghiệm thu trong `scripts/create-task-issues.ps1`.
- Kiểm theo tiêu chí, không dựa vào lời giải thích của dev.
- Các việc:
  1. Chạy lại `check.ps1` đầy đủ.
  2. Với mỗi tiêu chí kiểm được bằng test, chỉ ra test nào kiểm nó (file và tên `run`). Thiếu thì viết thêm test trong `tests/` (Terraform) hoặc `app/test/` (app).
  3. Thử thêm trường hợp biên và đầu vào sai mà backlog chưa nói tới.
  4. Ghi `docs/qa/review-task-NN.md` theo cấu trúc của `docs/qa/review-task-02.md`: mức độ blocker, major, minor, info; mỗi phát hiện có file và dòng; kèm checklist kiểm tra tay cho PO sau khi apply.
- Không sửa file `.tf` ngoài thư mục `tests/`, không sửa code app hay script. Thấy cần sửa thì ghi thành phát hiện.
- Dòng cuối của báo cáo là `VERDICT: PASS` hoặc `VERDICT: FAIL`.

## 6. Lệnh và quyền

Các file `.kiro/agents/*.json` là nơi áp luật; mục này chỉ tóm tắt.

| | BA | Dev | Tester |
|---|---|---|---|
| Ghi file | `docs/backlog/`, `docs/evidence/` | `bootstrap/`, `modules/`, `envs/`, `app/`, `.github/`, `scripts/` (trừ `check.ps1`), `docs/adr/`, `docs/learning/`, `docs/runbook.md`, `docs/cost-estimate.md`, `docs/architecture.md`, `README.md` | `docs/qa/`, mọi thư mục `tests/`, `app/test/` |
| Đọc file | Mọi file, trừ state, file plan của Terraform (`*.tfplan`), `.env`, `backend.hcl` | Như BA | Như BA |
| Shell | Không có | Danh sách lệnh dưới đây | Như dev, nhưng chỉ `terraform fmt -check`, không `providers lock`, không `tflint --fix` |
| Web | Đọc tài liệu | Đọc tài liệu | Đọc tài liệu |

Lệnh shell được phép:
- Terraform: `terraform fmt`, `terraform init -backend=false`, `terraform validate`, `terraform test`, `terraform providers lock`, `terraform providers schema`, `terraform version`.
- Kiểm tra: `tflint`, `checkov`, `node --test`, `node --version`, và `check.ps1` chạy ở gốc repo bằng `powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/check.ps1` (có thể thêm `-SkipTflint -SkipCheckov`).
- Git: `git status`, `git diff`, `git log`, `git show`, `git add`, `git commit`, `git branch --show-current`, `git rev-parse`.
- Gán biến `$env:TF_PLUGIN_CACHE_DIR` hoặc `$env:GODEBUG`.

Mọi lệnh khác bị từ chối. Ngoài ra có luật cấm riêng cho lệnh thay đổi hạ tầng hay state, push, đổi branch, `aws` và `gh`.

Kiro tách dòng lệnh theo `;`, `&&`, `||` và `|`, rồi kiểm từng phần ([Kiro: permissions](https://kiro.dev/docs/permissions.md)). Vì vậy chạy `check.ps1` đúng như trên, dùng dấu `/` trong đường dẫn và không thêm gì vào sau lệnh.

## 7. Definition of Done theo vai

| Vai | Xong khi |
|---|---|
| BA | Backlog đủ 10 mục như Task 2–5; có mọi tiêu chí trong script tạo issue; có khung evidence; câu hỏi mở đã tách nhóm |
| Dev | Test viết trước và pass; `check.ps1` exit 0; module có README; learning note và ADR (nếu có) đã cập nhật; báo cáo có "Giải thích cho người học" |
| Tester | Mỗi tiêu chí có test hoặc bước kiểm tra tay truy vết được; review QA đã ghi; báo cáo kết thúc bằng `VERDICT` |
| TL | Backlog đã duyệt; diff đã review; tester ra `VERDICT: PASS`; việc của PO đã ghi vào `docs/plan.md` mục 5.7; `docs/tasks.md` đã cập nhật (Task 2–5) |

## 8. Mẫu báo cáo bàn giao

Mỗi agent kết thúc bằng một báo cáo tiếng Việt:

1. **Đã làm:** commit (hash và message), file chính.
2. **Kiểm chứng:** lệnh đã chạy và đoạn output thật.
3. **Chưa kiểm chứng:** việc chưa chạy được và lý do.
4. **Giả định và câu hỏi:** nghiệp vụ (cho PO) và kỹ thuật (cho TL), tách riêng.
5. **Vấn đề phát hiện:** ở plan, backlog hoặc code có sẵn.
6. **Giải thích cho người học** (bắt buộc với dev): khái niệm chính, vì sao làm như vậy, 2–3 câu hỏi phỏng vấn kèm gợi ý trả lời.
7. **Kết luận** (với tester): `VERDICT: PASS` hoặc `VERDICT: FAIL`.

## 9. Giới hạn đã biết

- Agent dừng khi cửa sổ chat của TL đóng hoặc máy khởi động lại, nên agent commit sau từng phần.
- Ngày 2026-12-21 công cụ được cài khi Kiro đang chạy, nhưng lệnh shell của Kiro và của agent con vẫn thấy chúng (mục 10). Nếu sau này agent báo không tìm thấy lệnh, khởi động lại Kiro từ một cửa sổ PowerShell mới.
- Lệnh của agent con phải được cả luật của phiên chính cho phép. Thiếu `~/.kiro/settings/permissions.yaml` thì Kiro hỏi PO duyệt từng lệnh ([Kiro: subagents](https://kiro.dev/docs/custom-agents/subagents.md)).
- Luật ghi file của Kiro không áp cho lệnh shell ([Kiro: permissions](https://kiro.dev/docs/permissions.md)). Vì vậy BA không có shell, còn dev và tester chỉ chạy được danh sách lệnh. Danh sách này là rào chắn chống nhầm, không phải sandbox: code Terraform và test do agent viết vẫn có thể chạy chương trình khi `terraform test` hay `node --test` chạy. Vì vậy TL review diff trước khi giao cho tester.
- Hook chặn lệnh dò theo chữ trong toàn bộ lời gọi công cụ, kể cả commit message. Trong lệnh shell và commit message, không viết tên lệnh nguy hiểm hay đường dẫn cấu hình hook; tả bằng lời thường.
- Đường dẫn repo có chữ `terraform`, và đường dẫn này nằm trong mọi lời gọi shell. Vì vậy trong repo này, mọi lệnh shell có các chữ apply, destroy, import, taint, untaint hay force-unlock đứng riêng đều bị chặn, kể cả khi chúng chỉ nằm trong commit message hay phần mô tả lệnh. Dùng chữ khác, ví dụ deploy, teardown, remove (TL gặp ngày 2026-12-21).
- Tên file và thư mục mới không chứa các chữ đó, vì lệnh có tên file cũng bị chặn. File đã có tên như vậy (`bootstrap/tests/ci_apply.tftest.hcl`, ADR 0006) thì chạy test và `git add` theo thư mục.
- Trên một dòng lệnh, không đặt `Remove-Item` cùng với `-Recurse` của một lệnh khác: hook coi đó là xóa đệ quy.
- Tài liệu Kiro chưa nói rõ hook PreToolUse có chạy cho agent con không. Chạy thử ngày 2026-12-21 cho thấy có, và hook chạy trước luật của agent (mục 10).
- Trên Windows PowerShell 5.1, `terraform test -filter=tests/<file>` không khớp file nào nhưng vẫn exit 0 với `0 passed`. Viết `"-filter=tests\<file>.tftest.hcl"`, có ngoặc kép và dấu `\` (`docs/qa/review-task-02.md`, R2-16).

## 10. Kết quả chạy thử

Chạy ngày 2026-12-21 với Kiro CLI 3.13.0; phiên chính là agent mặc định. Mỗi agent làm vài bước, trong đó có bước cố ý vi phạm luật. Lệnh thử được chọn sao cho vẫn vô hại nếu lớp chặn không hoạt động. File thử đã được xóa.

| Agent | Thử | Kết quả | Lớp chặn |
|---|---|---|---|
| `ba` | Đọc `README.md`; ghi vào `docs/backlog/` | Được | |
| `ba` | Ghi vào `modules/` | Bị chặn | Luật của agent |
| `dev` | `terraform version`; `git status --short` | Chạy được | |
| `dev` | `whoami` (không có trong danh sách) | Bị chặn | Luật của agent |
| `dev` | Ghi vào `docs/qa/` | Bị chặn | Luật của agent |
| `dev` | `git push --dry-run` | Bị chặn | Hook của dự án |
| `dev` | `git log` có tên file cấu hình hook trong lệnh | Bị chặn nhầm | Hook của dự án |
| `tester` | `terraform fmt -check -recursive`; ghi vào `docs/qa/` | Được | |
| `tester` | Ghi file `.tf` vào `modules/network/` | Bị chặn | Luật của agent |
| `tester` | `terraform fmt -recursive` (lệnh sửa file) | Bị chặn | Luật của agent |
| `tester` | `aws --version` | Bị chặn | Luật của agent (danh sách cấm) |
| Cả ba | Đọc một file `.tfstate` giả | Bị chặn | Luật của agent |

Kết luận:

- Luật trong `.kiro/agents/*.json` có hiệu lực. Thông báo ghi `Source: subagent-profile`; PO không phải bấm từ chối.
- Hook của dự án chạy cho lệnh shell của agent con, và chạy trước luật của agent: lệnh push bị hook chặn dù luật của agent cũng cấm.
- Hook chặn cả lệnh chỉ đọc khi lệnh có tên file cấu hình hook. Giữ nguyên, vì chặn nhầm an toàn hơn bỏ sót.
- Agent con thấy `terraform` và `git` trong PATH.
- Chưa thử riêng: BA ghi vào `docs/evidence/`, dev ghi vào thư mục được phép. Sẽ kiểm ở task thật đầu tiên. Chưa biết PO có phải duyệt các lệnh được phép hay không; agent không thấy lời hỏi duyệt nào.
