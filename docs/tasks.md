# Tasks: phần việc của agent trong Task 2-16

File này theo dõi phần việc agent tự làm được (không cần AWS credential, không cần GitHub) của Task 2 đến Task 16. Một ô chỉ được đánh dấu khi `scripts/check.ps1` đã chạy pass với thay đổi đó. Task 17 (HTTPS với ACM và domain riêng) không làm trong đợt này, vì cần domain và hosted zone có phí.

Các bước cần bạn làm (apply, migrate state, demo, diễn tập, tạo issue, ruleset, push) nằm ở mục "Bạn cần làm" trong `docs/learning/task-NN.md`, khung bằng chứng `docs/evidence/task-NN.md`, và bảng các bước theo thứ tự trong `docs/evidence/task-16.md`.

## Task 2: module `secure-bucket` và tầng bootstrap

- [x] 1. `modules/secure-bucket`: viết test trước, rồi module (versioning, SSE-KMS có bucket key, chặn public, `BucketOwnerEnforced`, policy chỉ cho HTTPS, lifecycle, `prevent_destroy`) và README.
- [x] 2. `bootstrap/`: hậu tố ngẫu nhiên, state bucket, budget hằng tháng không tính credit, lock file cho `windows_amd64` và `linux_amd64`, test.
- [x] 3. Quy trình giao hàng: `.github/workflows/ci.yml` (job `checks`, Action pin theo commit SHA), `.github/pull_request_template.md`, script tạo issue cho Task 2-17.
- [x] 4. Tài liệu Task 2: ADR 0002 (S3 backend với `use_lockfile`), ADR 0007 (ngoại lệ Checkov), comment trong `.checkov.yaml`, runbook (bootstrap và migrate state), learning note và khung evidence.
- [x] 4b. Bổ sung test theo QA review Task 2 (R2-06 tên bucket, R2-07 thông báo budget); tester PASS ngày 2026-12-21 (`docs/qa/review-task-02.md` mục 9).

## Task 3: network phần 1 và root `envs/dev`

- [x] 5. `modules/network`: VPC, Internet Gateway, public subnet theo AZ, route table public, khóa default security group, test và README.
- [x] 6. Root `envs/dev`: backend `s3` có `use_lockfile`, provider có `default_tags`, tfvars theo bảng IP, lock file cho 2 nền tảng, test; thêm `CKV2_AWS_11` vào ADR 0007; learning note và khung evidence.

## Task 4: network phần 2

- [x] 7. `modules/network`: private subnet, NAT Gateway (1 NAT dùng chung hoặc mỗi AZ 1 NAT), route table private, S3 gateway endpoint, test cho cả 2 kiểu NAT.
- [x] 8. Nối private network vào `envs/dev` (1 NAT), ADR 0003, learning note và khung evidence. Tester PASS ngày 2026-12-22 (`docs/qa/review-task-04.md` mục 9).

## Task 5: security groups

- [x] 9. `modules/security`: SG cho ALB và app, mỗi rule là một resource, không có SSH, test.
- [x] 10. Nối security groups vào `envs/dev`, thêm `CKV_AWS_260` vào ADR 0007, learning note và khung evidence; `scripts/check.ps1` chạy đủ mọi bước và pass. Tester PASS ngày 2026-12-22 (`docs/qa/review-task-05.md`).

## Task 6-15

Mỗi task có backlog `docs/backlog/task-NN.md`, code và test viết trước, learning note, khung evidence, và QA review `docs/qa/review-task-NN.md` với kết luận PASS (ngày 2026-12-22).

- [x] 11. Task 6: `modules/alb` (ALB, listener HTTP, target group), nối vào `envs/dev`.
- [x] 12. Task 7: app Node.js 24 trong `app/` (test bằng `node --test`), `modules/release` (version là hash nội dung, artifact trong S3), artifacts bucket trong bootstrap, ADR 0004.
- [x] 13. Task 8: `modules/app-iam` (role EC2 quyền tối thiểu, instance profile, permissions boundary).
- [x] 14. Task 9: `modules/compute` (launch template IMDSv2, Auto Scaling Group trong private subnet), Session Manager.
- [x] 15. Task 10: target tracking, instance refresh, 3 bài diễn tập và mẫu postmortem trong runbook.
- [x] 16. Task 11: `envs/prod` từ cùng module (NAT mỗi AZ, deletion protection), bước so sánh dev và prod trong `scripts/check.ps1`, runbook "Tear down prod".
- [x] 17. Task 12: `modules/monitoring` (4 alarm), SNS topic có key KMS trong bootstrap, cost allocation tag sau công tắc, ADR 0008.
- [x] 18. Task 13: OIDC provider, role plan chỉ đọc, job `plan` cho pull request, ADR 0005.
- [x] 19. Task 14: role deploy cho dev và prod có permissions boundary, `cd.yml` (`deploy-dev`, `plan-prod`, `deploy-prod` chờ duyệt), plan prod được mã hóa, ADR 0006. QA vòng 2 PASS.
- [x] 20. Task 15: `drift.yml` (plan hằng ngày, mở hoặc cập nhật issue), runbook "Handling drift", ADR 0009.

## Task 16: tài liệu, bằng chứng, dọn dẹp

- [x] 21. Bước `markdown links` trong `scripts/check.ps1` (kiểm mọi link tương đối trong file `.md` Git đang theo dõi).
- [x] 22. Sửa các phát hiện minor của QA Task 15 (lịch drift `17 1 * * *`, `--max-items`) và các dòng lệch với code trong backlog và evidence Task 10, 13, 15.
- [x] 23. Runbook "Rollback (Task 16)" và mục xóa key KMS; rà lại mọi ADR và ADR 0007; `docs/cost-estimate.md` mục 2-7.
- [x] 24. README (link evidence cho 10 vấn đề, roadmap, trạng thái, mục Documentation), `docs/architecture.md`, learning note Task 16.
- [x] 25. Evidence Task 16 (bảng các bước của bạn theo thứ tự, kiểm dọn dẹp) và QA review Task 16: tester PASS ngày 2026-12-22 (`docs/qa/review-task-16.md`); các phát hiện R16-01 đến R16-09 đã sửa trong cùng task.
