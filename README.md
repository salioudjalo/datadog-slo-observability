# Datadog SLO Observability

A hands-on Datadog setup for a Kubernetes service: SLO and error-budget burn-rate alerting, a logs pipeline with masking at the agent, APM, and everything defined as code with Terraform.

![orders-api SLOs and golden signals](docs/images/dashboard-slo-golden-signals.png)

## What's inside

- **SLOs:** 99.9% availability and p99 latency under 300 ms over 30 days, with multi-window burn-rate alerts (14.4x over 1h, 6x over 6h)
- **Alert tiers:** P1 page, P2 chat, P3 ticket; every alert links to a runbook
- **Logs:** JSON logs, `/health` dropped and PII masked in the agent before ingestion, logs correlated with traces
- **APM:** FastAPI traced with ddtrace, unified service tagging (env, service, version)
- **Infrastructure as code:** Terraform manages the SLOs, monitors, dashboard and log pipeline
- **Chaos test:** a script that injects a fault and measures detection time (results below)

## What is in it

```
                 +----------------------+        +----------------------------+
 loadgen  --->   |  orders-api (FastAPI)|  --->  | Datadog Agent (DaemonSet)  |  --->  Datadog EU1
 (~10 req/s)     |  ddtrace, JSON logs  |  APM   |  logs: drop noise, mask PII|        SLOs, monitors,
                 +----------------------+  socket+  stdout                      |        dashboard, pipeline
                          ^                        +----------------------------+              ^
                          |  POST /admin/fault (latency, errors)                                 |
                 scripts/chaos_mttd.py  ---- polls monitor state, computes MTTD ------------------+
```

| Path | Purpose |
|---|---|
| `app/` | `orders-api`: FastAPI service with structured logs, tracing, and an on-demand fault switch |
| `k8s/`, `helm/` | kind cluster, app and load generator manifests, Datadog Agent values |
| `terraform/` | SLOs, burn-rate monitors, dashboard, log pipeline (Datadog provider) |
| `scripts/chaos_mttd.py` | Injects a fault and measures time-to-alert |
| `runbooks/` | SLO burn response, latency triage, Windows-hosted service incident |
| `CLAUDE.md` | Conventions for AI agents that generate or audit monitors in this repo |

## SLOs and alerting

**SLOs** (30 day window)

| SLO | Target | Meaning |
|---|---|---|
| Availability | 99.9% | share of requests that do not return 5xx (4xx are client errors and are not counted); about 43 minutes of error budget |
| Latency | 99% of the time | p99 under 300 ms, measured by the latency monitor |

**Alert tiers.** Alerts are based on symptoms, not causes, and every alert links to a runbook.

| Tier | Alert | Why this shape |
|---|---|---|
| P1 page | Fast burn: 14.4x over 1h, confirmed over 5m | spends 2% of the budget per hour; the short window stops it from staying red after recovery |
| P1 page | Slow burn: 6x over 6h, confirmed over 30m | catches the long, low-grade problem that a threshold never sees |
| P2 chat | p99 latency above 300 ms (5 min) | user-visible slowness, also feeds the latency SLO |
| P2 chat | Error log spike (more than 20 in 5 min) | an independent signal from the logs pipeline |
| P2 chat | No traffic for 10 min | a dead service creates no errors to burn budget |
| P3 ticket | 50% of the error budget consumed | time to plan reliability work |

## Logs: keep what helps, drop and mask the rest, early

The agent shapes logs before they leave the cluster (`k8s/orders-api.yaml`):
- health-check lines are dropped (pure noise and volume),
- bearer tokens, e-mail addresses and card-like numbers are masked.

Design notes:
- Trace id, order id and user id stay in the log body. They are never indexed as tags or labels: high cardinality is what makes log platforms expensive.
- The card-number rule requires separators (`1234 5678 ...`). A naive "13 to 19 digits" rule also masks `dd.span_id` and silently breaks log-to-trace correlation. I tested the patterns against real log lines.
- In production, retention would use index exclusion filters plus an S3 archive (hot for days, archive for audit). The trial has one index, so the lab shows the agent-side part and notes the rest in `terraform/logs.tf`.

## Run it

Prerequisites: Docker, kind, kubectl, Helm, Terraform, a Datadog account (EU1) and two keys.

```bash
export DD_API_KEY=...   DD_APP_KEY=...   DD_SITE=datadoghq.eu

make cluster          # kind cluster
make agent            # Datadog Agent via Helm
make app              # build image, load into kind, deploy orders-api
make loadgen          # steady traffic

cp terraform/terraform.tfvars.example terraform/terraform.tfvars   # set your e-mail
make tf-init tf-plan tf-apply

make chaos            # break the service, measure how fast it is detected
make down             # clean up
```

Keys are never written to disk or to Git: the agent key goes into a Kubernetes secret from the environment, Terraform reads the environment.

## Measured detection time (MTTD)

Fill this in from your own `make chaos` runs. Do not publish numbers you did not measure.

| Run | Fault | First P1 alert | First alert (any tier) |
|---|---|---|---|
| TODO (date) | error rate 50% | TODO s | TODO s |
| TODO (date) | latency +800 ms | TODO s | TODO s |

MTTD is measured from the moment the fault is injected to the monitor state `Alert` as returned by the Datadog API, polled every 15 seconds. Target from the job spec: under 15 minutes.

Screenshots to add to `docs/`: dashboard in a healthy state, dashboard during the fault, the burn-rate monitor firing, the log explorer showing masked e-mails.

## Limits (honest)

- One kind cluster on a laptop: no multi-region, no real traffic patterns.
- The latency SLO is monitor-based (time in compliance), not request-based.
- Notifications go to e-mail. In production the tiers route to PagerDuty / Slack / ticketing through the `notify_p*` variables.
- No capacity or load-testing section yet: that is the next addition (breaking-point test and capacity plan).

## Built with AI, on purpose

The repository includes a `CLAUDE.md` with the conventions an AI agent must follow to add or audit monitors (naming, tiers, SLO rules, "no runbook, no alert"). The scaffolding was AI-assisted (Claude); nothing is applied before I have read the Terraform plan.
