FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

WORKDIR /app
COPY requirements.txt .
RUN pip install -r requirements.txt

COPY main.py .

RUN useradd --uid 10001 --no-create-home appuser
USER 10001

EXPOSE 8000
# ddtrace-run auto-instruments FastAPI/uvicorn; Datadog settings come from env vars (see k8s/orders-api.yaml).
CMD ["ddtrace-run", "uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000", "--no-access-log"]
