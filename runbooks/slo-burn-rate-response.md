# Runbook: SLO burn rate / error spike (orders-api)

**Triggers:** `[P1] Availability SLO: fast burn`, `[P1] ... slow burn`, `[P3] 50% of error budget`, `[P2] Error log spike`, `[P2] No traffic`.

## What the alert means
The error budget is being spent faster than the SLO allows. At a 99.9% / 30 day SLO the budget is about 43 minutes of full outage.

| Alert | Burn rate | Window | Budget spent if it continues |
|---|---|---|---|
| Fast burn (P1) | 14.4x | 1h, confirmed by 5m | 2% per hour, gone in about 2 days |
| Slow burn (P1) | 6x | 6h, confirmed by 30m | 5% per 6 hours, gone in 5 days |
| Budget half (P3) | n/a | 30d | already 50% consumed |

## First 5 minutes (stop the bleeding before finding the cause)
1. **Acknowledge** the page and say in the incident channel that you have it.
2. **Scope it.** On the dashboard, is it all endpoints or one? One pod or all? Started when?
3. **What changed?** Last deploy, config change, dependency incident, traffic spike. A recent change is the most likely cause.
4. **Mitigate first.** If a deploy correlates with the start: roll back (`kubectl rollout undo deploy/orders-api -n orders-lab`). Rollback now, root cause later.

## Diagnose
```bash
kubectl -n orders-lab get pods                      # restarts? not ready?
kubectl -n orders-lab logs deploy/orders-api --tail=100
kubectl -n orders-lab get events --sort-by=.lastTimestamp | tail -20
```
In Datadog: APM > service `orders-api` > Errors tab (group by resource and status code), then open one failing trace and follow `dd.trace_id` to its logs.

## Decide
- Users still impacted after mitigation: escalate to the service owner.
- Recovered: keep the incident open until the burn-rate monitor recovers.

## After
- Write a blameless post-incident review within 3 working days: timeline, detection time (was it under 15 minutes?), what made it long, action items with owners.
- If more than half the budget is gone, apply the error budget policy: reliability work before feature work until it recovers.

## Special cases
- **No traffic alert:** a dead service produces no errors, so the burn-rate alerts stay quiet. Check pods, the Service/Endpoints, and whether the agent is running (`kubectl -n datadog get pods`).
- **Error log spike without a burn-rate alert:** likely a non-user-facing failure (background job, one endpoint with low volume). Still investigate; it is often the early warning.
