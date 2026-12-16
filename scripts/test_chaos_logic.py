"""Unit tests for the measurement logic (no cluster, no Datadog needed)."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import chaos_mttd as c  # noqa: E402


class FakeClock:
    def __init__(self):
        self.t = 1000.0

    def now(self):
        return self.t

    def sleep(self, s):
        self.t += s


def mon(id_, name, severity, state):
    return {"id": id_, "name": name, "tags": [f"severity:{severity}"], "overall_state": state}


def run(timeline, **kw):
    """timeline(elapsed_seconds) -> list of monitors"""
    clock = FakeClock()
    t0 = clock.now()
    results = c.measure(lambda: timeline(clock.now() - t0), t0, now=clock.now, sleep=clock.sleep, **kw)
    return results


def test_detects_first_p1_and_records_time():
    def timeline(e):
        return [
            mon(1, "fast burn", "p1", "Alert" if e >= 150 else "OK"),
            mon(2, "latency", "p2", "Alert" if e >= 300 else "OK"),
        ]

    r = run(timeline, timeout_s=900, poll_s=15, grace_s=200)
    assert r[1]["seconds_to_alert"] == 150
    assert r[2]["seconds_to_alert"] == 300
    s = c.summarize(r)
    assert s["mttd_first_p1_seconds"] == 150
    assert s["mttd_first_any_seconds"] == 150


def test_monitor_already_alerting_before_test_is_excluded():
    def timeline(e):
        return [mon(1, "noisy", "p1", "Alert"), mon(2, "other", "p2", "OK")]

    r = run(timeline, timeout_s=60, poll_s=15, grace_s=30)
    assert r[1]["baseline_alert"] is True
    assert r[1]["seconds_to_alert"] is None
    assert c.summarize(r)["mttd_first_p1_seconds"] is None


def test_timeout_when_nothing_alerts():
    r = run(lambda e: [mon(1, "fast burn", "p1", "OK")], timeout_s=60, poll_s=15)
    assert r[1]["seconds_to_alert"] is None
    assert "did not alert" in c.render_table(r)


def test_severity_parsing():
    assert c.severity_of({"tags": ["team:sre", "severity:p2"]}) == "P2"
    assert c.severity_of({"tags": []}) == "?"
