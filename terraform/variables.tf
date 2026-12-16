variable "datadog_api_url" {
  description = "Datadog API URL. Must match the site chosen at sign-up (EU1 here)."
  type        = string
  default     = "https://api.datadoghq.eu/"
}

variable "service" {
  description = "Service name (unified service tag)."
  type        = string
  default     = "orders-api"
}

variable "env" {
  description = "Environment tag."
  type        = string
  default     = "lab"
}

variable "notification_email" {
  description = "Default notification target for all tiers (lab only). Production would route to PagerDuty / Slack."
  type        = string
}

variable "notify_p1" {
  description = "Override handle for P1 (page), e.g. @pagerduty-orders-api. Defaults to the e-mail above."
  type        = string
  default     = null
}

variable "notify_p2" {
  description = "Override handle for P2 (chat), e.g. @slack-sre-alerts. Defaults to the e-mail above."
  type        = string
  default     = null
}

variable "notify_p3" {
  description = "Override handle for P3 (ticket), e.g. @jira-sre. Defaults to the e-mail above."
  type        = string
  default     = null
}

variable "runbook_base_url" {
  description = "Base URL of the runbooks folder in the Git repository."
  type        = string
  default     = "https://github.com/salioudjalo/datadog-sre-observability-lab/blob/main/runbooks"
}

variable "availability_slo_target" {
  description = "Availability SLO target in percent (30 day window)."
  type        = number
  default     = 99.9
}

variable "latency_p99_threshold_seconds" {
  description = "p99 latency threshold in seconds used by the latency monitor and its SLO."
  type        = number
  default     = 0.3
}
