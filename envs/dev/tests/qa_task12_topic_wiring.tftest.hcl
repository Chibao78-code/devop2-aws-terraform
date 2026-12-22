# QA test (Task 12): the alarms of the root notify the topic that the data
# source finds, whatever its ARN. The other tests of this folder all use the
# same topic ARN, so an ARN written into main.tf would pass them. The AWS
# provider is mocked and override_data replaces the data sources, so no
# credentials are needed.
#
# 111122223333 is an example account ID of the AWS documentation, not a real
# account.

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-1"
    }
  }

  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }
}

# Task 14: the app-iam module checks that it gets a policy ARN as its
# permissions boundary. 123456789012 is another example account ID of the AWS
# documentation.
override_data {
  target = data.aws_iam_policy.workload_boundary
  values = {
    arn = "arn:aws:iam::123456789012:policy/devop2-workload-boundary"
  }
}

override_data {
  target = data.aws_sns_topic.alerts
  values = {
    arn = "arn:aws:sns:ap-southeast-1:111122223333:devop2-alerts"
  }
}

override_data {
  target = data.aws_ssm_parameter.artifacts_bucket
  values = {
    insecure_value = "devop2-artifacts-abc123"
  }
}

override_data {
  target = data.aws_ssm_parameter.ami
  values = {
    insecure_value = "ami-0123456789abcdef0"
  }
}

override_data {
  target = module.compute.data.aws_ami.this
  values = {
    architecture     = "x86_64"
    root_device_name = "/dev/xvda"
    block_device_mappings = [
      {
        device_name  = "/dev/xvda"
        ebs          = { volume_size = "8", volume_type = "gp3", encrypted = "false", delete_on_termination = "true", iops = "3000", snapshot_id = "snap-0123456789abcdef0", throughput = "125" }
        no_device    = ""
        virtual_name = ""
      },
    ]
  }
}

run "qa_alarms_notify_the_topic_found_by_name" {
  command = plan

  assert {
    condition = alltrue([
      for a in module.monitoring.alarms :
      a.alarm_actions == toset(["arn:aws:sns:ap-southeast-1:111122223333:devop2-alerts"]) &&
      a.ok_actions == toset(["arn:aws:sns:ap-southeast-1:111122223333:devop2-alerts"])
    ])
    error_message = "Every alarm must send ALARM and OK to the ARN of data.aws_sns_topic.alerts, not to a fixed ARN."
  }

  assert {
    condition     = length(module.monitoring.alarms) == 4 && length(output.alarm_names) == 4
    error_message = "The root must create exactly four alarms and output their four names."
  }
}
