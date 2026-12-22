# Tasks: phần việc của agent trong Task 2-5

File này theo dõi phần việc agent tự làm được (không cần AWS credential, không cần GitHub) của Task 2, 3, 4 và 5 trong `docs/plan.md`. Một ô chỉ được đánh dấu khi `scripts/check.ps1` đã chạy pass với thay đổi đó.

Các bước cần bạn làm (apply, migrate state, demo lock, tạo issue, ruleset, push) nằm ở mục "Bạn cần làm" trong `docs/learning/task-NN.md` và khung bằng chứng `docs/evidence/task-NN.md`.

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
