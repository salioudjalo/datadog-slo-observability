# --- SLO 1: availability (metric based) ------------------------------------
# SLI = good requests / valid requests.
# Only 5xx count as bad. A 404 is a client error and does not burn the budget.
# 99.9% over 30 days = ~43 minutes of error budget.
resource "datadog_service_level_objective" "availability" {
  name        = "[${var.service}] Availability ${var.availability_slo_target}% (30d)"
  type        = "metric"
  description = "Share of requests that do not fail with a server error. Owner: SRE. Runbook: slo-burn-rate-response.md"
  tags        = local.common_tags

  query {
    numerator   = "${local.hits_query} - ${local.errors_query}"
    denominator = local.hits_query
  }

  thresholds {
    timeframe = "30d"
    target    = var.availability_slo_target
    warning   = 99.95
  }

  force_delete = true
}

# --- SLO 2: latency (monitor based) ------------------------------------------
# "p99 latency is under the threshold 99% of the time", measured by the latency monitor.
resource "datadog_service_level_objective" "latency" {
  name        = "[${var.service}] p99 latency < ${var.latency_p99_threshold_seconds * 1000}ms (30d)"
  type        = "monitor"
  description = "Share of time the p99 latency monitor is healthy. Owner: SRE. Runbook: high-api-latency-triage.md"
  tags        = local.common_tags

  monitor_ids = [datadog_monitor.latency_p99.id]

  thresholds {
    timeframe = "30d"
    target    = 99.0
    warning   = 99.5
  }

  force_delete = true
}
