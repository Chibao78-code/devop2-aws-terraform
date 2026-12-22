# Task 10: Scaling, self-healing and zero-downtime deploys

Milestone: M3 Application tier

## User story

As a DevOps engineer, I want the group to scale on request load, replace a failed instance by itself and roll out a new release one instance at a time behind the load balancer, so that traffic spikes, instance failures and deploys do not take the site down.

## Business problem

- Problem 1: one server or one AZ failure takes the site down. Drill: terminate an instance with the AWS CLI or in the EC2 console; the site keeps answering from the other AZ, and the group replaces the instance.
- Problem 2: traffic spikes overload the server. A target tracking policy on `ALBRequestCountPerTarget` adds instances when the requests per instance rise, and removes them when the load is gone. A k6 load test shows both.
- Problem 3: deployments cause downtime. An instance refresh with 100% minimum and 200% maximum healthy starts each new instance before it stops an old one. k6 reports 0% failed requests during a deploy.

## Scope

- `modules/compute`:
  - `aws_autoscaling_policy` with `policy_type = "TargetTrackingScaling"` and a `target_tracking_configuration`:
    - `predefined_metric_specification` with `predefined_metric_type = "ALBRequestCountPerTarget"` and `resource_label = "<alb_arn_suffix>/<target_group_arn_suffix>"`: the final parts of the load balancer ARN and the target group ARN, joined with a slash (provider documentation of `aws_autoscaling_policy`, v6.75.0). Both suffixes are outputs of Task 06.
    - `target_value` from a new input: requests per instance per minute. For throughput metrics, the target value is the average throughput of one instance over one minute ([AWS docs](https://docs.aws.amazon.com/autoscaling/ec2/userguide/as-scaling-target-tracking.html)).
  - New inputs: `alb_arn_suffix`, `target_group_arn_suffix`, and the scaling target with its unit in the name.
  - An `instance_refresh` block in the group: `strategy = "Rolling"`, and `preferences` with `min_healthy_percentage = 100` and `max_healthy_percentage = 200`. With 100% minimum, the group launches new instances before it terminates old ones, and the maximum may be at most 100 above the minimum ([AWS docs](https://docs.aws.amazon.com/autoscaling/ec2/userguide/instance-refresh-overview.html)). `skip_matching` stays `false`, because skip matching does not detect code that user data deploys (same page).
  - The group's default instance warmup: `default_instance_warmup = var.instance_warmup_seconds` (`modules/compute/main.tf:151`). The input `instance_warmup_seconds` defaults to 240 seconds and accepts a whole number from 30 to 900 (`modules/compute/variables.tf:117-132`); `docs/runbook.md`, "Incident drills (Task 10)", drill 3, uses the same 240 seconds. The instance refresh gets the same value as `instance_warmup` (`modules/compute/main.tf:184`), and the scaling policy sets no warmup of its own (`aws_autoscaling_policy.this` in the same file has no `estimated_instance_warmup`), so scaling and the instance refresh use one value. AWS recommends setting the default instance warmup ([CreateAutoScalingGroup](https://docs.aws.amazon.com/autoscaling/ec2/APIReference/API_CreateAutoScalingGroup.html)). The health check grace period is a separate input from Task 09: `health_check_grace_period_seconds`, default 300 seconds, a whole number from 60 to 1800 (`modules/compute/variables.tf:168-183`), set as `health_check_grace_period` (`modules/compute/main.tf:144`).
  - How a deploy happens: a change in `app/` gives a new version (Task 07), so the artifact key and `APP_VERSION` in the user data change. AWS creates a new launch template version, and because the group uses `latest_version` (Task 09), the change starts an instance refresh. Terraform does not wait for the refresh to finish (provider documentation of `aws_autoscaling_group`, v6.75.0).
  - Why the deploy loses no request: the old instance leaves the target group and drains for 30 seconds (Task 06); systemd sends SIGTERM when the instance shuts down, and the app finishes its requests (Task 07); the app keeps idle connections open longer than the load balancer idle timeout, which avoids HTTP 502 errors (Tasks 06 and 07). Whether the group waits for the deregistration delay before it terminates an instance: to verify in the EC2 Auto Scaling documentation on Elastic Load Balancing.
- Root `envs/dev`: the scaling target 60 requests per instance per minute (`docs/conventions.md`, "Environments and IP plan") in `terraform.tfvars`, and the two ARN suffixes from `module.alb`.
- `scripts/loadtest.js`, a k6 script:
  - ASCII only, LF line endings.
  - The base URL comes from an environment variable that k6 passes in with `-e` (for example `BASE_URL`; exact k6 option to verify), never from a hard-coded DNS name.
  - A fixed request rate (k6 executor to verify in the k6 documentation). Assumption: two profiles chosen by an environment variable. "scale": about 5 requests per second for at least 10 minutes, which is 300 requests per minute, more than 2 instances x 60, then a stop. "deploy": a steady low rate for as long as the instance refresh takes.
  - A check that every response has status 200, and a threshold on `http_req_failed` that fails the run when any request fails (threshold syntax to verify), so that the exit code of k6 shows the result of the deploy drill.
  - `scripts/check.ps1` does not run k6. The engineer runs the script first, during the drills.
- `docs/runbook.md`, section "Incident drills (Task 10)":
  - Every AWS CLI command in the section passes `--region ap-southeast-1`, so it works even when the profile has no Region.
  - Before the drills: check the vCPU quota `L-1216C47A`, because an instance refresh with 200% maximum can double the number of instances.
  - Drill 1, instance failure: send one request per second; terminate one instance with one of two methods. Both are valid drills; they test different paths and expect different results, so the engineer records which method was used:
    - Method A, AWS CLI: `aws autoscaling terminate-instance-in-auto-scaling-group --instance-id <instance-id> --no-should-decrement-desired-capacity --region ap-southeast-1`. `--no-should-decrement-desired-capacity` keeps the desired capacity at 2, so the group launches a replacement ([AWS CLI reference](https://docs.aws.amazon.com/cli/latest/reference/autoscaling/terminate-instance-in-auto-scaling-group.html)). This is a planned removal through the Auto Scaling API: the group deregisters the instance and waits for the deregistration delay (30 seconds) before it stops it. Expected: 0 or very few failed requests. The AWS documentation states the wait for scale-in events and does not name this API call, so the evidence records whether the target went `draining` before the instance stopped.
    - Method B, EC2 console: **Instances**, select the instance, **Instance state**, **Terminate (delete) instance**. This is a crash from the point of view of the group and the load balancer: the load balancer keeps sending requests to the instance until 2 health checks fail (about 20 seconds with the settings of `modules/alb`). Expected: a few failed requests.
    - With either method: record, in UTC, the termination, the target leaving (`draining` or `unhealthy`), the start of the replacement, and the time when the target group has 2 healthy targets again; count the failed requests. The engineer may run both methods one after the other, after 2 healthy targets are back.
  - Drill 2, scale out and in: run the "scale" profile; watch the desired capacity, the activity history of the group and the `RequestCountPerTarget` metric; after the run, wait for the scale-in. Target tracking scales in more gradually than it scales out ([AWS docs](https://docs.aws.amazon.com/autoscaling/ec2/userguide/as-scaling-target-tracking.html)).
  - Drill 3, deploy under load: make the harmless change in `app/` that the learning note gives; start the "deploy" profile; plan and apply; follow the instance refresh in the console until it is Successful; check that every instance reports the new version; revert the change.
  - A postmortem template, blameless: Summary; Impact (duration, failed requests); Timeline, with the time zone; Detection; Root cause (for a drill: the injected fault); Resolution and recovery; What went well; What went wrong; Action items, each with an owner and a due date.
- Learning note: target tracking and the alarms that AWS manages for it; instance warmup and the health check grace period; how an instance refresh replaces instances with 100% and 200%; why deregistration delay, graceful shutdown and keep-alive together give 0% failed requests; how to read a k6 summary.

## Out of scope

- Step, scheduled and predictive scaling.
- prod values: target 500 and maximum 6 (Task 11).
- CloudWatch alarms and email (Task 12). The instance refresh options `auto_rollback` and `alarm_specification` need those alarms; they are a possible extension.
- Running k6 in CI.
- A drill that takes down a whole AZ.

## Acceptance criteria

- [ ] `terraform test` in `modules/compute` (mock provider): there is one scaling policy of type `TargetTrackingScaling`, with the predefined metric `ALBRequestCountPerTarget`, `resource_label` equal to `<alb_arn_suffix>/<target_group_arn_suffix>` from the inputs, and `target_value` from the input.
- [ ] `terraform test` in `modules/compute`: the group has an `instance_refresh` block with strategy `Rolling`, `min_healthy_percentage = 100` and `max_healthy_percentage = 200`, and `skip_matching` is not `true`.
- [ ] `terraform test` in `modules/compute`: a different `artifact_key` gives different user data, which is the change that makes AWS create a new launch template version.
- [ ] `terraform test` in `envs/dev`: the scaling target is 60.
- [ ] `scripts/loadtest.js` is ASCII only, uses LF line endings, and reads the base URL from an environment variable.
- [ ] `docs/runbook.md` has the section "Incident drills (Task 10)" with the quota check, the three drills and the postmortem template.
- [ ] Drill 1: after the engineer terminates an instance with the AWS CLI (method A, `terminate-instance-in-auto-scaling-group` with `--no-should-decrement-desired-capacity`) or in the EC2 console (method B), the site keeps answering, the group launches a replacement without a manual step, and the target group returns to 2 healthy targets. The evidence records the method used and the number of failed requests (expected: 0 or very few with method A, a few with method B).
- [ ] Drill 2: the k6 "scale" run raises the desired capacity above 2, and after the run the group scales back in to 2. The activity history of the group shows both.
- [ ] Drill 3: during the instance refresh, k6 reports `http_req_failed` of 0.00%, and every instance then reports the new version.
- [ ] A postmortem for drill 1 is written in `docs/evidence/task-10.md` with the template from the runbook, and it names the method used.
- [ ] Checkov reports no failed check.
- [ ] At the end of the session, the engineer runs `terraform destroy` in `envs/dev`, and no instance with the tag `Project = devop2` is left running.

## Definition of Done

- [ ] Tests were written first, and they pass.
- [ ] `scripts/check.ps1` passes.
- [ ] CI is green on the pull request.
- [ ] The learning note `docs/learning/task-NN.md` is written.
- [ ] Evidence is saved in `docs/evidence/task-NN.md`.
- [ ] An ADR is added in `docs/adr/` when a design decision was made.
- [ ] The pull request is reviewed and merged.
- [ ] Billable resources are destroyed at the end of the session.

## Dependencies

- Task 06: the outputs `alb_arn_suffix` and `target_group_arn_suffix`, and a deregistration delay of 30 seconds.
- Task 07: graceful shutdown and a keep-alive timeout longer than the load balancer idle timeout.
- Task 09: the group, which uses the `latest_version` of the launch template and ELB health checks.
- The engineer's steps come after the code of all tasks, in task order, on the branch of this task. The three drills need one session of about 2 hours (assumption).
- k6 is installed on the engineer's machine: `winget install k6 --source winget` ([k6 docs](https://grafana.com/docs/k6/latest/set-up/install-k6/)).
- The vCPU quota `L-1216C47A` allows the maximum size during a refresh: up to 8 t3.micro instances (t3.micro vCPU count to verify). Below 16 vCPUs, ask for an increase first (Task 01).
- The AWS CLI is signed in, and `AWS_PROFILE` is set in the terminal.

## Estimate

4-6 hours

## Cost

- Prices from `docs/cost-estimate.md`, section 1 (`ap-southeast-1`, on-demand, checked 2026-12-17): t3.micro 0.0132 USD per hour; EBS gp3 0.096 USD per GB-month; load balancer 0.008 USD per LCU-hour.
- dev with 2 instances costs about 0.128 USD per hour (Task 09). Each extra instance adds 0.0132 USD per hour plus about 0.001 USD per hour for an 8 GB volume. With 4 instances: about 0.156 USD per hour.
- An instance refresh can run up to twice the desired capacity for a short time (200% maximum).
- The k6 traffic adds LCU charges on the load balancer; the amount for a few thousand requests is to verify in Cost Explorer after the session.
- A drill session of 2 hours costs about 0.3 USD. Destroy `envs/dev` at the end of the session.
