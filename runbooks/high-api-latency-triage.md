# Runbook: high API latency (orders-api)

**Trigger:** `[P2] p99 latency above 300ms`.
**Principle:** profile before guessing, change one thing at a time, measure before and after.

## 1. Confirm and scope (2 minutes)
- Dashboard: is p99 elevated, or only the tail? Compare p50 / p95 / p99.
- Is it every endpoint or one? Every pod or one? Since when?
- Is traffic higher than usual? (Saturation vs. a real regression.)

## 2. Find the layer: edge, application or backend
Use one slow trace from APM (Traces, filter `service:orders-api`, sort by duration) and read the flame graph top to bottom.

| Where the time goes | Typical causes | Check |
|---|---|---|
| Before the service (not in the trace) | DNS, TLS handshake, load balancer queueing, network | Compare client-side timing with the server span duration |
| Inside the service, in our code | CPU saturation, thread pool or event loop blocked, GC pauses | Pod CPU and memory panels, throttling, one span with a long self-time |
| In a child span (database, cache, external call) | Missing index, lock contention, connection pool exhausted, slow dependency | The slow child span, then the dependency's own metrics |

## 3. Quick checks
```bash
kubectl -n orders-lab top pods                               # CPU / memory
kubectl -n orders-lab describe pod -l app=orders-api         # restarts, OOMKilled, throttling hints
kubectl -n orders-lab logs deploy/orders-api --tail=100 | grep -i '"latency_ms"'
```
The lab app has an injected-latency switch: `curl localhost:18080/admin/fault` (after a `kubectl port-forward`). If it is on, you are looking at the chaos test.

## 4. Fix and verify
- Make **one** change (scale out, raise a limit, add an index, roll back a release).
- Record before/after: p99 over the same window length, same traffic level. A fix without a measurement is a guess.
- If the fix is a code or config change, ship it through the normal pipeline, not by hand.

## 5. Close
- Latency SLO budget impact noted in the incident log.
- If the cause was capacity: add or adjust a capacity-planning item (load test to find the breaking point).
