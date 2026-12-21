# QA check for the Task 4 review (docs/qa/review-task-04.md). The AWS
# provider is mocked, so no credentials are needed. This file has its own
# state.

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-1"
    }
  }
}

# dev sets single_nat_gateway = true, which is also the module default, so the
# dev inputs alone cannot show that the root passes the value to the module.
# prod (Task 11) reuses these files with single_nat_gateway = false.
run "root_passes_nat_layout_to_module" {
  command = plan

  variables {
    single_nat_gateway = false
  }

  assert {
    condition     = length(module.network.nat_gateway_ids) == 2 && length(output.nat_gateway_ids) == 2
    error_message = "With single_nat_gateway = false the root must create one NAT gateway per Availability Zone, so it must pass single_nat_gateway to the network module."
  }
}
