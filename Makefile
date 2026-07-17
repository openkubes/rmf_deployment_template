RELEASE   ?= rmf
NAMESPACE ?= rmf
CHART      = charts/rmf-deployment
DOMAIN    ?= rmf.openkubes.ai
VALUES    ?=

VALUES_FLAG = $(if $(VALUES),-f $(VALUES))

.PHONY: all help prerequisites namespace install wait upgrade dry-run rollback \
        validate status history template lint \
        pods ingress middlewares certificates servicemonitor \
        restart-api-server restart-dashboard restart-keycloak \
        rerun-keycloak-setup cert-check logs

all: help

help:
	@echo "Targets:"
	@echo "  prerequisites       - Validate CRDs, DNS, and chart lint"
	@echo "  dns                 - Verify DNS resolves $(DOMAIN)"
	@echo "  namespace           - Ensure $(NAMESPACE) namespace exists"
	@echo "  install             - Helm install/upgrade $(RELEASE)"
	@echo "  wait                - Wait for all deployments and keycloak-setup job"
	@echo "  upgrade             - Helm upgrade $(RELEASE)"
	@echo "  dry-run             - Helm upgrade with --dry-run --debug"
	@echo "  rollback REVISION=n - Helm rollback to revision n"
	@echo "  status              - Helm status"
	@echo "  history             - Helm revision history"
	@echo "  template            - Render templates to stdout"
	@echo "  lint                - Helm chart lint"
	@echo "  validate            - Server-side dry-run validation"
	@echo "  pods                - kubectl get pods"
	@echo "  ingress             - kubectl get ingressroute"
	@echo "  middlewares         - kubectl get middleware"
	@echo "  certificates        - kubectl get certificate"
	@echo "  servicemonitor      - kubectl get servicemonitor"
	@echo "  restart-api-server  - Rollout restart api-server"
	@echo "  restart-dashboard   - Rollout restart dashboard"
	@echo "  restart-keycloak    - Rollout restart keycloak"
	@echo "  rerun-keycloak-setup - Delete job and re-run keycloak-setup"
	@echo "  cert-check          - Inspect certificate status"
	@echo "  logs POD=name       - Tail deployment logs"
	@echo ""
	@echo "Variables (with defaults):"
	@echo "  RELEASE=$(RELEASE)  NAMESPACE=$(NAMESPACE)  DOMAIN=$(DOMAIN)  VALUES=$(VALUES)"

# ── Platform validation ───────────────────────────────────────────────

prerequisites:
	kubectl get nodes
	kubectl get crd ingressroutes.traefik.io middlewares.traefik.io
	kubectl get crd certificates.cert-manager.io
	kubectl get crd servicemonitors.monitoring.coreos.com
	kubectl get clusterissuer letsencrypt-prod
	helm lint $(CHART) $(VALUES_FLAG)

dns:
	nslookup $(DOMAIN)

# ── Namespace ─────────────────────────────────────────────────────────

namespace:
	kubectl create namespace $(NAMESPACE) --dry-run=client -o yaml \
		| kubectl apply -f -

# ── Install / Upgrade ─────────────────────────────────────────────────

install:
	helm upgrade --install $(RELEASE) $(CHART) $(VALUES_FLAG) \
		--namespace $(NAMESPACE) --create-namespace

upgrade:
	helm upgrade $(RELEASE) $(CHART) $(VALUES_FLAG) --namespace $(NAMESPACE)

dry-run:
	helm upgrade $(RELEASE) $(CHART) $(VALUES_FLAG) --namespace $(NAMESPACE) \
		--dry-run --debug

rollback:
	helm rollback $(RELEASE) $(REVISION) --namespace $(NAMESPACE)

# ── Lifecycle waits ───────────────────────────────────────────────────

wait:
	kubectl -n $(NAMESPACE) wait --for=condition=Available --timeout=5m \
		deployment/keycloak
	kubectl -n $(NAMESPACE) wait --for=condition=Complete --timeout=5m \
		job/keycloak-setup
	kubectl -n $(NAMESPACE) wait --for=condition=Available --timeout=5m \
		deployment/rmf-web-rmf-server
	kubectl -n $(NAMESPACE) wait --for=condition=Available --timeout=5m \
		deployment/rmf-web-dashboard
	kubectl -n $(NAMESPACE) wait --for=condition=Available --timeout=5m \
		deployment/rmf-sim

# ── Helm helpers ──────────────────────────────────────────────────────

status:
	helm status $(RELEASE) --namespace $(NAMESPACE)

history:
	helm history $(RELEASE) --namespace $(NAMESPACE)

template:
	helm template $(RELEASE) $(CHART) $(VALUES_FLAG) --namespace $(NAMESPACE)

lint:
	helm lint $(CHART) $(VALUES_FLAG)

validate:
	helm template $(RELEASE) $(CHART) $(VALUES_FLAG) --namespace $(NAMESPACE) \
		| kubectl apply --dry-run=server -f -

# ── Resource checks ───────────────────────────────────────────────────

pods:
	kubectl get pods -n $(NAMESPACE)

ingress:
	kubectl get ingressroute -n $(NAMESPACE)

middlewares:
	kubectl get middleware -n $(NAMESPACE)

certificates:
	kubectl get certificate -n $(NAMESPACE)

servicemonitor:
	kubectl get servicemonitor -n $(NAMESPACE)

# ── Operations ────────────────────────────────────────────────────────

restart-api-server:
	kubectl -n $(NAMESPACE) rollout restart deployment/rmf-web-rmf-server
	kubectl -n $(NAMESPACE) rollout status deployment/rmf-web-rmf-server

restart-dashboard:
	kubectl -n $(NAMESPACE) rollout restart deployment/rmf-web-dashboard
	kubectl -n $(NAMESPACE) rollout status deployment/rmf-web-dashboard

restart-keycloak:
	kubectl -n $(NAMESPACE) rollout restart deployment/keycloak
	kubectl -n $(NAMESPACE) rollout status deployment/keycloak

rerun-keycloak-setup:
	-kubectl -n $(NAMESPACE) delete job keycloak-setup --ignore-not-found
	helm upgrade $(RELEASE) $(CHART) $(VALUES_FLAG) --namespace $(NAMESPACE)

cert-check:
	kubectl -n $(NAMESPACE) get certificate
	kubectl -n $(NAMESPACE) describe certificate rmf-web-ingress-tls

logs:
	@echo "Usage:  make logs POD=keycloak|keycloak-setup|rmf-web-rmf-server|rmf-web-dashboard|rmf-sim"
	kubectl -n $(NAMESPACE) logs deployment/$(POD)
