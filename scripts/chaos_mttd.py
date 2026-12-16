#!/usr/bin/env python3
"""Inject a fault into orders-api and measure how long the monitors take to alert (MTTD).

    export DD_API_KEY=...  DD_APP_KEY=...  DD_SITE=datadoghq.eu
    python3 scripts/chaos_mttd.py --error-rate 0.5

What it does
  1. port-forwards the orders-api service,
  2. records the state of every monitor tagged lab:sre-observability,
  3. turns on the fault (t0), then polls the Datadog API until monitors flip to Alert,
  4. ALWAYS resets the fault and stops the port-forward, even on Ctrl-C,
  5. prints a table and saves results/mttd-<timestamp>.json.

MTTD here = time from fault injection (t0) to the monitor being in the Alert state
as reported by the Datadog API. The poll interval (default 15s) is the measurement
resolution. Standard library only, on purpose.
"""

from __future__ import annotations

import argparse
import contextlib
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from pathlib import Path
from typing import Callable, Iterator

MONITOR_TAG = "lab:sre-observability"


# ----------------------------- pure logic (unit tested) -----------------------------


def severity_of(monitor: dict) -> str:
    for tag in monitor.get("tags", []):
        if tag.startswith("severity:"):
            return tag.split(":", 1)[1].upper()
    return "?"


def measure(
    get_monitors: Callable[[], list[dict]],
    t0: float,
    timeout_s: float,
    poll_s: float,
    grace_s: float = 120.0,
    baseline: dict | None = None,
    now: Callable[[], float] = time.time,
    sleep: Callable[[float], None] = time.sleep,
) -> dict:
    """Poll monitors until the first P1 alert (+ a grace period) or the timeout.

    Returns {monitor_id: {"name", "severity", "seconds_to_alert" | None, "baseline_alert": bool}}.
    Monitors that were already alerting before t0 (per `baseline`, captured BEFORE the
    fault is injected) are excluded from the measurement.
    """
    if baseline is None:
        baseline = {m["id"]: m.get("overall_state") for m in get_monitors()}
    results: dict[int, dict] = {}
    first_p1_at: float | None = None

    while True:
        elapsed = now() - t0
        for m in get_monitors():
            entry = results.setdefault(
                m["id"],
                {
                    "name": m["name"],
                    "severity": severity_of(m),
                    "seconds_to_alert": None,
                    "baseline_alert": baseline.get(m["id"]) == "Alert",
                },
            )
            if entry["baseline_alert"] or entry["seconds_to_alert"] is not None:
                continue
            if m.get("overall_state") == "Alert":
                entry["seconds_to_alert"] = round(now() - t0, 1)
                if entry["severity"] == "P1" and first_p1_at is None:
                    first_p1_at = now()
        if first_p1_at is not None and now() - first_p1_at >= grace_s:
            break
        if elapsed >= timeout_s:
            break
        sleep(poll_s)
    return results


def summarize(results: dict) -> dict:
    alerted = [r for r in results.values() if r["seconds_to_alert"] is not None]
    p1 = [r["seconds_to_alert"] for r in alerted if r["severity"] == "P1"]
    anyalert = [r["seconds_to_alert"] for r in alerted]
    return {
        "mttd_first_p1_seconds": min(p1) if p1 else None,
        "mttd_first_any_seconds": min(anyalert) if anyalert else None,
    }


def render_table(results: dict) -> str:
    rows = sorted(results.values(), key=lambda r: (r["seconds_to_alert"] is None, r["seconds_to_alert"] or 0))
    lines = ["| Severity | Monitor | Time to alert |", "|---|---|---|"]
    for r in rows:
        if r["baseline_alert"]:
            when = "already alerting before the test (excluded)"
        elif r["seconds_to_alert"] is None:
            when = "did not alert"
        else:
            when = f"{r['seconds_to_alert']:.0f}s ({r['seconds_to_alert'] / 60:.1f} min)"
        lines.append(f"| {r['severity']} | {r['name']} | {when} |")
    return "\n".join(lines)


# ----------------------------- I/O (not unit tested) -----------------------------


def datadog_get_monitors(site: str, api_key: str, app_key: str) -> list[dict]:
    query = urllib.parse.urlencode({"monitor_tags": MONITOR_TAG})
    req = urllib.request.Request(
        f"https://api.{site}/api/v1/monitor?{query}",
        headers={"DD-API-KEY": api_key, "DD-APPLICATION-KEY": app_key, "Accept": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            return json.load(resp)
    except urllib.error.HTTPError as exc:
        sys.exit(f"Datadog API error {exc.code} on https://api.{site}: {exc.read().decode()[:300]}\n"
                 "Check DD_SITE (EU1 = datadoghq.eu) and the API/application keys.")


def post_fault(base_url: str, latency_ms: int, error_rate: float) -> None:
    body = json.dumps({"latency_ms": latency_ms, "error_rate": error_rate}).encode()
    req = urllib.request.Request(
        f"{base_url}/admin/fault", data=body, headers={"Content-Type": "application/json"}, method="POST"
    )
    urllib.request.urlopen(req, timeout=10).read()


@contextlib.contextmanager
def port_forward(namespace: str, service: str, local_port: int) -> Iterator[str]:
    proc = subprocess.Popen(
        ["kubectl", "-n", namespace, "port-forward", f"svc/{service}", f"{local_port}:80"],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    base_url = f"http://127.0.0.1:{local_port}"
    try:
        for _ in range(30):
            try:
                urllib.request.urlopen(f"{base_url}/health", timeout=2).read()
                break
            except Exception:
                time.sleep(1)
        else:
            raise RuntimeError("port-forward did not become ready (is the cluster up and orders-api running?)")
        yield base_url
    finally:
        proc.terminate()


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--latency-ms", type=int, default=0, help="extra latency per request")
    p.add_argument("--error-rate", type=float, default=0.5, help="fraction of requests failing with 500")
    p.add_argument("--timeout", type=float, default=900, help="max seconds to wait for alerts")
    p.add_argument("--poll", type=float, default=15, help="seconds between Datadog polls")
    p.add_argument("--grace", type=float, default=120, help="seconds to keep watching after the first P1")
    p.add_argument("--namespace", default="orders-lab")
    p.add_argument("--service", default="orders-api")
    p.add_argument("--local-port", type=int, default=18080)
    args = p.parse_args()

    api_key, app_key = os.getenv("DD_API_KEY"), os.getenv("DD_APP_KEY")
    site = os.getenv("DD_SITE", "datadoghq.eu")
    if not api_key or not app_key:
        sys.exit("Set DD_API_KEY and DD_APP_KEY (and DD_SITE, default datadoghq.eu).")

    get_monitors = lambda: datadog_get_monitors(site, api_key, app_key)  # noqa: E731
    if not get_monitors():
        sys.exit(f"No monitors tagged {MONITOR_TAG}. Run `make tf-apply` first.")

    with port_forward(args.namespace, args.service, args.local_port) as base_url:
        baseline = {m["id"]: m.get("overall_state") for m in get_monitors()}
        t0 = time.time()
        started = datetime.now(timezone.utc).isoformat(timespec="seconds")
        try:
            post_fault(base_url, args.latency_ms, args.error_rate)
            print(f"[{started}] fault ON: latency +{args.latency_ms}ms, error rate {args.error_rate:.0%}. Waiting for alerts...")
            results = measure(get_monitors, t0, args.timeout, args.poll, args.grace, baseline=baseline)
        finally:
            with contextlib.suppress(Exception):
                post_fault(base_url, 0, 0.0)
                print("fault OFF (reset)")

    summary = summarize(results)
    print("\n" + render_table(results))
    print(f"\nMTTD first P1 alert: {summary['mttd_first_p1_seconds']}s | first alert of any tier: {summary['mttd_first_any_seconds']}s")

    out_dir = Path(__file__).resolve().parent.parent / "results"
    out_dir.mkdir(exist_ok=True)
    out = out_dir / f"mttd-{datetime.now().strftime('%Y%m%d-%H%M%S')}.json"
    out.write_text(json.dumps(
        {"started_utc": started, "latency_ms": args.latency_ms, "error_rate": args.error_rate,
         "poll_seconds": args.poll, "summary": summary, "monitors": list(results.values())}, indent=2))
    print(f"saved {out}")


if __name__ == "__main__":
    main()
