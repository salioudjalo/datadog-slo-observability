import json
import logging
import sys
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import main  # noqa: E402


@pytest.fixture(autouse=True)
def reset_fault():
    main.fault = main.FaultConfig()
    yield
    main.fault = main.FaultConfig()


client = TestClient(main.app, raise_server_exceptions=False)


def test_health_ok():
    r = client.get("/health")
    assert r.status_code == 200
    assert r.json()["status"] == "ok"


def test_get_order_ok():
    r = client.get("/orders/42")
    assert r.status_code == 200
    assert r.json()["order_id"] == 42


def test_unknown_order_is_a_client_error_not_a_server_error():
    r = client.get("/orders/99999")
    assert r.status_code == 404


def test_error_injection_returns_500():
    client.post("/admin/fault", json={"latency_ms": 0, "error_rate": 1.0})
    assert client.get("/orders/1").status_code == 500


def test_health_is_never_faulted():
    client.post("/admin/fault", json={"latency_ms": 0, "error_rate": 1.0})
    assert client.get("/health").status_code == 200


def test_latency_injection_slows_requests():
    import time

    client.post("/admin/fault", json={"latency_ms": 300, "error_rate": 0.0})
    start = time.perf_counter()
    client.get("/orders/1")
    assert time.perf_counter() - start >= 0.3


def test_fault_validation_rejects_bad_values():
    assert client.post("/admin/fault", json={"latency_ms": -1, "error_rate": 0}).status_code == 422
    assert client.post("/admin/fault", json={"latency_ms": 0, "error_rate": 2}).status_code == 422


def test_json_log_format_has_expected_fields():
    record = logging.LogRecord("orders-api", logging.INFO, __file__, 1, "request completed", None, None)
    record.path = "/orders/1"
    record.status_code = 200
    line = main.JsonFormatter().format(record)
    data = json.loads(line)
    assert data["level"] == "info"
    assert data["service"] == main.SERVICE
    assert data["path"] == "/orders/1"
    assert data["status_code"] == 200
    assert data["timestamp"].endswith("Z")


def test_create_order_logs_email_for_agent_side_masking(caplog):
    with caplog.at_level(logging.INFO, logger="orders-api"):
        r = client.post("/orders", json={"customer_email": "jane@example.com", "amount": 10})
    assert r.status_code == 201
    created = [rec for rec in caplog.records if rec.getMessage() == "order created"]
    assert created, "expected an 'order created' log line"
    # The app logs the raw e-mail on purpose; the Datadog agent masks it before it leaves the cluster.
    assert created[0].customer_email == "jane@example.com"
