# QA check for the Task 5 review (docs/qa/review-task-05.md). The AWS
# provider is mocked, so no credentials are needed. This file has its own
# state.

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-1"
    }
  }
}

# The load balancer (Task 6) and the launch template (Task 9) read the group
# IDs from the root outputs or from the module. command = apply gives each
# group a mock ID, so a swapped output (alb_sg_id = module.security.app_sg_id)
# fails here; under plan both values are unknown and any wiring would pass.
run "root_outputs_follow_security_module" {
  command = apply

  assert {
    condition = (
      output.alb_sg_id == module.security.alb_sg_id &&
      output.app_sg_id == module.security.app_sg_id &&
      output.alb_sg_id != output.app_sg_id
    )
    error_message = "alb_sg_id and app_sg_id in the dev root must be the load balancer and app group IDs from the security module, not swapped."
  }
}
