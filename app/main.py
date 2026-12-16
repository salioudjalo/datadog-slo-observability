"""orders-api: a tiny service used as the target of the SRE observability lab.

It exists to produce realistic telemetry (traces, structured logs, metrics) and
to let us break it on demand (latency and error injection) so we can measure how
fast the alerting catches it.

Lab use only: /admin/fault is unauthenticated on purpose and is never exposed
outside the cluster (ClusterIP service, reached with kubectl port-forward).
"""

from __future__ import annotations

import asyncio
import json
import logging
import os
import random
import sys
import time

from fastapi import FastAPI, HTTPException, Request
from pydantic import BaseModel, Field

SERVICE = os.getenv("DD_SERVICE", "orders-api")
ENV = os.getenv("DD_ENV", "lab")
VERSION = os.getenv("DD_VERSION", "dev")

# Fields that handlers may attach to a log line with `extra=`.
_EXTRA_FIELDS = (
    "method",
    "path",
    "status_code",
    "latency_ms",
    "order_id",
    "customer_email",
)


class JsonFormatter(logging.Formatter):
    """One JSON object per line, so the Datadog agent and pipelines can parse it.

    The `dd.*` attributes (trace_id, span_id, ...) are added to each record by
    ddtrace when DD_LOGS_INJECTION=true; we copy them through so logs and traces
    can be correlated in Datadog.
    """

    def format(self, record: logging.LogRecord) -> str:
        payload = {
            "timestamp": self.formatTime(record, "%Y-%m-%dT%H:%M:%S") + f".{int(record.msecs):03d}Z",
            "level": record.levelname.lower(),
            "message": record.getMessage(),
            "logger": record.name,
            "service": SERVICE,
            "env": ENV,
            "version": VERSION,
        }
        for field in _EXTRA_FIELDS:
            if hasattr(record, field):
                payload[field] = getattr(record, field)
        for key, value in record.__dict__.items():
            if key.startswith("dd.") or key == "dd":
                payload[key] = value
        if record.exc_info:
            payload["error.stack"] = self.formatException(record.exc_info)
        return json.dumps(payload, default=str)


def _configure_logging() -> logging.Logger:
    handler = logging.StreamHandler(sys.stdout)
    handler.setFormatter(JsonFormatter())
    root = logging.getLogger()
    root.handlers = [handler]
    root.setLevel(logging.INFO)
    return logging.getLogger(SERVICE)


log = _configure_logging()
app = FastAPI(title="orders-api", version=VERSION)


class FaultConfig(BaseModel):
    latency_ms: int = Field(0, ge=0, le=10_000, description="Extra latency added to /orders requests")
    error_rate: float = Field(0.0, ge=0.0, le=1.0, description="Fraction of /orders requests that fail with HTTP 500")


fault = FaultConfig()


class NewOrder(BaseModel):
    customer_email: str
    amount: float = Field(gt=0)


async def _simulate_work(base_ms_low: int, base_ms_high: int) -> None:
    """Pretend to hit a database, then apply any injected fault."""
    await asyncio.sleep(random.uniform(base_ms_low, base_ms_high) / 1000)
    if fault.latency_ms:
        await asyncio.sleep(fault.latency_ms / 1000)
    if fault.error_rate and random.random() < fault.error_rate:
        raise HTTPException(status_code=500, detail="injected failure")


@app.middleware("http")
async def access_log(request: Request, call_next):
    start = time.perf_counter()
    status = 500
    try:
        response = await call_next(request)
        status = response.status_code
        return response
    finally:
        latency_ms = round((time.perf_counter() - start) * 1000, 1)
        level = logging.ERROR if status >= 500 else logging.INFO
        log.log(
            level,
            "request completed",
            extra={
                "method": request.method,
                "path": request.url.path,
                "status_code": status,
                "latency_ms": latency_ms,
            },
        )


@app.get("/health")
async def health() -> dict:
    return {"status": "ok", "service": SERVICE, "version": VERSION}


@app.get("/orders/{order_id}")
async def get_order(order_id: int) -> dict:
    await _simulate_work(20, 60)
    if order_id < 1 or order_id > 1000:
        # A client error: must NOT count against the availability SLO.
        raise HTTPException(status_code=404, detail="order not found")
    return {"order_id": order_id, "status": "shipped", "amount": round(order_id * 1.37, 2)}


@app.post("/orders", status_code=201)
async def create_order(order: NewOrder) -> dict:
    await _simulate_work(40, 120)
    order_id = random.randint(1, 1000)
    # The e-mail is logged on purpose: the agent masks it before it leaves the
    # cluster (see log_processing_rules in k8s/orders-api.yaml).
    log.info(
        "order created",
        extra={"order_id": order_id, "customer_email": order.customer_email},
    )
    return {"order_id": order_id, "amount": order.amount}


@app.get("/admin/fault")
async def get_fault() -> FaultConfig:
    return fault


@app.post("/admin/fault")
async def set_fault(new: FaultConfig) -> FaultConfig:
    global fault
    fault = new
    log.warning("fault injection changed", extra={"latency_ms": new.latency_ms})
    return fault
