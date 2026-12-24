variable "name_prefix" {
  type        = string
  description = "Prefix for the alarm names, for example devop2-dev. The alarms are <name_prefix>-low-healthy-hosts, -target-5xx, -elb-5xx and -cpu-high."

  validation {
    condition     = can(regex("^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?$", var.name_prefix))
    error_message = "name_prefix must be letters, digits and hyphens, and must not start or end with a hyphen."
  }
}

variable "alarm_topic_arn" {
  type        = string
  description = "ARN of the SNS topic that receives the ALARM and OK notifications of every alarm."

  validation {
    condition     = can(regex("^arn:[a-z-]+:sns:[a-z0-9-]+:[0-9]{12}:[A-Za-z0-9_-]{1,256}$", var.alarm_topic_arn))
    error_message = "alarm_topic_arn must be the ARN of a standard SNS topic, arn:<partition>:sns:<region>:<account>:<name>."
  }
}

variable "alb_arn_suffix" {
  type        = string
  description = "Last part of the load balancer ARN, app/<name>/<id>: the LoadBalancer dimension of the AWS/ApplicationELB metrics (output alb_arn_suffix of modules/alb)."

  validation {
    condition     = can(regex("^app/[A-Za-z0-9-]+/[0-9a-f]+$", var.alb_arn_suffix))
    error_message = "alb_arn_suffix must be app/<name>/<id>, the last part of the load balancer ARN, not the whole ARN."
  }
}

variable "target_group_arn_suffix" {
  type        = string
  description = "Last part of the target group ARN, targetgroup/<name>/<id>: the TargetGroup dimension of the AWS/ApplicationELB metrics (output target_group_arn_suffix of modules/alb)."

  validation {
    condition     = can(regex("^targetgroup/[A-Za-z0-9-]+/[0-9a-f]+$", var.target_group_arn_suffix))
    error_message = "target_group_arn_suffix must be targetgroup/<name>/<id>, the last part of the target group ARN."
  }
}

variable "asg_name" {
  type        = string
  description = "Name of the Auto Scaling Group: the AutoScalingGroupName dimension of the AWS/EC2 metrics (output asg_name of modules/compute)."

  validation {
    condition     = length(var.asg_name) > 0
    error_message = "asg_name must not be empty."
  }
}

variable "min_healthy_hosts" {
  type        = number
  description = "Smallest number of healthy targets that the environment must keep, normally min_size of the Auto Scaling Group. The low-healthy-hosts alarm fires when fewer targets than this pass the health check."

  validation {
    condition     = var.min_healthy_hosts >= 1 && floor(var.min_healthy_hosts) == var.min_healthy_hosts
    error_message = "min_healthy_hosts must be a whole number of at least 1."
  }
}

variable "low_healthy_hosts_evaluation_periods" {
  type        = number
  description = "Number of periods in a row with fewer than min_healthy_hosts healthy targets before the low-healthy-hosts alarm fires."
  default     = 2

  validation {
    condition     = var.low_healthy_hosts_evaluation_periods >= 1 && floor(var.low_healthy_hosts_evaluation_periods) == var.low_healthy_hosts_evaluation_periods
    error_message = "low_healthy_hosts_evaluation_periods must be a whole number of at least 1."
  }
}

variable "target_5xx_threshold" {
  type        = number
  description = "Number of HTTP 5XX responses from the targets in one period that starts the target-5xx alarm."
  default     = 5

  validation {
    condition     = var.target_5xx_threshold >= 1 && floor(var.target_5xx_threshold) == var.target_5xx_threshold
    error_message = "target_5xx_threshold must be a whole number of at least 1."
  }
}

variable "elb_5xx_threshold" {
  type        = number
  description = "Number of HTTP 5XX responses from the load balancer itself in one period that starts the elb-5xx alarm."
  default     = 5

  validation {
    condition     = var.elb_5xx_threshold >= 1 && floor(var.elb_5xx_threshold) == var.elb_5xx_threshold
    error_message = "elb_5xx_threshold must be a whole number of at least 1."
  }
}

variable "error_5xx_evaluation_periods" {
  type        = number
  description = "Number of periods in a row at or above the 5XX threshold before the target-5xx or elb-5xx alarm fires."
  default     = 1

  validation {
    condition     = var.error_5xx_evaluation_periods >= 1 && floor(var.error_5xx_evaluation_periods) == var.error_5xx_evaluation_periods
    error_message = "error_5xx_evaluation_periods must be a whole number of at least 1."
  }
}

variable "alb_period_seconds" {
  type        = number
  description = "Length in seconds of one period of the three load balancer alarms. The load balancer sends its metrics every 60 seconds."
  default     = 60

  validation {
    # A standard resolution alarm takes a period that is a multiple of 60
    # seconds (PutMetricAlarm API, Period).
    condition     = var.alb_period_seconds >= 60 && var.alb_period_seconds % 60 == 0
    error_message = "alb_period_seconds must be a multiple of 60, at least 60."
  }
}

variable "cpu_high_threshold_percent" {
  type        = number
  description = "Average CPU utilization of the group, in percent, that starts the cpu-high alarm."
  default     = 80

  validation {
    condition     = var.cpu_high_threshold_percent > 0 && var.cpu_high_threshold_percent <= 100
    error_message = "cpu_high_threshold_percent must be greater than 0 and at most 100."
  }
}

variable "cpu_period_seconds" {
  type        = number
  description = "Length in seconds of one period of the cpu-high alarm. Basic monitoring sends EC2 metrics every 300 seconds."
  default     = 300

  validation {
    # A shorter period than the 5-minute basic monitoring interval would see
    # empty periods.
    condition     = var.cpu_period_seconds >= 300 && var.cpu_period_seconds % 60 == 0
    error_message = "cpu_period_seconds must be a multiple of 60, at least 300 (the basic monitoring interval)."
  }
}

variable "cpu_evaluation_periods" {
  type        = number
  description = "Number of periods in a row at or above the CPU threshold before the cpu-high alarm fires."
  default     = 2

  validation {
    condition     = var.cpu_evaluation_periods >= 1 && floor(var.cpu_evaluation_periods) == var.cpu_evaluation_periods
    error_message = "cpu_evaluation_periods must be a whole number of at least 1."
  }
}
