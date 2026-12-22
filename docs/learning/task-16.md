# Task 16: Tài liệu, bằng chứng, dọn dẹp

## Mục tiêu

Sau task này:

- `README.md` cho người đọc thấy ngay dự án giải quyết gì và bằng chứng nằm đâu: mỗi dòng trong bảng "Problems this project solves" có link tới file evidence; dòng trạng thái nói thật là code xong, chưa deploy; roadmap đánh dấu Task 1-16 đã xong phần code, Task 17 là tùy chọn và chưa làm; có sơ đồ ngắn, bảng module, bảng pipeline, phiên bản công cụ và mục "Documentation".
- `docs/architecture.md` (mới, tiếng Anh) mô tả hệ thống theo code: thành phần theo tầng, sáu luồng (request của khách, máy khởi động và tải bản release, deploy qua instance refresh, pull request và duyệt prod, email cảnh báo, drift), các lớp bảo mật, khác biệt dev và prod, và ADR của từng quyết định.
- `docs/runbook.md` có mục "Rollback (Task 16)" và "Delete the alerts key (Task 16)"; `docs/cost-estimate.md` có đủ mục 2-7, chỉ còn mục 4 và 7 chờ số thật của bạn.
- `scripts/check.ps1` có bước `markdown links`: mọi link tương đối trong file `.md` mà Git theo dõi phải trỏ tới file hoặc thư mục Git theo dõi.
- Sau khi bạn làm xong phần của mình: dev và prod đã gỡ, chỉ còn `bootstrap/` (khoảng 1 USD/tháng cho key KMS, cộng vài cent cho 2 bucket).

Task này chứng minh các task khác. Người đọc portfolio sẽ kiểm từng khẳng định trong README, nên mỗi khẳng định cần một link tới bằng chứng. Phần dọn dẹp khép lại vấn đề 10 (hóa đơn tăng không rõ lý do).

## Agent đã tạo những file nào

Phần B (lượt này):

| File | Dùng để |
|---|---|
| `README.md` | Dòng trạng thái; cột "Evidence" trong bảng 10 vấn đề; sơ đồ khớp hệ thống đã build (key KMS và topic SNS trong bootstrap, role CI qua OIDC, artifacts bucket, S3 gateway endpoint, 1 NAT ở dev và 1 NAT mỗi AZ ở prod); bảng 8 module; bảng 3 workflow và các job `checks`, `plan`, `deploy-dev`, `plan-prod`, `deploy-prod`, `drift`; phiên bản công cụ; roadmap; mục "Documentation" |
| `docs/architecture.md` | Tài liệu kiến trúc, có 8 sơ đồ Mermaid |
| `docs/learning/task-16.md` | Note này |

Phần A (các commit trước trên branch này): runbook mục "Rollback (Task 16)" và "Delete the alerts key (Task 16)", sửa ADR 0008 và 0009, `docs/cost-estimate.md` mục 2-7, evidence `docs/evidence/task-16.md`, bước `markdown links` trong `scripts/check.ps1`, lịch drift đổi sang 01:17 UTC.

Không có thay đổi Terraform, nên số resource không đổi: theo mock, `bootstrap/` 43, `envs/dev` 43, `envs/prod` 45 (`docs/evidence/task-16.md`, mục "Resource counts").

## Bạn cần làm

Danh sách đầy đủ, đúng thứ tự, nằm trong `docs/evidence/task-16.md`, mục "Owner's checklist: main steps in order" (9 bước, từ chuẩn bị máy tới dọn dẹp). Note này không chép lại danh sách đó, chỉ giải thích các bước riêng của Task 16. Mọi việc trên AWS chạy một lần, trên code cuối của `main`, sau khi mọi branch đã merge; evidence ghi trên branch `task-16-evidence`.

### Bước 1. Dọn dẹp cuối cùng

Theo `docs/evidence/task-16.md`, mục "Final cleanup", 4 phần:

1. **Tắt deploy dev tự động.** Đặt repository variable `DEV_AUTO_APPLY` là `false` trước tiên. Nếu còn `true`, lần merge sau sẽ dựng lại dev và tính tiền theo giờ. Kiểm tra (chỉ đọc): `gh variable get DEV_AUTO_APPLY`, mong đợi `false`.
2. **Gỡ prod** theo runbook, mục "Tear down prod (Task 11)". Prod bật deletion protection cho load balancer, nên phải tắt nó trước bằng một plan đã lưu (`-var="alb_deletion_protection=false"`), rồi mới gỡ. Mong đợi: `Plan: 0 to add, 1 to change, 0 to destroy.` cho bước tắt protection, rồi `Destroy complete! Resources: 45 destroyed.` (số theo mock; số thật ghi vào evidence).
3. **Gỡ dev** theo runbook, mục "End-of-session checklist". Mong đợi `Destroy complete! Resources: 43 destroyed.` (cũng là số mock).
4. **Kiểm account** bằng các lệnh chỉ đọc trong evidence: `terraform state list` rỗng ở `envs/dev` và `envs/prod`; tìm theo tag `Project = devop2` chỉ còn `Environment = bootstrap`; không còn NAT gateway, Elastic IP, máy đang chạy hay load balancer có tag `Project = devop2`. Hôm sau xem Billing: không còn phí theo giờ của NAT, load balancer, EC2.

Thứ tự prod trước, dev sau là thứ tự ngược với lúc dựng (runbook, "Order of operations").

### Bước 2. Lấy số thật từ Cost Explorer

1. Điều kiện: cost allocation tag `Project` và `Environment` đã bật (Task 12, runbook "Activate the cost allocation tags"), ít nhất 24 giờ sau lần deploy đầu có dùng tag. Theo `docs/cost-estimate.md`, chi phí trước lúc bật tag nằm ở nhóm "No tag key", và việc bật tag chỉ áp dụng từ lúc bật trở đi (cần kiểm chứng trên báo cáo đầu tiên).
2. Mở Billing and Cost Management, **Cost Explorer**, làm theo `docs/cost-estimate.md`, mục 4: khoảng ngày là các tháng của dự án, granularity **Monthly**, **Group by** **Tag** `Environment`, filter **Tag** `Project` = `devop2`, loại credit (tên filter và giá trị cần kiểm trên console).
3. Chép tổng theo tháng vào bảng mục 4: cột `bootstrap`, `dev`, `prod`, "No tag key", tổng trước credit, credit đã dùng, số bị tính.
4. Đổi granularity sang **Daily** để xem từng buổi, rồi điền bảng mục 7 (cột "Real per session" và "Reason for the difference"). Cost Explorer hiện chi phí của một ngày vào ngày hôm sau (cần kiểm chứng), nên làm bước này sau buổi cuối một ngày.
5. Chép cùng số vào `docs/evidence/task-16.md`, mục "Real cost", kèm ảnh chụp báo cáo. Các số này không chứa account ID, không cần che.

### Bước 3. Giữ `bootstrap/` và key KMS

Không gỡ `bootstrap/`. Nó giữ state bucket (có các bản state cũ), artifacts bucket, topic cảnh báo, budget và role CI. Hai bucket có `prevent_destroy` (`modules/secure-bucket/main.tf`), nên Terraform báo lỗi ngay ở bước plan nếu có ai thử gỡ chúng. Chi phí khi chỉ còn bootstrap: khoảng 1,01 USD/tháng trong năm đầu (`docs/cost-estimate.md`, mục 3), phần lớn là key KMS (1 USD/tháng; năm thứ hai 2 USD vì xoay vòng key). Trong evidence, tick ô "the key `alias/devop2-alerts` still exists".

### Bước 4. Khi đóng hẳn dự án: lên lịch xóa key

Làm theo runbook, mục "Delete the alerts key (Task 16)". Tóm tắt:

- Console: KMS, Region `ap-southeast-1`, **Customer managed keys**, chọn key có alias `devop2-alerts`, **Key actions**, **Schedule key deletion**, thời gian chờ `7` ngày, xác nhận, **Schedule deletion**. Trạng thái thành **Pending deletion**.
- AWS CLI: tìm key ID bằng lệnh chỉ đọc `aws kms describe-key --key-id alias/devop2-alerts --query "KeyMetadata.KeyId" --output text --region ap-southeast-1`, rồi (thay đổi AWS, bạn tự chạy) `aws kms schedule-key-deletion --key-id $keyId --pending-window-in-days 7 --region ap-southeast-1`. Không có `--pending-window-in-days` thì AWS chờ 30 ngày. Output có ARN của key, chứa account ID: đừng dán.
- Trong 7 ngày chờ, key không tính tiền và không dùng được: CloudWatch không gửi được vào topic, nên không còn email cảnh báo. Plan kế tiếp của `bootstrap/` sẽ đề xuất tạo key mới (provider 6.75.0 coi key `PendingDeletion` như đã xóa); deploy plan đó là tạo lại một key tính tiền.
- Đổi ý trong 7 ngày: `aws kms cancel-key-deletion` rồi `aws kms enable-key`, vì key bị hủy lịch xóa sẽ ở trạng thái `Disabled`. Sau đó chạy lại diễn tập cảnh báo (runbook, "Alarm drill") để chắc email tới lại.
- Role CI không lên lịch xóa được key: `protect-bootstrap` có `Deny` `kms:ScheduleKeyDeletion` (ADR 0006). Chỉ bạn, đăng nhập bằng `devop2-admin`, làm được.

### Bước 5. Pull request

PR của Task 16 (branch `task-16-wrap-up`) và PR evidence (branch `task-16-evidence`), mỗi PR có job `checks` xanh. Log của `checks` phải có dòng `PASS  markdown links` trong Summary.

## Khái niệm chính

### Trình bày dự án khi phỏng vấn

Một cách kể dễ theo dõi: bối cảnh, vấn đề, giải pháp, bằng chứng, đánh đổi.

1. **Bối cảnh (30 giây).** Công ty thương mại điện tử nhỏ, website chạy trên một EC2 dựng tay. Máy hay AZ hỏng là sập, không ai biết cấu hình, sửa thẳng trên production, hóa đơn tăng.
2. **Vấn đề và bằng chứng.** Chọn 3-4 vấn đề hợp với vị trí ứng tuyển, mỗi vấn đề nói một câu giải pháp và chỉ vào bằng chứng:

| # | Vấn đề | Giải pháp ngắn | Bằng chứng |
|---|---|---|---|
| 1 | Một máy hoặc một AZ hỏng là sập | ALB và ASG, ít nhất 2 máy ở 2 AZ, ELB health check | [Diễn tập 1](../evidence/task-10.md#drill-1-instance-failure): terminate một máy, site vẫn trả lời |
| 2 | Lượng truy cập tăng đột ngột | Target tracking theo `ALBRequestCountPerTarget` | [Diễn tập 2](../evidence/task-10.md#drill-2-scale-out-and-in): k6 làm ASG scale out rồi scale in |
| 3 | Deploy gây downtime | Instance refresh 100% / 200%, app tắt êm, keep-alive 65 giây | [Diễn tập 3](../evidence/task-10.md#drill-3-deploy-under-load): 0% request lỗi |
| 4 | Server lộ ra Internet, SSH, access key dùng chung | Private subnet, SG chỉ nhận từ ALB, Session Manager, IAM role, IMDSv2, EBS mã hóa | [Task 5](../evidence/task-05.md), [Task 8](../evidence/task-08.md), [Task 9](../evidence/task-09.md) |
| 5 | Sửa tay trên console | Drift detection hằng ngày, issue tự mở | [Task 15](../evidence/task-15.md) |
| 6 | Không có chỗ thử an toàn | dev và prod cùng file `.tf`, khác `terraform.tfvars` | [Task 11](../evidence/task-11.md) |
| 7 | State trên laptop, hai người chạy cùng lúc | S3 backend, versioning, mã hóa, `use_lockfile` | [Task 2](../evidence/task-02.md#state-lock) |
| 8 | Thay đổi không được review | PR, `checks`, plan trong PR, duyệt prod, OIDC | [Task 13](../evidence/task-13.md), [Task 14](../evidence/task-14.md) |
| 9 | Khách báo sự cố trước team | 4 alarm CloudWatch, SNS gửi email | [Task 12](../evidence/task-12.md#alarm-drill-stop-the-app-on-one-instance) |
| 10 | Hóa đơn tăng không rõ lý do | Tag bắt buộc, 1 NAT ở dev, budget, gỡ cuối buổi | [Task 2](../evidence/task-02.md#budget), [Task 12](../evidence/task-12.md#cost-allocation-tags) |

3. **Đánh đổi.** Người phỏng vấn hay hỏi "nếu làm lại thì sao". Có sẵn câu trả lời có nguồn:
   - dev dùng 1 NAT để tiết kiệm 0,064 USD/giờ, chấp nhận mất AZ `ap-southeast-1a` là mất đường ra Internet (ADR 0003);
   - chỉ có HTTP, vì HTTPS cần domain và hosted zone có phí (Task 17, ADR 0007);
   - dev và prod chung một account, nên role deploy của dev vẫn sửa được tài nguyên ngoài IAM của prod; bước tiếp theo nếu dự án lớn lên là mỗi môi trường một account (ADR 0006);
   - drift detection chỉ thấy tài nguyên có trong state (ADR 0009).
4. **Con số.** Nói số thật thay cho tính từ: dev khoảng 0,128 USD/giờ, prod khoảng 0,218 USD/giờ, budget 20 USD/tháng, số request lỗi khi deploy, thời gian máy thay thế trở lại healthy (lấy từ evidence).

Nên nói rõ việc nào bạn tự làm, việc nào nhờ công cụ hay AI hỗ trợ, và bạn đã kiểm chứng thế nào.

### Mỗi tài liệu để làm gì

| Tài liệu | Ai đọc | Trả lời câu hỏi |
|---|---|---|
| `README.md` | Người đọc lần đầu, nhà tuyển dụng | Dự án là gì, giải quyết vấn đề gì, bằng chứng đâu, đọc tiếp ở đâu |
| `docs/architecture.md` | Kỹ sư review, người bảo trì | Hệ thống gồm gì, nối với nhau ra sao, request và deploy đi đường nào, bảo mật ở lớp nào |
| `docs/adr/` | Người hỏi "vì sao" | Vì sao chọn cách này, đã cân nhắc cách nào, chấp nhận rủi ro gì. ADR đã Accepted không viết lại; quyết định đổi thì viết ADR mới thay thế (ADR 0001) |
| `docs/runbook.md` | Người trực, người vận hành | Làm gì, theo thứ tự nào, lệnh nào, kết quả mong đợi: đăng nhập, bootstrap, diễn tập, drift, rollback, gỡ môi trường, xóa key |
| `docs/evidence/` | Người kiểm khẳng định | Bằng chứng đã chạy thật: output lệnh, ảnh chụp, URL của run và PR, account ID đã che |
| `docs/learning/` | Bạn (người học) | Khái niệm, vì sao code viết như vậy, câu hỏi phỏng vấn; viết tiếng Việt |
| `docs/cost-estimate.md` | Người duyệt chi phí | Đơn giá có nguồn và ngày tra, chi phí theo giờ và theo tháng, các biện pháp kiểm soát, so sánh ước lượng với số thật |
| `docs/backlog/` | Người lập kế hoạch, tester | Mỗi task: user story, phạm vi, ngoài phạm vi, tiêu chí nghiệm thu, Definition of Done |
| `docs/qa/` | TL, dev | Kết quả kiểm độc lập của tester: phát hiện theo mức blocker, major, minor, info, có file và dòng, và checklist kiểm tay |
| `docs/conventions.md` | Người viết code | Quy tắc đặt tên, tag, kế hoạch IP, cấu trúc module |

### Các cách rollback (runbook, "Rollback (Task 16)")

Chọn cách nhỏ nhất gỡ được vấn đề. Hai cách đầu đi qua PR như mọi thay đổi, nên plan được review trước.

1. **Bản release của app.** Bấm **Revert** trên PR đã merge (GitHub mở PR mới đảo ngược merge commit), hoặc chỉ khôi phục thư mục `app/` từ commit tốt. Vì version là hash nội dung, file cũ cho lại đúng version và key cũ. Plan mong đợi: một `aws_s3_object.app` mới, launch template version mới, ASG đổi; merge thì CD deploy và instance refresh thay máy.
2. **Thay đổi hạ tầng.** Revert PR, đọc kỹ plan: revert không luôn là undo đúng. Tài nguyên đã bị thay hoặc xóa sẽ quay lại thành tài nguyên mới với ID mới, dữ liệu bên trong không quay lại.
3. **Instance refresh hỏng.** Terraform không chờ refresh, nên deploy có thể báo xong rồi refresh mới hỏng. Xem ở tab **Instance refresh** của ASG hoặc `describe-instance-refreshes`; hủy bằng **Cancel** hoặc `aws autoscaling cancel-instance-refresh`. Hủy không trả các máy đã thay về bản cũ; sau đó rollback bản release như cách 1.
4. **State (cách cuối cùng).** Bucket state giữ các bản cũ 90 ngày. Khôi phục bản cũ chỉ khi state hỏng hoặc mất, làm cùng TL, sau khi đã lưu bản hiện tại. Rủi ro: state cũ mô tả AWS của lúc đó, nên plan sau có thể muốn tạo lại thứ đã có (lỗi trùng tên hoặc bản thứ hai tính tiền). Đọc từng dòng plan trước khi deploy.

Không dùng cách 4 để undo một thay đổi trên AWS.

### Đọc Cost Explorer theo tag `Environment`

- **Cost allocation tag** là tag do bạn đặt (ở đây `Project` và `Environment`, đặt qua `default_tags` và `tag_specifications`) mà Billing được phép dùng để nhóm chi phí. Tag phải được bật (activate) mới hiện trong Cost Explorer, và AWS chỉ cho bật sau khi đã thấy tag trên tài nguyên, tới 24 giờ sau lần deploy đầu.
- **Group by tag `Environment`** cho mỗi giá trị một cột: `bootstrap`, `dev`, `prod`. Cột "No tag key" gồm chi phí không gắn được tag `Environment`: chi phí trước khi bật tag, và những khoản không có tag.
- **Filter `Project = devop2`** loại chi phí của thứ khác trong account.
- **Credit.** Account có credit khuyến mãi. Báo cáo mặc định có thể trừ credit, làm chi phí trông như bằng 0. Loại credit ra để thấy chi phí thật, giống budget của dự án (`include_credit = false`).
- **Monthly** để điền mục 4 (tổng dự án), **Daily** để so từng buổi với ước lượng ở mục 7. Khác biệt thường do LCU của load balancer khi chạy k6, phí xử lý dữ liệu của NAT, buổi kéo dài hơn dự kiến, hoặc một buổi prod thêm.

## Giải thích code

Task này không có code Terraform mới. Ba điểm kỹ thuật trong tài liệu:

**Link tới heading trên GitHub.** README dùng link như `docs/evidence/task-10.md#drill-1-instance-failure`. GitHub tạo anchor từ heading theo luật: chữ thường, dấu cách thành `-`, bỏ dấu câu khác (tài liệu GitHub "Basic writing and formatting syntax", mục "Section links", tra ngày 2026-12-22). Ví dụ `## Drill 1: instance failure` thành `#drill-1-instance-failure`, `## Owner's checklist: main steps in order` thành `#owners-checklist-main-steps-in-order`. Bước `markdown links` của `scripts/check.ps1` không kiểm anchor, chỉ kiểm file, nên mỗi anchor trong README đã được đối chiếu bằng cách đọc heading trong file đích. Đổi tên heading trong evidence thì link vẫn qua bước kiểm nhưng nhảy về đầu file.

**Bước `markdown links`.** Bước này lấy danh sách file từ `git ls-files`, nên chỉ kiểm file Git theo dõi, và link tới file bị `.gitignore` bỏ qua sẽ fail, vì file đó không có trên GitHub hay trong CI. Hệ quả khi viết file mới: phải `git add` file mới trước khi chạy `check.ps1`, nếu không mọi link tới nó sẽ fail. Link trong code block và inline code không bị kiểm.

**Sơ đồ Mermaid.** GitHub vẽ một khối code có ngôn ngữ `mermaid` thành sơ đồ. Nhãn có dấu hai chấm hay dấu gạch chéo được đặt trong ngoặc kép, ví dụ `kms["KMS key alias/devop2-alerts"]`, vì Mermaid dùng ngoặc tròn và cặp ngoặc vuông có gạch chéo để chọn hình của node. File chỉ dùng ký tự ASCII.

## Câu hỏi phỏng vấn

1. **Hãy giới thiệu dự án trong 2 phút.**
   Gợi ý: bối cảnh một câu; 3 vấn đề với giải pháp và bằng chứng (ví dụ mất một AZ, deploy không downtime, review và OIDC); một đánh đổi (1 NAT ở dev); một con số (chi phí theo giờ hoặc 0% request lỗi). Kết thúc bằng điều bạn sẽ làm tiếp (HTTPS, mỗi môi trường một account).

2. **Deploy bản mới bị lỗi, bạn rollback thế nào?**
   Gợi ý: revert PR, vì version là hash nội dung nên file cũ cho lại đúng key cũ, CD deploy và instance refresh thay máy với min healthy 100%. Nếu refresh đang chạy hỏng thì cancel trước. Khôi phục state chỉ là cách cuối, cho state hỏng, không dùng để undo thay đổi.

3. **ADR khác runbook thế nào? Vì sao cần cả hai?**
   Gợi ý: ADR trả lời "vì sao" và ghi phương án đã bỏ, viết một lần và không sửa nội dung quyết định; runbook trả lời "làm thế nào" và được cập nhật mỗi khi quy trình đổi. Thiếu ADR thì người sau dễ "sửa" một đánh đổi có chủ đích; thiếu runbook thì sự cố lúc 2 giờ sáng phụ thuộc trí nhớ của một người.

4. **Làm sao biết chi phí của từng môi trường?**
   Gợi ý: tag bắt buộc qua `default_tags` (và `tag_specifications` cho máy do ASG tạo), bật cost allocation tag, Cost Explorer nhóm theo `Environment`, loại credit. Thêm budget cảnh báo theo chi phí thật và theo dự báo. Nêu giới hạn: chi phí trước lúc bật tag không được nhóm.

## Bài tự làm

1. Mở `README.md` trên GitHub sau khi merge, bấm từng link trong cột "Evidence". Link nào nhảy về đầu file thay vì đúng mục? Vì sao bước `markdown links` không bắt được lỗi này?
2. Đọc `docs/architecture.md`, mục 5.3. Viết lại bằng lời của bạn những gì xảy ra từ lúc sửa một dòng trong `app/` tới lúc mọi máy chạy bản mới. Bước nào Terraform chờ, bước nào không?
3. Trong Cost Explorer, so chi phí thật của một buổi dev 8 giờ với ước lượng 1,02 USD ở `docs/cost-estimate.md`, mục 7. Khoản nào chênh nhiều nhất?
4. Thêm tạm một link tới `docs/khong-co.md` vào một file `.md` đã được Git theo dõi, chạy `scripts/check.ps1 -SkipTflint -SkipCheckov`, đọc dòng lỗi, rồi xóa link đó.

## Báo lại cho agent

- Phần Summary của `check.ps1` trong log của job `checks` trên PR Task 16 (có dòng `PASS  markdown links`).
- Các dòng `Destroy complete!` của prod và dev, và output của các lệnh kiểm account trong mục "Final cleanup".
- Số theo tháng và theo buổi từ Cost Explorer, và tên đúng của filter loại credit trên console (đang ghi "to verify").
- Cost allocation tag có chỉ áp dụng từ lúc bật hay không (nhóm "No tag key" có chứa chi phí trước đó không).
- Link nào trong README nhảy sai mục khi bạn bấm trên GitHub.
