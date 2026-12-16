output "availability_slo_id" {
  value = datadog_service_level_objective.availability.id
}

output "latency_slo_id" {
  value = datadog_service_level_objective.latency.id
}

output "dashboard_url" {
  value = "https://app.datadoghq.eu${datadog_dashboard.golden_signals.url}"
}

output "monitor_ids" {
  value = {
    availability_burn_fast   = datadog_monitor.availability_burn_fast.id
    availability_burn_slow   = datadog_monitor.availability_burn_slow.id
    availability_budget_half = datadog_monitor.availability_budget_half.id
    latency_p99              = datadog_monitor.latency_p99.id
    error_logs_spike         = datadog_monitor.error_logs_spike.id
    no_traffic               = datadog_monitor.no_traffic.id
  }
}
