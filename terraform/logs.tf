# Backend-side log pipeline. The heavy lifting (drop /health, mask PII and
# tokens) already happened in the agent, before the logs left the cluster, see
# k8s/orders-api.yaml. This pipeline only normalises what arrives.
resource "datadog_logs_custom_pipeline" "orders_api" {
  name       = "${var.service} JSON logs"
  is_enabled = true

  filter {
    query = "service:${var.service}"
  }

  processor {
    date_remapper {
      name       = "Use the app timestamp as the log date"
      is_enabled = true
      sources    = ["timestamp"]
    }
  }

  processor {
    status_remapper {
      name       = "Map level to log status"
      is_enabled = true
      sources    = ["level"]
    }
  }
}

# Production note (not applied in the lab, the trial has a single index):
# retention would be managed with datadog_logs_index exclusion filters plus
# datadog_logs_archive to S3 (hot for days, archive for audit).
