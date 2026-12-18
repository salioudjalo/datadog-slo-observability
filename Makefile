PYTHON    ?= python3.11
VENV      := .venv
CLUSTER   ?= sre-lab
APP_NS    := orders-lab
IMAGE     := orders-api:lab
DD_SITE   ?= datadoghq.eu

.PHONY: help venv cluster agent app loadgen status test tf-fmt tf-init tf-plan tf-apply tf-destroy chaos down

help: ## List targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-12s %s\n", $$1, $$2}'

cluster: ## Create the local kind cluster
	kind create cluster --name $(CLUSTER) --config k8s/kind-config.yaml

agent: ## Install the Datadog Agent with Helm (needs DD_API_KEY in the environment)
	@test -n "$$DD_API_KEY" || (echo "export DD_API_KEY first" && exit 1)
	helm repo add datadog https://helm.datadoghq.com >/dev/null 2>&1 || true
	helm repo update >/dev/null
	kubectl create namespace datadog --dry-run=client -o yaml | kubectl apply -f -
	kubectl -n datadog create secret generic datadog-secret --from-literal api-key="$$DD_API_KEY" --dry-run=client -o yaml | kubectl apply -f -
	helm upgrade --install datadog datadog/datadog -n datadog -f helm/datadog-values.yaml

app: ## Build the image, load it into kind, deploy orders-api
	docker build -t $(IMAGE) app
	kind load docker-image $(IMAGE) --name $(CLUSTER)
	kubectl apply -f k8s/namespace.yaml
	kubectl apply -f k8s/orders-api.yaml
	kubectl -n $(APP_NS) rollout status deploy/orders-api --timeout=120s

loadgen: ## Start steady background traffic (~10 req/s)
	kubectl apply -f k8s/loadgen.yaml

status: ## Show agent and app pods
	kubectl -n datadog get pods
	kubectl -n $(APP_NS) get pods

$(VENV)/bin/python:
	$(PYTHON) -m venv $(VENV)

venv: $(VENV)/bin/python ## Create the local virtualenv (override with PYTHON=python3.12)

test: $(VENV)/bin/python ## Run unit tests (app + chaos script logic)
	$(VENV)/bin/pip install -q -r app/requirements-dev.txt
	$(VENV)/bin/python -m pytest -q app/tests scripts/test_chaos_logic.py

tf-fmt: ## Format Terraform files
	terraform -chdir=terraform fmt -recursive

tf-init: ## terraform init
	terraform -chdir=terraform init

tf-plan: ## terraform plan (needs DD_API_KEY, DD_APP_KEY and terraform/terraform.tfvars)
	terraform -chdir=terraform plan

tf-apply: ## terraform apply
	terraform -chdir=terraform apply

tf-destroy: ## terraform destroy
	terraform -chdir=terraform destroy

chaos: $(VENV)/bin/python ## Inject a fault and measure MTTD (needs DD_API_KEY, DD_APP_KEY)
	DD_SITE=$(DD_SITE) $(VENV)/bin/python scripts/chaos_mttd.py --error-rate 0.5 --timeout 1500

down: ## Delete the kind cluster
	kind delete cluster --name $(CLUSTER)
