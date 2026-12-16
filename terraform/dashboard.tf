# One dashboard, laid out the way an on-call engineer reads it: SLOs first
# (are we OK?), then the four golden signals (where is it hurting?).
resource "datadog_dashboard" "golden_signals" {
  title       = "${var.service} - SLOs and golden signals (${var.env})"
  description = "Managed by Terraform. Start with the SLOs, then latency, traffic, errors, saturation."
  layout_type = "ordered"
  tags        = ["team:sre", "service:${var.service}"]

  widget {
    note_definition {
      content          = "**How to read this**: SLOs on top say whether users are fine. Golden signals below say where it hurts. Alert tiers and runbooks: see the repository README."
      background_color = "gray"
      font_size        = "14"
    }
  }

  widget {
    service_level_objective_definition {
      title             = "Availability SLO"
      slo_id            = datadog_service_level_objective.availability.id
      view_type         = "detail"
      view_mode         = "overall"
      time_windows      = ["7d", "30d"]
      show_error_budget = true
    }
  }

  widget {
    service_level_objective_definition {
      title        = "Latency SLO"
      slo_id       = datadog_service_level_objective.latency.id
      view_type    = "detail"
      view_mode    = "overall"
      time_windows = ["7d", "30d"]
    }
  }

  widget {
    timeseries_definition {
      title = "Latency: p99 (seconds)"
      request {
        q            = "p99:trace.fastapi.request{${local.scope}}"
        display_type = "line"
      }
      marker {
        value        = "y = ${var.latency_p99_threshold_seconds}"
        display_type = "error dashed"
        label        = "SLO threshold"
      }
    }
  }

  widget {
    timeseries_definition {
      title = "Traffic: requests per second"
      request {
        q            = "sum:trace.fastapi.request.hits{${local.scope}}.as_rate()"
        display_type = "bars"
      }
    }
  }

  widget {
    timeseries_definition {
      title = "Errors: 5xx rate (%)"
      request {
        q            = "(${local.errors_query} / ${local.hits_query}) * 100"
        display_type = "line"
      }
    }
  }

  widget {
    timeseries_definition {
      title = "Saturation: pod memory (bytes)"
      request {
        q            = "avg:kubernetes.memory.usage{kube_namespace:orders-lab,kube_deployment:${var.service}}"
        display_type = "line"
      }
    }
  }

  widget {
    timeseries_definition {
      title = "Saturation: pod CPU (nanocores)"
      request {
        q            = "avg:kubernetes.cpu.usage.total{kube_namespace:orders-lab,kube_deployment:${var.service}}"
        display_type = "line"
      }
    }
  }
}
