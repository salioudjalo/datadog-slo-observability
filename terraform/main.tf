locals {
  # Common scope for every query: one service in one environment.
  scope = "service:${var.service},env:${var.env}"

  # Trace metrics emitted by ddtrace for FastAPI (span name: fastapi.request).
  hits_query   = "sum:trace.fastapi.request.hits{${local.scope}}.as_count()"
  errors_query = "sum:trace.fastapi.request.errors{${local.scope}}.as_count()"

  # Notification handles per tier.
  p1_handle = coalesce(var.notify_p1, "@${var.notification_email}")
  p2_handle = coalesce(var.notify_p2, "@${var.notification_email}")
  p3_handle = coalesce(var.notify_p3, "@${var.notification_email}")

  common_tags = [
    "service:${var.service}",
    "env:${var.env}",
    "team:sre",
    "managed-by:terraform",
    "lab:sre-observability",
  ]
}
