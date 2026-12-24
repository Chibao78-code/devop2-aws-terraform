# Checks that the dev root finds the alert topic of bootstrap/ by name and
# passes the monitoring module the topic, the load balancer and target group
# suffixes of module.alb and the group name of module.compute (Task 12). The
# AWS provider is mocked and override_data replaces the topic, the SSM
# parameters and the AMI, so no credentials are needed.
#
# 123456789012 is the example account ID of the AWS documentation, not a real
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

  # Under command = apply the provider checks the ARNs that the listener and
  # the group receive, and the launch template ID that the group receives.
  mock_resource "aws_lb" {
    defaults = {
      arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:loadbalancer/app/devop2-dev-alb/0123456789abcdef"
      arn_suffix = "app/devop2-dev-alb/0123456789abcdef"
    }
  }

  mock_resource "aws_lb_target_group" {
    defaults = {
      arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:targetgroup/devop2-dev-app/fedcba9876543210"
      arn_suffix = "targetgroup/devop2-dev-app/fedcba9876543210"
    }
  }

  mock_resource "aws_launch_template" {
    defaults = {
      id             = "lt-0123456789abcdef0"
      latest_version = 1
    }
  }
}

# Task 14: the app-iam module checks that it gets a policy ARN as its
# permissions boundary.
override_data {
  target = data.aws_iam_policy.workload_boundary
  values = {
    arn = "arn:aws:iam::123456789012:policy/devop2-workload-boundary"
  }
}

# The alarms notify the topic that bootstrap/ creates. Its ARN contains the
# account ID, so the root reads it by name.
override_data {
  target = data.aws_sns_topic.alerts
  values = {
    arn = "arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts"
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

run "dev_alarms_names_and_topic" {
  command = plan

  assert {
    condition     = data.aws_sns_topic.alerts.name == "devop2-alerts"
    error_message = "The dev root must read the topic devop2-alerts that bootstrap/ creates."
  }

  assert {
    condition = output.alarm_names == {
      low_healthy_hosts = "devop2-dev-low-healthy-hosts"
      target_5xx        = "devop2-dev-target-5xx"
      elb_5xx           = "devop2-dev-elb-5xx"
      cpu_high          = "devop2-dev-cpu-high"
    }
    error_message = "The root must output the four alarm names of the monitoring module, all starting with devop2-dev-."
  }

  assert {
    condition = alltrue([
      for a in module.monitoring.alarms :
      a.alarm_actions == toset(["arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts"]) &&
      a.ok_actions == toset(["arn:aws:sns:ap-southeast-1:123456789012:devop2-alerts"])
    ])
    error_message = "Every alarm must send ALARM and OK to the topic read by name."
  }

  # The site needs at least asg_min_size healthy targets; fewer is the
  # capacity loss that customers notice.
  assert {
    condition = (
      module.monitoring.alarms["low_healthy_hosts"].metric_name == "HealthyHostCount" &&
      module.monitoring.alarms["low_healthy_hosts"].comparison_operator == "LessThanThreshold" &&
      module.monitoring.alarms["low_healthy_hosts"].threshold == var.asg_min_size &&
      module.monitoring.alarms["low_healthy_hosts"].threshold == 2
    )
    error_message = "The low-healthy-hosts alarm of dev must fire below asg_min_size (2) healthy targets."
  }
}

# Another minimum size, so a threshold written into main.tf by hand fails.
run "healthy_host_minimum_follows_asg_min_size" {
  command = plan

  variables {
    asg_min_size = 3
    asg_max_size = 6
  }

  assert {
    condition     = module.monitoring.alarms["low_healthy_hosts"].threshold == 3 && module.compute.min_size == 3
    error_message = "The root must pass var.asg_min_size to the monitoring module as min_healthy_hosts."
  }
}

# The suffixes are unknown under plan, so this run uses command = apply and
# compares the mock values.
run "dev_alarms_watch_this_load_balancer_and_group" {
  command = apply

  assert {
    condition = (
      module.monitoring.alarms["low_healthy_hosts"].dimensions["LoadBalancer"] == module.alb.alb_arn_suffix &&
      module.monitoring.alarms["low_healthy_hosts"].dimensions["TargetGroup"] == module.alb.target_group_arn_suffix &&
      module.monitoring.alarms["target_5xx"].dimensions["TargetGroup"] == "targetgroup/devop2-dev-app/fedcba9876543210" &&
      module.monitoring.alarms["elb_5xx"].dimensions["LoadBalancer"] == "app/devop2-dev-alb/0123456789abcdef"
    )
    error_message = "The load balancer alarms must use the ARN suffixes of module.alb."
  }

  assert {
    condition     = module.monitoring.alarms["cpu_high"].dimensions["AutoScalingGroupName"] == module.compute.asg_name && module.compute.asg_name == "devop2-dev-app"
    error_message = "The CPU alarm must watch the group of module.compute."
  }
}

# dev uses devop2-dev, so the runs above cannot tell a passed name from a
# hard-coded one. prod (Task 11) reuses these files.
run "root_passes_its_names_to_monitoring_module" {
  command = plan

  variables {
    environment = "prod"
  }

  assert {
    condition     = alltrue([for n in values(output.alarm_names) : startswith(n, "devop2-prod-")])
    error_message = "The dev root must pass local.name_prefix to the monitoring module."
  }

  assert {
    condition     = module.monitoring.alarms["cpu_high"].dimensions["AutoScalingGroupName"] == "devop2-prod-app"
    error_message = "The dev root must pass the group name of module.compute to the monitoring module."
  }
}

# Other suffixes, so a suffix written into main.tf by hand fails.
run "dev_alarms_follow_other_suffixes" {
  command   = apply
  state_key = "other_suffixes"

  override_resource {
    target = module.alb.aws_lb.this
    values = {
      arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:loadbalancer/app/devop2-dev-alb/a1b2c3d4e5f60718"
      arn_suffix = "app/devop2-dev-alb/a1b2c3d4e5f60718"
    }
  }

  override_resource {
    target = module.alb.aws_lb_target_group.app
    values = {
      arn        = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:targetgroup/devop2-dev-app/9f8e7d6c5b4a3921"
      arn_suffix = "targetgroup/devop2-dev-app/9f8e7d6c5b4a3921"
    }
  }

  assert {
    condition = (
      module.monitoring.alarms["target_5xx"].dimensions == tomap({
        LoadBalancer = "app/devop2-dev-alb/a1b2c3d4e5f60718"
        TargetGroup  = "targetgroup/devop2-dev-app/9f8e7d6c5b4a3921"
      }) &&
      module.monitoring.alarms["elb_5xx"].dimensions == tomap({
        LoadBalancer = "app/devop2-dev-alb/a1b2c3d4e5f60718"
      })
    )
    error_message = "The alarms must follow the ARN suffixes of module.alb in every run."
  }
}
