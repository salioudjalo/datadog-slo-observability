# Alert tiers
#   P1 = page now       : users are being hurt right now, or the budget will be gone in hours
#   P2 = chat, same day : degraded, investigate soon
#   P3 = ticket         : budget is being consumed, plan the work
#
# Principles: alert on symptoms (errors, latency, burn rate), not causes (CPU %);
# every alert links to a runbook; every monitor is tagged with its severity.

# ---------------- P1: fast burn (14.4x over 1h, confirmed over 5m) ----------------
# 14.4x burn consumes 2% of a 30-day budget in one hour.
resource "datadog_monitor" "availability_burn_fast" {
  name     = "[P1][${var.service}] Availability SLO: fast burn (14.4x, 1h/5m)"
  type     = "slo alert"
  priority = 1
  tags     = concat(local.common_tags, ["severity:p1", "slo:availability"])

  query = "burn_rate(\"${datadog_service_level_objective.availability.id}\").over(\"30d\").long_window(\"1h\").short_window(\"5m\") > 14.4"

  monitor_thresholds {
    critical = 14.4
  }

  message = <<-EOT
    {{#is_alert}}
    The availability error budget of **${var.service}** is burning 14.4x too fast (2% of the 30-day budget per hour).
    Users are seeing 5xx errors now.
    {{/is_alert}}
    {{#is_recovery}}Burn rate is back under the threshold.{{/is_recovery}}

    Runbook: ${var.runbook_base_url}/slo-burn-rate-response.md
    Dashboard: https://app.datadoghq.eu/dashboard/lists?q=${var.service}

    ${local.p1_handle}
  EOT

  include_tags = true
}

# ---------------- P1: slow burn (6x over 6h, confirmed over 30m) ----------------
# 6x burn consumes 5% of the 30-day budget in six hours.
resource "datadog_monitor" "availability_burn_slow" {
  name     = "[P1][${var.service}] Availability SLO: slow burn (6x, 6h/30m)"
  type     = "slo alert"
  priority = 1
  tags     = concat(local.common_tags, ["severity:p1", "slo:availability"])

  query = "burn_rate(\"${datadog_service_level_objective.availability.id}\").over(\"30d\").long_window(\"6h\").short_window(\"30m\") > 6"

  monitor_thresholds {
    critical = 6
  }

  message = <<-EOT
    {{#is_alert}}
    The availability error budget of **${var.service}** is burning 6x too fast (5% of the budget in 6 hours).
    A low-grade problem has been running for hours.
    {{/is_alert}}
    {{#is_recovery}}Burn rate is back under the threshold.{{/is_recovery}}

    Runbook: ${var.runbook_base_url}/slo-burn-rate-response.md

    ${local.p1_handle}
  EOT

  include_tags = true
}

# ---------------- P3: half of the budget is gone ----------------
resource "datadog_monitor" "availability_budget_half" {
  name     = "[P3][${var.service}] Availability SLO: 50% of error budget consumed"
  type     = "slo alert"
  priority = 3
  tags     = concat(local.common_tags, ["severity:p3", "slo:availability"])

  query = "error_budget(\"${datadog_service_level_objective.availability.id}\").over(\"30d\") > 50"

  monitor_thresholds {
    critical = 50
  }

  message = <<-EOT
    {{#is_alert}}
    More than 50% of the 30-day error budget of **${var.service}** is consumed.
    Time to prioritise reliability work over feature work (see error budget policy).
    {{/is_alert}}
    {{#is_recovery}}Error budget consumption dropped back under 50%.{{/is_recovery}}

    Runbook: ${var.runbook_base_url}/slo-burn-rate-response.md

    ${local.p3_handle}
  EOT

  include_tags = true
}

# ---------------- P2: latency (also feeds the latency SLO) ----------------
resource "datadog_monitor" "latency_p99" {
  name     = "[P2][${var.service}] p99 latency above ${var.latency_p99_threshold_seconds * 1000}ms"
  type     = "query alert"
  priority = 2
  tags     = concat(local.common_tags, ["severity:p2", "slo:latency"])

  query = "percentile(last_5m):p99:trace.fastapi.request{${local.scope}} > ${var.latency_p99_threshold_seconds}"

  monitor_thresholds {
    critical = var.latency_p99_threshold_seconds
  }

  notify_no_data      = false
  require_full_window = false

  message = <<-EOT
    {{#is_alert}}
    p99 latency of **${var.service}** is above ${var.latency_p99_threshold_seconds * 1000}ms over the last 5 minutes.
    {{/is_alert}}
    {{#is_recovery}}p99 latency is back under the threshold.{{/is_recovery}}

    Runbook: ${var.runbook_base_url}/high-api-latency-triage.md

    ${local.p2_handle}
  EOT

  include_tags = true
}

# ---------------- P2: error log spike (independent signal from the logs pipeline) ----------------
resource "datadog_monitor" "error_logs_spike" {
  name     = "[P2][${var.service}] Error log spike"
  type     = "log alert"
  priority = 2
  tags     = concat(local.common_tags, ["severity:p2", "signal:logs"])

  query = "logs(\"service:${var.service} env:${var.env} status:error\").index(\"*\").rollup(\"count\").last(\"5m\") > 20"

  monitor_thresholds {
    critical = 20
  }

  message = <<-EOT
    {{#is_alert}}
    More than 20 error logs in 5 minutes for **${var.service}**.
    {{/is_alert}}
    {{#is_recovery}}Error log volume is back to normal.{{/is_recovery}}

    Runbook: ${var.runbook_base_url}/slo-burn-rate-response.md

    ${local.p2_handle}
  EOT

  include_tags = true
}

# ---------------- P2: total silence (a dead service produces no errors to burn budget) ----------------
resource "datadog_monitor" "no_traffic" {
  name     = "[P2][${var.service}] No traffic for 10 minutes"
  type     = "query alert"
  priority = 2
  tags     = concat(local.common_tags, ["severity:p2", "signal:traffic"])

  query = "sum(last_10m):${local.hits_query} < 1"

  monitor_thresholds {
    critical = 1
  }

  notify_no_data    = true
  no_data_timeframe = 20

  message = <<-EOT
    {{#is_alert}}
    **${var.service}** received no requests in the last 10 minutes. It may be down or unreachable.
    {{/is_alert}}
    {{#is_no_data}}No data at all from **${var.service}**: check the agent and the pods.{{/is_no_data}}
    {{#is_recovery}}Traffic is back.{{/is_recovery}}

    Runbook: ${var.runbook_base_url}/slo-burn-rate-response.md

    ${local.p2_handle}
  EOT

  include_tags = true
}

# ---------------- P1: 5xx rate (symptom, fast; independent of SLO window lag) ----------------
# Measured: the SLO fast-burn alert took ~15 min on a total outage, so we page on the symptom too.
resource "datadog_monitor" "error_rate_5xx" {
  name     = "[P1][${var.service}] 5xx error rate above 5% (5m)"
  type     = "query alert"
  priority = 1
  tags     = concat(local.common_tags, ["severity:p1", "signal:symptom"])

  query = "sum(last_5m):${local.errors_query} / ${local.hits_query} > 0.05"

  monitor_thresholds {
    critical = 0.05
  }

  notify_no_data      = false
  require_full_window = false

  message = <<-EOT
    {{#is_alert}}
    More than 5% of requests to **${var.service}** returned 5xx over the last 5 minutes. Users are affected now.
    {{/is_alert}}
    {{#is_recovery}}5xx rate is back under 5%.{{/is_recovery}}

    Runbook: ${var.runbook_base_url}/slo-burn-rate-response.md
    Dashboard: https://app.datadoghq.eu/dashboard/lists?q=${var.service}

    ${local.p1_handle}
  EOT

  include_tags = true
}
