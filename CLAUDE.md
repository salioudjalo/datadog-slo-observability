# CLAUDE.md - rules for AI agents working in this repository

This repo is an observability lab: a small service (`orders-api`) on a local kind cluster, a Datadog Agent, and everything Datadog-side managed as code with Terraform. Read this file before generating or changing anything.

## Hard rules
1. **Never put secrets in the repo or in a prompt.** Datadog keys are read from `DD_API_KEY` / `DD_APP_KEY` environment variables. If you see a key in a diff, stop and say so.
2. **Datadog site is EU1** (`datadoghq.eu`). The agent `site`, the Terraform `api_url` and every dashboard link must agree. Never default to `datadoghq.com`.
3. **Never run `terraform apply` or `terraform destroy` without showing the plan first** and getting a human yes.
4. **Do not widen scopes or permissions** (RBAC, API key scopes) to make something work. Ask first.

## Naming conventions
- Monitors: `[P<n>][<service>] <symptom in plain words>`, for example `[P1][orders-api] Availability SLO: fast burn (14.4x, 1h/5m)`.
- Every monitor, SLO and dashboard carries tags: `service:`, `env:`, `team:sre`, `managed-by:terraform`, `lab:sre-observability`, plus `severity:p1|p2|p3` on monitors.
- Unified service tagging: `env`, `service`, `version` labels on pods, identical values everywhere.

## Alerting rules
- **Alert on symptoms** (errors, latency, burn rate), not causes (CPU %). Cause metrics belong on dashboards.
- Tiers: P1 pages now, P2 goes to chat the same day, P3 is a ticket. A new alert must fit one tier and have a **runbook link** in its message. No runbook, no alert.
- Every new alert needs a reason it will not create noise (window, threshold, confirmation window).

## SLO rules
- Availability SLI = good / valid requests. **Only 5xx count as bad.** 4xx are client errors and never burn the budget.
- Default target 99.9% over 30 days (about 43 minutes of budget). Changing a target needs a stated reason.
- Burn-rate alert pairs: 14.4x over 1h confirmed by 5m (P1), 6x over 6h confirmed by 30m (P1), 50% budget consumed (P3). Always a long window plus a short confirmation window.

## Logging rules
- Logs are JSON, one object per line, with `timestamp`, `level`, `message`, `service`, `env`, `version` and the `dd.*` correlation fields.
- High-cardinality values (trace id, order id, user id) stay in the log body. They are never indexed as tags or labels.
- Noise (health checks, debug) is dropped and PII or tokens are masked **in the agent**, before logs leave the cluster.
- A masking regex must be tested against a real log line. A rule that matches `dd.span_id` breaks trace correlation.

## How to add a monitor (checklist)
1. Write it in `terraform/monitors.tf` following the naming and tag rules above.
2. Add or reuse a runbook in `runbooks/` and link it in the message.
3. `make tf-fmt`, `make tf-plan`, read the plan, then ask for approval.
4. Verify with `make chaos` that it fires, and note the time to alert in the README.

## Style
- Plain, direct English. No marketing wording in docs. Explain the why in one sentence next to non-obvious choices.
- Prefer small diffs. Do not reformat files you are not changing.
