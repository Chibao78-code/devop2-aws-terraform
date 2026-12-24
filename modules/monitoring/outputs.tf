output "alarm_names" {
  description = "Names of the four alarms, keyed by low_healthy_hosts, target_5xx, elb_5xx and cpu_high."
  value       = { for k, a in aws_cloudwatch_metric_alarm.this : k => a.alarm_name }
}

output "alarms" {
  description = "Metric, dimensions, comparison, threshold, missing data rule and actions of each alarm, read from the alarms, so that root module tests can check the wiring. Keyed like alarm_names."
  value = {
    for k, a in aws_cloudwatch_metric_alarm.this : k => {
      namespace           = a.namespace
      metric_name         = a.metric_name
      dimensions          = a.dimensions
      comparison_operator = a.comparison_operator
      threshold           = a.threshold
      treat_missing_data  = a.treat_missing_data
      alarm_actions       = a.alarm_actions
      ok_actions          = a.ok_actions
    }
  }
}
