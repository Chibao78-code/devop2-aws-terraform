# QA edge cases for the compute module (Task 9 review). The AWS provider is
# mocked, so no credentials are needed. The runs render the boot script with
# the sample values below and check the rendered text, including the full
# systemd unit, and reject values that could break the script or the unit.
#
# 123456789012 is the example account ID of the AWS documentation, not a real
# account.

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "ap-southeast-1"
    }
  }

  mock_data "aws_ami" {
    defaults = {
      architecture     = "x86_64"
      root_device_name = "/dev/xvda"
      block_device_mappings = [
        {
          device_name = "/dev/xvda"
          ebs = {
            delete_on_termination = "true"
            encrypted             = "false"
            iops                  = "3000"
            snapshot_id           = "snap-0123456789abcdef0"
            throughput            = "125"
            volume_size           = "8"
            volume_type           = "gp3"
          }
          no_device    = ""
          virtual_name = ""
        },
      ]
    }
  }

  mock_resource "aws_launch_template" {
    defaults = {
      id             = "lt-0123456789abcdef0"
      latest_version = 3
    }
  }
}

variables {
  name_prefix           = "devop2-test"
  ami_id                = "ami-0123456789abcdef0"
  instance_type         = "t3.micro"
  instance_profile_name = "devop2-test-app"
  app_sg_id             = "sg-0123456789abcdef0"
  private_subnet_ids    = ["subnet-0aaaa1111aaaa1111", "subnet-0bbbb2222bbbb2222"]
  target_group_arn      = "arn:aws:elasticloadbalancing:ap-southeast-1:123456789012:targetgroup/devop2-test-app/fedcba9876543210"
  min_size              = 2
  max_size              = 4
  # Added in Task 10: the inputs of the scaling policy.
  alb_arn_suffix          = "app/devop2-test-alb/0123456789abcdef"
  target_group_arn_suffix = "targetgroup/devop2-test-app/fedcba9876543210"
  requests_per_target     = 60
  artifacts_bucket_name   = "devop2-artifacts-abc123"
  artifact_key            = "app/dev/app-0123456789ab.zip"
  app_version             = "0123456789ab"
  app_port                = 3000
  tags = {
    Project     = "devop2"
    Environment = "test"
  }
}

# The whole unit file, as bash writes it. The heredoc delimiter is quoted
# ('UNIT'), so bash expands nothing inside; templatefile() has already put
# in the port and the version.
run "rendered_unit_file_is_exact" {
  command = plan

  assert {
    condition     = strcontains(output.user_data_script, "cat > /etc/systemd/system/app.service <<'UNIT'\n")
    error_message = "The unit file must be written with a quoted heredoc delimiter, so bash does not expand anything in it."
  }

  assert {
    condition = regex("(?s)<<'UNIT'\n(.*?)\nUNIT\n", output.user_data_script)[0] == chomp(<<-EOT
      [Unit]
      Description=devop2 app
      Wants=network-online.target
      After=network-online.target

      [Service]
      Type=simple
      User=app
      Group=app
      WorkingDirectory=/opt/app/current
      Environment=PORT=3000
      Environment=APP_VERSION=0123456789ab
      ExecStart=/usr/bin/node-24 /opt/app/current/server.js
      Restart=always
      RestartSec=2
      # The app stops within its own deadline (10 seconds, and at the latest 15
      # seconds with its fallback timer), so systemd never needs to kill it.
      TimeoutStopSec=30
      NoNewPrivileges=yes
      ProtectSystem=strict
      ProtectHome=yes
      PrivateTmp=yes
      StandardOutput=journal
      StandardError=journal

      [Install]
      WantedBy=multi-user.target
      EOT
    )
    error_message = "The rendered unit file must be exactly the expected unit, with the port and the version filled in."
  }

  # Nothing in the unit is left for a shell to expand.
  assert {
    condition     = !strcontains(regex("(?s)<<'UNIT'\n(.*?)\nUNIT\n", output.user_data_script)[0], "$")
    error_message = "The rendered unit file must not contain a $ character."
  }
}

# Every template expression is rendered; bash itself uses only $NAME, "$*"
# and $(...) forms, never $${...}.
run "no_unrendered_template_expression" {
  command = plan

  assert {
    condition     = !strcontains(output.user_data_script, "$${") && !strcontains(output.user_data_script, "%%{")
    error_message = "The rendered script must not contain a leftover template expression or directive."
  }
}

# set -euo pipefail comes before the first command, so every step after it
# stops the script on an error. The ERR trap logs the failing line.
run "strict_mode_before_the_first_command" {
  command = plan

  assert {
    condition     = can(regex("^#!/bin/bash\n(#[^\n]*\n)*set -euo pipefail\n", output.user_data_script))
    error_message = "Only the shebang and comments may come before set -euo pipefail."
  }

  assert {
    condition     = strcontains(output.user_data_script, "\ntrap 'log \"failed at line $LINENO\"' ERR\n")
    error_message = "The script must log the failing line through an ERR trap."
  }
}

# The steps run in the order of the backlog: install, user, download, unpack,
# unit, start.
run "boot_steps_in_order" {
  command = plan

  assert {
    condition = can(regex(
      "(?s)\ndnf install -y nodejs24 unzip\n.*\n  useradd --system .*\nuntil aws s3 cp .*\ndone\n.*\nunzip -q -o .*\nchown -R root:root /opt/app\n.*\nln -sfn .*\ncat > /etc/systemd/system/app.service .*\nsystemctl daemon-reload\nsystemctl enable --now app\n",
      output.user_data_script
    ))
    error_message = "The boot steps must run in order: dnf, useradd, the release download loop, unzip, chown, symlink, unit file, daemon-reload, enable --now."
  }

  # The app user cannot log in and has no home directory.
  assert {
    condition     = strcontains(output.user_data_script, "useradd --system --user-group --no-create-home --shell /sbin/nologin app\n")
    error_message = "The app user must be a system user without a home directory or a login shell."
  }
}

# The values sit inside single quotes in the script and on Environment= lines
# of the unit, so a newline, a quote or a command substitution must not pass.
run "rejects_app_version_with_a_newline" {
  command = plan

  variables {
    app_version = "0123456789ab\nExecStartPre=/bin/true"
  }

  expect_failures = [var.app_version]
}

run "rejects_artifact_key_with_command_substitution" {
  command = plan

  variables {
    artifact_key = "app/dev/$(id).zip"
  }

  expect_failures = [var.artifact_key]
}

run "rejects_artifact_key_with_a_newline" {
  command = plan

  variables {
    artifact_key = "app/dev/app.zip\nrm.zip"
  }

  expect_failures = [var.artifact_key]
}

run "rejects_artifact_key_with_a_leading_slash" {
  command = plan

  variables {
    artifact_key = "/app/dev/app-0123456789ab.zip"
  }

  expect_failures = [var.artifact_key]
}

run "rejects_artifact_key_with_an_empty_segment" {
  command = plan

  variables {
    artifact_key = "app//app-0123456789ab.zip"
  }

  expect_failures = [var.artifact_key]
}

run "rejects_bucket_name_with_a_quote" {
  command = plan

  variables {
    artifacts_bucket_name = "devop2'artifacts"
  }

  expect_failures = [var.artifacts_bucket_name]
}

run "rejects_app_port_above_65535" {
  command = plan

  variables {
    app_port = 65536
  }

  expect_failures = [var.app_port]
}

run "accepts_app_port_1024" {
  command = plan

  variables {
    app_port = 1024
  }

  assert {
    condition     = strcontains(output.user_data_script, "\nEnvironment=PORT=1024\n")
    error_message = "Port 1024 must be accepted and reach the unit file."
  }
}

# A Name tag in var.tags must not win over <name_prefix>-app, and the group
# must still carry Name only once.
run "name_tag_in_inputs_is_overridden" {
  command = plan

  variables {
    tags = {
      Project = "devop2"
      Name    = "something-else"
    }
  }

  assert {
    condition     = alltrue([for t in aws_launch_template.this.tag_specifications : t.tags["Name"] == "devop2-test-app"])
    error_message = "Instances and volumes must get Name = <name_prefix>-app even when var.tags has a Name."
  }

  assert {
    condition     = length([for t in aws_autoscaling_group.this.tag : t if t.key == "Name"]) == 1 && one([for t in aws_autoscaling_group.this.tag : t.value if t.key == "Name"]) == "devop2-test-app"
    error_message = "The group must carry exactly one Name tag, <name_prefix>-app."
  }
}

# Without tags the template still names instances and volumes.
run "empty_tags_still_give_the_name_tag" {
  command = plan

  variables {
    tags = {}
  }

  assert {
    condition     = alltrue([for t in aws_launch_template.this.tag_specifications : t.tags == tomap({ Name = "devop2-test-app" })])
    error_message = "With no tags passed in, instances and volumes must get only the Name tag."
  }
}
