# Open-RMF RKE2 Deployment Guide

Table of Contents
=================

- [Open-RMF RKE2 Deployment Guide](#open-rmf-rke2-deployment-guide)
- [Table of Contents](#table-of-contents)
  - [1. Overview](#1-overview)
    - [Purpose](#purpose)
    - [Main Improvements Over Upstream](#main-improvements-over-upstream)
  - [2. Architecture Overview](#2-architecture-overview)
    - [Component Summary](#component-summary)
    - [Runtime Architecture](#runtime-architecture)
    - [External Routing](#external-routing)
    - [Authentication Flow](#authentication-flow)
    - [Monitoring Architecture](#monitoring-architecture)
  - [3. Upstream vs RKE2 Deployment](#3-upstream-vs-rke2-deployment)
  - [4. Infrastructure Components](#4-infrastructure-components)
    - [RKE2](#rke2)
    - [Traefik](#traefik)
    - [cert-manager](#cert-manager)
    - [Prometheus and ServiceMonitor](#prometheus-and-servicemonitor)
    - [Metrics Endpoint and Grafana Dashboard Discovery](#metrics-endpoint-and-grafana-dashboard-discovery)
    - [TLS Certificates](#tls-certificates)
    - [Middleware Configuration](#middleware-configuration)
  - [5. Helm Chart Customizations](#5-helm-chart-customizations)
    - [`values.yaml`](#valuesyaml)
    - [`keycloak.yaml`](#keycloakyaml)
    - [`rmf-web.yaml`](#rmf-webyaml)
    - [`rmf-sim.yaml`](#rmf-simyaml)
    - [`rmf-core-modules.yaml`](#rmf-core-modulesyaml)
  - [6. New Components Introduced](#6-new-components-introduced)
    - [`certificates.yaml`](#certificatesyaml)
    - [`traefik-middlewares.yaml`](#traefik-middlewaresyaml)
    - [`http-redirect.yaml`](#http-redirectyaml)
    - [`service-monitor.yaml`](#service-monitoryaml)
    - [`grafana-dashboards-api-server.yaml`](#grafana-dashboards-api-serveryaml)
    - [`grafana-dashboards-rmf-namespace.yaml`](#grafana-dashboards-rmf-namespaceyaml)
  - [7. Deployment Guide](#7-deployment-guide)
    - [Prerequisites](#prerequisites)
    - [Namespace Creation](#namespace-creation)
    - [Install](#install)
    - [Wait for Bootstrap](#wait-for-bootstrap)
    - [Upgrade](#upgrade)
    - [Rollback](#rollback)
    - [Server-Side Validation](#server-side-validation)
  - [8. Validation Checklist](#8-validation-checklist)
  - [9. Troubleshooting](#9-troubleshooting)
  - [10. Security Considerations](#10-security-considerations)
    - [TLS](#tls)
    - [Keycloak](#keycloak)
    - [RBAC](#rbac)
    - [Internal API Protection](#internal-api-protection)
  - [11. Operations Runbook](#11-operations-runbook)
    - [Restart API Server](#restart-api-server)
    - [Restart Dashboard](#restart-dashboard)
    - [Restart Keycloak](#restart-keycloak)
    - [Rerun Keycloak Setup](#rerun-keycloak-setup)
    - [Certificate Renewal Check](#certificate-renewal-check)
    - [Helm Upgrade Workflow](#helm-upgrade-workflow)
    - [Rollback Workflow](#rollback-workflow)
    - [Monitoring Checks](#monitoring-checks)
    - [Backup Considerations](#backup-considerations)
  - [12. Appendix](#12-appendix)
    - [Component Inventory](#component-inventory)
    - [Ingress Routes](#ingress-routes)
    - [Certificate Inventory](#certificate-inventory)
    - [Exposed Services](#exposed-services)
    - [Configurable Values Reference](#configurable-values-reference)
    - [Dashboard Reference](#dashboard-reference)
      - [API Server Dashboard (`rmf-grafana-dashboards-api-server`)](#api-server-dashboard-rmf-grafana-dashboards-api-server)
      - [Namespace Dashboard (`rmf-grafana-dashboards-namespace`)](#namespace-dashboard-rmf-grafana-dashboards-namespace)
  - [13. ok2-rmf (Talos) Profile Variant](#13-ok2-rmf-talos-profile-variant)
    - [Profile Differences](#profile-differences)
    - [`values-ok2-rmf.yaml` Overlay](#values-ok2-rmfyaml-overlay)
    - [Access via NodePort](#access-via-nodeport)
    - [Known Issue: `ingress-class` Annotation on `IngressRoute`](#known-issue-ingress-class-annotation-on-ingressroute)
---

## 1. Overview

This document describes the Open-RMF deployment for an existing RKE2 Kubernetes platform.

Open-RMF provides the robotics middleware, traffic coordination, task dispatching, simulation, dashboard, and API services used to operate a fleet-management environment. This repository packages those components as container images and Helm charts.

The upstream deployment template is designed as a reference environment using k3s, nginx ingress, optional ArgoCD, and a bundled monitoring stack. This RKE2 deployment adapts the template for a managed platform where ingress, certificates, and monitoring are already provided by cluster services.

### Purpose

The RKE2 deployment exists to run Open-RMF on a Kubernetes baseline with:

| Capability | RKE2 Deployment Approach |
|---|---|
| Kubernetes distribution | Existing RKE2 cluster |
| Ingress | RKE2 Traefik ingress controller |
| TLS | cert-manager with a Let's Encrypt ClusterIssuer |
| Authentication | Keycloak exposed under `/auth` |
| Monitoring | Existing kube-prometheus-stack using `ServiceMonitor` |
| Deployment method | Helm install/upgrade workflow |

### Main Improvements Over Upstream

| Area | Improvement |
|---|---|
| Ingress | Uses Traefik `IngressRoute` CRDs instead of nginx-specific annotations. |
| TLS | Uses explicit cert-manager `Certificate` resources because `IngressRoute` does not trigger ingress-shim. |
| Security | Preserves upstream protection for `/rmf/api/v1/_internal`. |
| Operations | Integrates with existing Prometheus Operator instead of deploying a separate monitoring chart. |
| Platform fit | Avoids installing duplicate nginx ingress and monitoring components into an RKE2 platform. |

> **Note:** This guide documents the RKE2 profile specifically (`rmf.openkubes.ai`, cert-manager/Let's Encrypt, existing kube-prometheus-stack). The same chart also runs on the `ok2-rmf` Talos cluster with a different profile — see [13. ok2-rmf (Talos) Profile Variant](#13-ok2-rmf-talos-profile-variant) for what differs and why.

---

## 2. Architecture Overview

### Component Summary

| Component | Kubernetes Resource | Purpose |
|---|---|---|
| RMF Web Dashboard | Deployment + Service | Browser UI served from `/dashboard`. |
| RMF API Server | Deployment + Service | REST/WebSocket API exposed at `/rmf/api/v1`. |
| RMF API PostgreSQL | Deployment + PVC + Service | API server persistence. |
| Keycloak | Deployment + Service | Authentication and token issuance under `/auth`. |
| Keycloak PostgreSQL | Deployment + PVC + Service | Keycloak persistence. |
| Keycloak Setup Job | Job + RBAC | Initializes Keycloak realm/client/user configuration and writes JWT public key. |
| RMF Simulation | Deployment + Service | Simulation mode trajectory server on `/trajectory`. |
| RMF Core Modules | Pods + Deployment + Service | Real/core RMF services when `ENABLE_RMF=true`. |
| Traefik Middleware | Middleware CRDs | HTTP redirect and path prefix stripping. |
| Traefik IngressRoute | IngressRoute CRDs | External HTTPS routing. |
| cert-manager Certificates | Certificate CRDs | TLS certificates for Traefik routes. |
| ServiceMonitor | Prometheus Operator CRD | Scrapes RMF API metrics. |

### Runtime Architecture

![Runtime Architecture](./diagrams/runtime-architecture.png)

### External Routing

![External Routing](./diagrams/external-routing.png)

### Authentication Flow

![Authentication Flow](./diagrams/authentication-flow.png)

### Monitoring Architecture

![Monitoring Architecture](./diagrams/monitoring-architecture.png)

---

## 3. Upstream vs RKE2 Deployment

| Area | Upstream | RKE2 Version | Reason |
|---|---|---|---|
| Kubernetes | k3s reference install | Existing RKE2 cluster | Align with platform baseline. |
| Ingress controller | nginx ingress via `charts/infrastructure` | RKE2 Traefik | Avoid duplicate ingress controllers. |
| Ingress resources | `networking.k8s.io/v1` Ingress | Traefik `IngressRoute` when `ingress.provider=traefik` | Native Traefik middleware support. |
| Prefix rewrite | nginx `rewrite-target` annotation | Traefik `StripPrefix` Middleware | nginx annotations do not apply to Traefik CRDs. |
| TLS issuance | cert-manager ingress-shim from Ingress annotations | Explicit cert-manager `Certificate` CRDs | `IngressRoute` does not trigger ingress-shim. |
| Domain | `rmf.test` | `rmf.openkubes.ai` | DNS name. |
| TLS issuer | dev issuer or user-provided issuer | `letsencrypt-prod` | Public certificate flow. |
| Monitoring | Separate chart under `charts/monitoring` | Existing kube-prometheus-stack | Reuse platform monitoring. |
| Metrics discovery | Bundled Prometheus chart | Prometheus Operator `ServiceMonitor` | Standard RKE2 platform pattern. |
| CD workflow | ArgoCD recommended | Manual Helm documented | Direct platform handover and controlled upgrades. |
| API internal path | nginx regex excludes `_internal` | Traefik route explicitly negates `_internal` | Preserve security boundary after ingress migration. |
| HTTP redirect | nginx/ingress behavior | Traefik redirect middleware | Native Traefik redirect handling. |

---

## 4. Infrastructure Components

### RKE2

RKE2 provides the Kubernetes control plane and cluster runtime. This chart assumes the cluster already exists and that operators have `kubectl` and `helm` access to the target namespace.

Required cluster capabilities:

| Requirement | Purpose |
|---|---|
| Traefik CRDs | Required for `IngressRoute` and `Middleware`. |
| cert-manager CRDs | Required for `Certificate`. |
| Prometheus Operator CRDs | Required for `ServiceMonitor` when monitoring is enabled. |
| Dynamic storage provisioning | Required for PostgreSQL PVCs. |
| DNS pointing at cluster ingress | Required for Let's Encrypt HTTP01 and browser access. |

### Traefik

Traefik is the active ingress controller for this deployment. The chart renders Traefik CRDs when:

```yaml
ingress:
  provider: traefik    # selects IngressRoute/Middleware rendering
  className: traefik   # written into the ingress-class annotation, IngressRoute excepted (see below)
```

`Middleware` objects and the generic/nginx `Ingress` branch carry:

```yaml
metadata:
  annotations:
    kubernetes.io/ingress.class: "traefik"
```

> **Corrected 2026-07-17:** an earlier version of this section additionally
> claimed `IngressRoute` objects need this same annotation "when Traefik's
> Kubernetes CRD provider is configured with an ingress class filter." That
> is backwards and caused a real production incident on `ok2-rmf` — see
> [Known Issue: `ingress-class` Annotation on `IngressRoute`](#known-issue-ingress-class-annotation-on-ingressroute).
> `IngressRoute` does not support IngressClass filtering at all; the
> annotation makes Traefik v3 silently drop the route. `IngressRoute`
> objects in this chart carry no `kubernetes.io/ingress.class` annotation.

### cert-manager

cert-manager issues TLS certificates for the public domain. The chart creates explicit `Certificate` resources in Traefik mode.

Expected issuer:

```yaml
CERT_MANAGER_ISSUER: letsencrypt-prod
```

The issuer must be a `ClusterIssuer` and must support HTTP01 challenges through Traefik.

### Prometheus and ServiceMonitor

The chart integrates with an existing kube-prometheus-stack through:

```yaml
monitoring:
  enabled: true
  prometheusRelease: kube-prometheus
```

The `prometheusRelease` value is rendered as the ServiceMonitor label:

```yaml
release: kube-prometheus
```

If the platform Prometheus instance selects a different label, update this value before deploying.

### Metrics Endpoint and Grafana Dashboard Discovery

The RMF API server exposes Prometheus metrics at `/metrics` on port 8000 using `prometheus-fastapi-instrumentator`. The metric collection and visualization pipeline is:

```
RMF API Server (pod) → /metrics (port 8000) → Service (port name: http) → ServiceMonitor → Prometheus (kube-prometheus-stack) → Grafana
```

Grafana dashboards are deployed as ConfigMaps in the `monitoring` namespace. A Grafana sidecar watches for the label `grafana_dashboard: "1"` and automatically imports the dashboard definitions.

Two dashboard ConfigMaps are created when `monitoring.enabled=true`:

| ConfigMap | Panels | Discovered By |
|---|---|---|
| `rmf-grafana-dashboards-api-server` | 9 panels (request rate, latency P50/P95/P99, memory, CPU, open FDs, data rate, Python GC) | Grafana sidecar via `grafana_dashboard: "1"` |
| `rmf-grafana-dashboards-namespace` | 6 panels (CPU by pod, memory by pod, pod status, network receive/transmit, restart count) | Grafana sidecar via `grafana_dashboard: "1"` |

> **Note:** Both ConfigMaps must be created in the `monitoring` namespace for the sidecar to discover them.

The monitoring architecture is illustrated in [docs/diagrams/monitoring-architecture.mmd](./diagrams/monitoring-architecture.mmd).

### TLS Certificates

The chart creates:

| Certificate | Secret | Used By |
|---|---|---|
| `rmf-web-ingress-tls` | `rmf-web-ingress-tls` | Dashboard, Keycloak, API server |
| `rmf-sim-ingress-tls` | `rmf-sim-ingress-tls` | RMF simulation trajectory route |
| `rmf-trajectory-visualizer-ingress-tls` | `rmf-trajectory-visualizer-ingress-tls` | Core module trajectory visualizer when `ENABLE_RMF=true` |

> **Warning:** `rmf-sim-ingress-tls` and `rmf-trajectory-visualizer-ingress-tls` use the same DNS name. If both simulation and core mode are enabled at the same time, duplicate route/certificate ownership becomes ambiguous. Treat `ENABLE_RMF_SIM` and `ENABLE_RMF` as mutually exclusive.

### Middleware Configuration

| Middleware | Type | Purpose |
|---|---|---|
| `redirect-https` | `redirectScheme` | Redirects HTTP to HTTPS. |
| `rmf-strip-api` | `stripPrefix` | Strips `/rmf/api/v1` before forwarding to the API server. |
| `rmf-strip-trajectory` | `stripPrefix` | Strips `/trajectory` before forwarding to the trajectory service. |

---

## 5. Helm Chart Customizations

### `values.yaml`

| Change | Reason | Operational Impact |
|---|---|---|
| `hostName: rmf.openkubes.ai` | Use DNS. | All ingress and cert resources target this domain. |
| `baseUrl: https://rmf.openkubes.ai` | Generate correct Keycloak/API/dashboard URLs. | Browser redirects and dashboard API URLs use URL. |
| `CERT_MANAGER_ISSUER: letsencrypt-prod` | Use ClusterIssuer. | Certificate issuance depends on existing ClusterIssuer. |
| `ingress.provider: traefik` | Select Traefik rendering branch. | Renders `IngressRoute`/`Middleware` instead of standard `Ingress`. Replaces the old flat `ingressClassName` key (2026-07-17). |
| `ingress.className: traefik` | Ingress-class annotation value. | Written into `Middleware` and generic-`Ingress` annotations; **not** applied to `IngressRoute` (see [Known Issue](#known-issue-ingress-class-annotation-on-ingressroute)). |
| `tls.enabled: true` / `tls.useTraefikDefaultCertificate: false` | Control whether cert-manager `Certificate` resources render. | RKE2 profile keeps `false` (real cert-manager issuance); profiles without cert-manager set `true` to use Traefik's own default certificate instead. |
| `monitoring.enabled: true` | Enable Prometheus Operator integration. | Creates ServiceMonitor and dashboard ConfigMap. |
| `monitoring.prometheusRelease: kube-prometheus` | Match platform Prometheus selector. | Metrics only work if label matches Prometheus configuration. |
| `rmf_web.API_SERVER_REGISTRY` override | Points to the forked image registry instead of upstream. | Image pulls resolve from the fork's registry. |

### `keycloak.yaml`

| Change | Why | Operational Impact |
|---|---|---|
| Traefik `IngressRoute` added for `/auth`. | Native RKE2 Traefik routing. | Keycloak is reachable at `https://rmf.openkubes.ai/auth`. |
| `KC_HOSTNAME_URL`, `KC_HOSTNAME_ADMIN_URL`, and `KC_HTTP_RELATIVE_PATH` align to `/auth`. | Keycloak must generate correct external URLs. | Avoids login redirects to incorrect paths. |
| ~~Ingress class annotation added.~~ Removed 2026-07-17. | The annotation does the opposite of what this row used to claim: on `IngressRoute` it makes Traefik v3 silently drop the route, not "prevent Traefik ignoring" it. | Keycloak's `IngressRoute` now carries no `kubernetes.io/ingress.class` annotation. See [Known Issue](#known-issue-ingress-class-annotation-on-ingressroute). |

### `rmf-web.yaml`

| Change | Why | Operational Impact |
|---|---|---|
| API Service port named `http`. | ServiceMonitor endpoints reference service port names. | Metrics scraping works with Prometheus Operator. |
| API `IngressRoute` added for `/rmf/api/v1`. | Native Traefik routing. | API available through URL. |
| API route excludes `/rmf/api/v1/_internal`. | Preserve upstream internal API protection. | Internal WebSocket remains cluster-only. |
| `rmf-strip-api` middleware applied. | Backend expects paths without public prefix. | Prevents API 404 caused by unstripped prefix. |
| Dashboard `IngressRoute` added for `/dashboard`. | Native Traefik routing. | Dashboard available through URL. |
| `API_SERVER_IMAGE: rmf-deployment/api-server-metrics` | Custom image with Prometheus instrumentation. | `/metrics` endpoint available for scraping. |
| `imagePullPolicy: Always` on api-server container | Forces re-pull of `:latest` tag on each pod start. | Ensures latest build is always running; slight startup delay. |
| `RMF_SERVER_DB_PASSWORD` env var added (`secretKeyRef` → `rmf-web-rmf-server-secret`/`DB_PASSWORD`). Fixed 2026-07-17. | `rmf-web-rmf-server-configmap.yaml`'s generated Python config previously embedded `API_SERVER_DB_PASSWD` as a literal string in a ConfigMap (non-Secret data). | `config["db_url"]` now reads the password from `os.environ["RMF_SERVER_DB_PASSWORD"]` at runtime; the ConfigMap no longer contains the plaintext password. |

![image tree](./diagrams/image-tree.png)

### `rmf-sim.yaml`

| Change | Why | Operational Impact |
|---|---|---|
| Simulation `IngressRoute` added for `/trajectory`. | Expose trajectory WebSocket via Traefik. | Dashboard can connect to trajectory endpoint. |
| `rmf-strip-trajectory` middleware applied. | Backend expects stripped path. | Prevents WebSocket path mismatch. |
| Route gated by `ENABLE_RMF_SIM`. | Simulation and core modes should be separate. | Default mode deploys simulation trajectory service. |

### `rmf-core-modules.yaml`

| Change | Why | Operational Impact |
|---|---|---|
| Core trajectory visualizer `IngressRoute` added. | Expose trajectory service in non-simulation mode. | `/trajectory` targets visualizer when `ENABLE_RMF=true`. |
| `rmf-strip-trajectory` middleware applied. | Backend expects stripped path. | Prevents trajectory route mismatch. |
| Route gated by `ENABLE_RMF`. | Core mode is separate from simulation mode. | Operators must choose one mode. |

---

## 6. New Components Introduced

### `certificates.yaml`

Purpose: Creates explicit cert-manager certificates for Traefik `IngressRoute` TLS.

Dependencies:

| Dependency | Required State |
|---|---|
| cert-manager CRDs | Installed |
| `letsencrypt-prod` ClusterIssuer | Ready |
| DNS | `rmf.openkubes.ai` resolves to Traefik ingress |
| HTTP01 path | Reachable from Let's Encrypt |

Failure scenarios:

| Failure | Symptom | Resolution |
|---|---|---|
| Missing ClusterIssuer | Certificate remains `Ready=False`. | Create/fix `letsencrypt-prod`. |
| DNS not resolving | ACME challenge fails. | Correct DNS record before retrying. |
| Traefik not routing HTTP01 | Certificate order/challenge fails. | Validate cert-manager solver ingress class. |

### `traefik-middlewares.yaml`

Purpose: Defines reusable Traefik middlewares for API and trajectory path rewriting.

Resources:

| Resource | Function |
|---|---|
| `rmf-strip-api` | Removes `/rmf/api/v1`. |
| `rmf-strip-trajectory` | Removes `/trajectory`. |

Failure scenarios:

| Failure | Symptom | Resolution |
|---|---|---|
| Middleware missing | API returns 404 or login loop occurs. | Confirm middleware exists in `rmf` namespace. |
| Wrong ingress class | Traefik ignores middleware. | Confirm `kubernetes.io/ingress.class: traefik`. |
| Wrong prefix list | Backend receives malformed path. | Keep non-trailing prefixes only. |

### `http-redirect.yaml`

Purpose: Redirects plain HTTP traffic to HTTPS using Traefik.

Resources:

| Resource | Function |
|---|---|
| `redirect-https` Middleware | Performs permanent redirect to HTTPS. |
| `http-redirect` IngressRoute | Matches HTTP host on `web` entrypoint. |

Failure scenarios:

| Failure | Symptom | Resolution |
|---|---|---|
| Traefik `web` entrypoint unavailable | HTTP does not redirect. | Validate Traefik entrypoint configuration. |
| Dashboard service missing | Route backend reference may be invalid. | Deploy full chart or adjust backend service. |

### `service-monitor.yaml`

Purpose: Integrates RMF API metrics with an existing Prometheus Operator deployment.

Resources:

| Resource | Function |
|---|---|
| `ServiceMonitor/rmf-web-rmf-server` | Scrapes API `/metrics`. |
| `ConfigMap/rmf-grafana-dashboards` | Placeholder Grafana dashboard ConfigMap discoverable by sidecar. |

Failure scenarios:

| Failure | Symptom | Resolution |
|---|---|---|
| Prometheus does not select ServiceMonitor | Target missing in Prometheus. | Update `monitoring.prometheusRelease`. |
| Service port not named | ServiceMonitor target missing. | Ensure service port is `name: http`. |
| API has no `/metrics` endpoint | Scrape fails. | Verify API server metrics support. |

### `grafana-dashboards-api-server.yaml`

Purpose: Deploys a Grafana dashboard for RMF API server metrics, auto-discovered by the Grafana sidecar.

Resources:

| Resource | Function |
|---|---|
| `ConfigMap/rmf-grafana-dashboards-api-server` | 9-panel dashboard: Request Rate, Latency (P50/P95/P99), Memory Usage, CPU Usage, Open File Descriptors, Request Data Rate, Response Data Rate, Python Garbage Collector |

Dependencies:

| Dependency | Required State |
|---|---|
| Grafana with sidecar | Sidecar configured with label selector `grafana_dashboard: "1"` |
| Prometheus scraping `/metrics` | ServiceMonitor must be active |
| ConfigMap namespace | Must be `monitoring` |

Failure scenarios:

| Failure | Symptom | Resolution |
|---|---|---|
| Dashboard not appearing in Grafana | ConfigMap is in wrong namespace or missing label | Move ConfigMap to `monitoring` namespace, add `grafana_dashboard: "1"` label |

### `grafana-dashboards-rmf-namespace.yaml`

Purpose: Deploys a Grafana dashboard for namespace-level pod resource usage, auto-discovered by the Grafana sidecar.

Resources:

| Resource | Function |
|---|---|
| `ConfigMap/rmf-grafana-dashboards-namespace` | 6-panel dashboard: CPU Usage by Pod, Memory Usage by Pod, Pod Status, Network Receive by Pod, Network Transmit by Pod, Restart Count by Pod |

Dependencies: Same as api-server dashboard above.

Failure scenarios: Same as api-server dashboard above.

---

## 7. Deployment Guide

Most commands in this section are also available as Makefile targets. Run `make help` at the repo root to list them.

> **Values overlay:** since 2026-07-17 the Makefile accepts a `VALUES`
> variable, threaded into `install`/`upgrade`/`dry-run`/`template`/`lint`/
> `validate`/`rerun-keycloak-setup` as `-f $(VALUES)`. The RKE2 profile
> commands below use the chart's committed defaults directly (no `VALUES`
> needed, since those defaults *are* the RKE2 profile); other profiles pass
> their own overlay, e.g. `make install VALUES=charts/rmf-deployment/values-ok2-rmf.yaml
> NAMESPACE=rmf` — see [13. ok2-rmf (Talos) Profile Variant](#13-ok2-rmf-talos-profile-variant).

### Prerequisites

Validate the platform before deploying:

```bash
kubectl get nodes
```

```bash
kubectl get crd ingressroutes.traefik.io middlewares.traefik.io
```

```bash
kubectl get crd certificates.cert-manager.io
```

```bash
kubectl get crd servicemonitors.monitoring.coreos.com
```

```bash
kubectl get clusterissuer letsencrypt-prod
```

Validate DNS:

```bash
nslookup rmf.openkubes.ai
```

Validate Helm rendering locally:

```bash
helm lint charts/rmf-deployment
```

```bash
helm template rmf charts/rmf-deployment --namespace rmf > /tmp/rmf-rendered.yaml
```

### Namespace Creation

```bash
kubectl create namespace rmf --dry-run=client -o yaml | kubectl apply -f -
```

### Install

```bash
helm upgrade --install rmf charts/rmf-deployment \
  --namespace rmf \
  --create-namespace
```

### Wait for Bootstrap

```bash
kubectl -n rmf wait --for=condition=Available --timeout=5m deployment/keycloak
```

```bash
kubectl -n rmf wait --for=condition=Complete --timeout=5m job/keycloak-setup
```

```bash
kubectl -n rmf wait --for=condition=Available --timeout=5m deployment/rmf-web-rmf-server
```

```bash
kubectl -n rmf wait --for=condition=Available --timeout=5m deployment/rmf-web-dashboard
```

Simulation mode is enabled by default:

```bash
kubectl -n rmf wait --for=condition=Available --timeout=5m deployment/rmf-sim
```

### Upgrade

```bash
helm upgrade rmf charts/rmf-deployment --namespace rmf
```

For a dry run:

```bash
helm upgrade rmf charts/rmf-deployment \
  --namespace rmf \
  --dry-run \
  --debug
```

### Rollback

List revisions:

```bash
helm history rmf --namespace rmf
```

Rollback to a previous revision:

```bash
helm rollback rmf <REVISION> --namespace rmf
```

### Server-Side Validation

If cluster access permits server-side dry runs:

```bash
helm template rmf charts/rmf-deployment --namespace rmf \
  | kubectl apply --dry-run=server -f -
```

---

## 8. Validation Checklist

| Check | Command | Expected Result |
|---|---|---|
| Helm release installed | `helm status rmf -n rmf` | Status is `deployed`. |
| Pods healthy | `kubectl get pods -n rmf` | Pods are `Running` or setup job is `Completed`. |
| Keycloak setup complete | `kubectl get job keycloak-setup -n rmf` | Completion count is `1/1`. |
| Certificates issued | `kubectl get certificate -n rmf` | Certificates show `READY=True`. |
| Traefik routes exist | `kubectl get ingressroute -n rmf` | Expected routes are present. |
| Middlewares exist | `kubectl get middleware -n rmf` | `redirect-https`, `rmf-strip-api`, `rmf-strip-trajectory`. |
| API service port named | `kubectl get svc rmf-web-rmf-server -n rmf -o yaml` | Port name is `http`. |
| ServiceMonitor exists | `kubectl get servicemonitor -n rmf` | `rmf-web-rmf-server` exists. |
| Dashboard reachable | Browser/curl `https://rmf.openkubes.ai/dashboard` | Dashboard loads. |
| Keycloak reachable | Browser/curl `https://rmf.openkubes.ai/auth` | Keycloak responds. |
| API route protected | Check route match below | `_internal` is excluded. |

Route validation:

```bash
kubectl -n rmf get ingressroute rmf-web-rmf-server -o yaml
```

Expected match:

```text
Host(`rmf.openkubes.ai`) && (Path(`/rmf/api/v1`) || PathPrefix(`/rmf/api/v1/`)) && !PathPrefix(`/rmf/api/v1/_internal`)
```

Certificate validation:

```bash
kubectl -n rmf describe certificate rmf-web-ingress-tls
```

```bash
kubectl -n rmf get secret rmf-web-ingress-tls
```

ServiceMonitor validation:

```bash
kubectl -n rmf get servicemonitor rmf-web-rmf-server -o yaml
```

---

## 9. Troubleshooting

| Symptom | Cause | Investigation | Resolution |
|---|---|---|---|
| HTTPS shows `TRAEFIK DEFAULT CERT` | TLS secret is not ready, or (RKE2 profile only) `tls.useTraefikDefaultCertificate` is unintentionally `true`. | `kubectl get ingressroute,certificate -n rmf` | Confirm certificate readiness; confirm `tls.useTraefikDefaultCertificate` matches intent for this profile. |
| All public routes 404 despite `IngressRoute`/`Certificate` existing and looking correct | `kubernetes.io/ingress.class` annotation present on an `IngressRoute` object — Traefik v3 does not support IngressClass filtering on `IngressRoute` and silently drops the route entirely. Found on `ok2-rmf`, Traefik v3.7.6 / chart 41.0.2, 2026-07-17. | `kubectl -n <ns> get ingressroute <name> -o yaml` — check `metadata.annotations`; cross-check against Traefik's router API/logs for the route being absent, not just erroring. | Remove `kubernetes.io/ingress.class` from every `IngressRoute` object (the chart no longer sets it, as of 2026-07-17). `Middleware` objects are unaffected — leave that annotation as-is there. |
| Certificate stuck `Ready=False` | DNS, ClusterIssuer, or ACME challenge failure. | `kubectl describe certificate <name> -n rmf`; `kubectl get challenge,order -A` | Fix DNS/issuer/solver, then allow cert-manager to retry. |
| Dashboard login redirects incorrectly | Keycloak external URL mismatch. | Inspect Keycloak env and browser redirect URL. | Confirm `baseUrl` and `KC_*` values use `https://rmf.openkubes.ai/auth`. |
| Login loop after authentication | API receives unstripped `/rmf/api/v1` path or middleware missing. | `kubectl get middleware rmf-strip-api -n rmf`; Traefik logs. | Ensure `IngressRoute` references `rmf-strip-api`. |
| API returns 404 for normal public path | Prefix stripping or route match is wrong. | `kubectl describe ingressroute rmf-web-rmf-server -n rmf` | Confirm route match and middleware prefix `/rmf/api/v1`. |
| `/rmf/api/v1/_internal` reachable externally | Route match is too broad. | Inspect API IngressRoute match. | Restore `!PathPrefix('/rmf/api/v1/_internal')`. |
| Trajectory WebSocket fails | `rmf-strip-trajectory` missing or wrong backend mode. | `kubectl get ingressroute rmf-sim -n rmf`; dashboard network tab. | Confirm simulation/core mode and middleware. |
| ServiceMonitor target missing | Prometheus selector label mismatch. | Inspect Prometheus ServiceMonitor selector and rendered labels. | Set `monitoring.prometheusRelease` to the platform release label. |
| Keycloak setup job fails | Keycloak not ready, RBAC issue, or setup image failure. | `kubectl logs job/keycloak-setup -n rmf` | Fix underlying issue and rerun Helm upgrade or recreate job. |
| API server crash loops due to missing JWT key | Keycloak setup job has not completed. | `kubectl get configmap jwt-pub-key -n rmf -o yaml` | Wait for setup job, then restart API deployment. |
| PVCs pending | No default StorageClass or insufficient storage. | `kubectl get pvc -n rmf`; `kubectl get storageclass` | Configure default StorageClass or set storage class explicitly. |

Useful log commands:

```bash
kubectl -n rmf logs deployment/keycloak
```

```bash
kubectl -n rmf logs job/keycloak-setup
```

```bash
kubectl -n rmf logs deployment/rmf-web-rmf-server
```

```bash
kubectl -n rmf logs deployment/rmf-web-dashboard
```

```bash
kubectl -n rmf logs deployment/rmf-sim
```

---

## 10. Security Considerations

### TLS

All public routes should be served over HTTPS using cert-manager-issued certificates. HTTP is redirected to HTTPS by Traefik.

Operational recommendations:

| Recommendation | Reason |
|---|---|
| Monitor certificate expiry and renewal. | Prevent service outage. |
| Use ClusterIssuer only after DNS is confirmed. | Avoid Let's Encrypt rate limits. |
| Keep HTTP01 solver restricted to the expected ingress class. | Avoid challenge routing failures. |

### Keycloak

Keycloak is the identity provider for dashboard/API authentication.

Recommendations:

| Recommendation | Reason |
|---|---|
| Replace default admin password before handover. | Current admin password is hardcoded in `values.yaml`. |
| Back up Keycloak PostgreSQL. | Realm/client/user config is persistent state. |
| Keep `baseUrl` and Keycloak issuer aligned. | API JWT validation depends on issuer match. |

### RBAC

The Keycloak setup job has scoped permissions to read required secrets, observe Keycloak deployment status, and update the `jwt-pub-key` ConfigMap. Avoid broadening these permissions unless the setup process changes.

### Internal API Protection

The internal API endpoint is intended for in-cluster service communication:

```text
ws://rmf-web-rmf-server:8000/_internal
```

The public route explicitly excludes:

```text
/rmf/api/v1/_internal
```

Do not remove this exclusion.

---

## 11. Operations Runbook

### Restart API Server

```bash
kubectl -n rmf rollout restart deployment/rmf-web-rmf-server
```

```bash
kubectl -n rmf rollout status deployment/rmf-web-rmf-server
```

### Restart Dashboard

```bash
kubectl -n rmf rollout restart deployment/rmf-web-dashboard
```

```bash
kubectl -n rmf rollout status deployment/rmf-web-dashboard
```

### Restart Keycloak

```bash
kubectl -n rmf rollout restart deployment/keycloak
```

```bash
kubectl -n rmf rollout status deployment/keycloak
```

### Rerun Keycloak Setup

The setup job has `ttlSecondsAfterFinished`, so it may disappear after completion. To trigger setup again, run a Helm upgrade:

```bash
helm upgrade rmf charts/rmf-deployment --namespace rmf
```

If the existing job is still present and failed:

```bash
kubectl -n rmf delete job keycloak-setup
```

```bash
helm upgrade rmf charts/rmf-deployment --namespace rmf
```

### Certificate Renewal Check

```bash
kubectl -n rmf get certificate
```

```bash
kubectl -n rmf describe certificate rmf-web-ingress-tls
```

If renewal fails:

```bash
kubectl get order,challenge -A
```

```bash
kubectl -n cert-manager logs deployment/cert-manager
```

### Helm Upgrade Workflow

1. Render locally:

   ```bash
   helm lint charts/rmf-deployment
   ```

   ```bash
   helm template rmf charts/rmf-deployment --namespace rmf > /tmp/rmf-rendered.yaml
   ```

2. Dry run:

   ```bash
   helm upgrade rmf charts/rmf-deployment --namespace rmf --dry-run --debug
   ```

3. Apply:

   ```bash
   helm upgrade rmf charts/rmf-deployment --namespace rmf
   ```

4. Validate:

   ```bash
   helm status rmf -n rmf
   ```

   ```bash
   kubectl get pods,ingressroute,certificate,servicemonitor -n rmf
   ```

### Rollback Workflow

```bash
helm history rmf -n rmf
```

```bash
helm rollback rmf <REVISION> -n rmf
```

```bash
kubectl get pods -n rmf
```

### Monitoring Checks

```bash
kubectl -n rmf get servicemonitor rmf-web-rmf-server -o yaml
```

```bash
kubectl -n rmf get svc rmf-web-rmf-server -o yaml
```

In Prometheus, confirm that the target for `rmf-web-rmf-server` is present and healthy.

### Backup Considerations

The chart creates PostgreSQL PVCs for:

| PVC | Data |
|---|---|
| `keycloak-db` | Keycloak state |
| `rmf-web-rmf-server-db` | RMF API server state |

The environments should define:

| Requirement | Recommendation |
|---|---|
| Backup schedule | Daily minimum, adjusted to RPO. |
| Restore test | Run periodically in non-production. |
| Snapshot retention | Align with customer/platform policy. |
| StorageClass | Explicitly set or document default StorageClass. |

---

## 12. Appendix

### Component Inventory

| Component | Image Value |
|---|---|
| RMF base | `rmf.RMF_IMAGE` |
| RMF site | `rmf.RMF_SITE_IMAGE` |
| RMF simulation | `rmf_sim.RMF_SIM_IMAGE` |
| RMF API server | `rmf_web.API_SERVER_IMAGE` |
| RMF dashboard | `rmf_web.DASHBOARD_IMAGE` |
| Keycloak setup | `keycloak.KEYCLOAK_SETUP_IMAGE` |
| Keycloak | `keycloak.KEYCLOAK_IMAGE` |
| PostgreSQL | `rmf_web.POSTGRES_IMAGE`, `keycloak.POSTGRES_IMAGE` |

### Ingress Routes

| Route | Resource | Backend | Middleware | TLS Secret |
|---|---|---|---|---|
| HTTP `rmf.openkubes.ai` | `http-redirect` | `rmf-web-dashboard:80` | `redirect-https` | None |
| `/dashboard` | `rmf-web-dashboard` | `rmf-web-dashboard:80` | None | `rmf-web-ingress-tls` |
| `/auth` | `keycloak` | `keycloak:8080` | None | `rmf-web-ingress-tls` |
| `/rmf/api/v1` | `rmf-web-rmf-server` | `rmf-web-rmf-server:8000` | `rmf-strip-api` | `rmf-web-ingress-tls` |
| `/trajectory` in simulation mode | `rmf-sim` | `rmf-sim:8006` | `rmf-strip-trajectory` | `rmf-sim-ingress-tls` |
| `/trajectory` in core mode | `rmf-trajectory-visualizer` | `rmf-trajectory-visualizer:8006` | `rmf-strip-trajectory` | `rmf-trajectory-visualizer-ingress-tls` |

### Certificate Inventory

| Certificate | DNS Name | Secret | Render Condition |
|---|---|---|---|
| `rmf-web-ingress-tls` | `rmf.openkubes.ai` | `rmf-web-ingress-tls` | `ingress.provider=traefik`, `tls.enabled=true`, `tls.useTraefikDefaultCertificate=false` |
| `rmf-sim-ingress-tls` | `rmf.openkubes.ai` | `rmf-sim-ingress-tls` | same as above |
| `rmf-trajectory-visualizer-ingress-tls` | `rmf.openkubes.ai` | `rmf-trajectory-visualizer-ingress-tls` | same as above, and `ENABLE_RMF=true` |

> Since 2026-07-17, when `tls.useTraefikDefaultCertificate=true` none of these `Certificate` resources render at all — every `IngressRoute`'s `tls:` block is empty (`tls: {}`) and Traefik terminates with its own default certificate instead. Used by profiles without cert-manager (e.g. `ok2-rmf`).

### Exposed Services

| Public URL | Purpose |
|---|---|
| `https://rmf.openkubes.ai/dashboard` | RMF dashboard |
| `https://rmf.openkubes.ai/auth` | Keycloak |
| `https://rmf.openkubes.ai/rmf/api/v1` | RMF public API |
| `wss://rmf.openkubes.ai/trajectory` | Trajectory WebSocket |

### Configurable Values Reference

| Value | Default in RKE2 Deployment | Description |
|---|---|---|
| `hostName` | `rmf.openkubes.ai` | Public DNS host. |
| `baseUrl` | `https://rmf.openkubes.ai` | Public base URL used by Keycloak, dashboard, and API config. |
| `ENABLE_RMF_SIM` | `true` | Enables simulation deployment and `/trajectory` route to `rmf-sim`. |
| `ENABLE_RMF` | `false` | Enables core RMF modules and trajectory visualizer. |
| `CERT_MANAGER_ISSUER` | `letsencrypt-prod` | cert-manager ClusterIssuer name. |
| `ingress.provider` | `traefik` | Selects Traefik CRD rendering. Replaces the old flat `ingressClassName` key (2026-07-17). |
| `ingress.className` | `traefik` | Ingress-class annotation value on `Middleware`/generic `Ingress`; not applied to `IngressRoute`. |
| `tls.enabled` | `true` | Whether TLS is configured on ingress at all. |
| `tls.useTraefikDefaultCertificate` | `false` | `true` skips cert-manager `Certificate` resources and uses Traefik's own default certificate instead. |
| `monitoring.enabled` | `true` | Enables ServiceMonitor and Grafana dashboard ConfigMap. |
| `monitoring.prometheusRelease` | `kube-prometheus` | Label used for Prometheus ServiceMonitor discovery. |
| `global.REGISTRY_RMF` | `ghcr.io/open-rmf/rmf_deployment_template` | Image registry prefix. |
| `global.DEPLOYMENT_IMAGE_TAG` | `latest` | Image tag. |
| `global.ROS_DOMAIN_ID` | `15` | ROS 2 domain ID. |
| `global.RMW_IMPLEMENTATION` | `rmw_cyclonedds_cpp` | ROS middleware implementation. |
| `global.RMF_SERVER_URI` | `ws://rmf-web-rmf-server:8000/_internal` | Internal API WebSocket URI. |

### Dashboard Reference

#### API Server Dashboard (`rmf-grafana-dashboards-api-server`)

| Panel | PromQL Pattern | Unit |
|---|---|---|
| Request Rate | `rate(http_requests_total{namespace="rmf",pod=~"rmf-web-rmf-server.*"}[5m])` | req/s |
| Latency P50 | `histogram_quantile(0.5, sum by(le)(rate(http_request_duration_seconds_bucket{namespace="rmf",pod=~"rmf-web-rmf-server.*"}[5m])))` | s |
| Latency P95 | `histogram_quantile(0.95, sum by(le)(rate(http_request_duration_seconds_bucket{namespace="rmf",pod=~"rmf-web-rmf-server.*"}[5m])))` | s |
| Latency P99 | `histogram_quantile(0.99, sum by(le)(rate(http_request_duration_seconds_bucket{namespace="rmf",pod=~"rmf-web-rmf-server.*"}[5m])))` | s |
| Memory Usage | `process_resident_memory_bytes{namespace="rmf",pod=~"rmf-web-rmf-server.*"}` | bytes |
| CPU Usage | `rate(process_cpu_seconds_total{namespace="rmf",pod=~"rmf-web-rmf-server.*"}[5m])` | percent |
| Open File Descriptors | `process_open_fds{namespace="rmf",pod=~"rmf-web-rmf-server.*"}` | count |
| Request Data Rate | `rate(http_request_size_bytes_sum{namespace="rmf",pod=~"rmf-web-rmf-server.*"}[5m])` | B/s |
| Response Data Rate | `rate(http_response_size_bytes_sum{namespace="rmf",pod=~"rmf-web-rmf-server.*"}[5m])` | B/s |
| Python GC Objects | `sum by(pod) (python_gc_objects_collected_total{namespace="rmf",pod=~"rmf-web-rmf-server.*"})` | objects |

#### Namespace Dashboard (`rmf-grafana-dashboards-namespace`)

| Panel | PromQL Pattern | Unit |
|---|---|---|
| CPU Usage by Pod | `sum by(pod) (rate(container_cpu_usage_seconds_total{namespace="rmf",container!=""}[5m]))` | percentunit |
| Memory Usage by Pod | `sum by(pod) (container_memory_working_set_bytes{namespace="rmf",container!=""})` | bytes |
| Pod Status | `count by(phase) (kube_pod_status_phase{namespace="rmf"} == 1 and on(pod) kube_pod_created{namespace="rmf"})` | count |
| Network Receive by Pod | `sum by(pod) (rate(container_network_receive_bytes_total{namespace="rmf"}[5m]))` | B/s |
| Network Transmit by Pod | `sum by(pod) (rate(container_network_transmit_bytes_total{namespace="rmf"}[5m]))` | B/s |
| Restart Count by Pod | `max by(pod) (kube_pod_container_status_restarts_total{namespace="rmf"} and on(pod) kube_pod_status_phase{namespace="rmf",phase="Running"} == 1)` | count |

---

## 13. ok2-rmf (Talos) Profile Variant

The same chart runs on `ok2-rmf`, a bare-metal Talos cluster (three nodes,
Cilium CNI) registered under ADR-Platform-013, as the first real deployment
target for ADR-Platform-019 (Robotics Fleet Orchestration). This is a
simulation/integration smoke deployment, not a production baseline — ADR-019's
production acceptance gates remain open.

### Profile Differences

| Area | RKE2 Profile (this guide) | `ok2-rmf` Profile |
|---|---|---|
| Kubernetes | RKE2 | Talos |
| Hostname | `rmf.openkubes.ai` | `rmf.openkubes.local` |
| DNS | Real DNS record | `/etc/hosts` on each operator machine, pointed at a node IP |
| TLS | cert-manager + `letsencrypt-prod` `ClusterIssuer` | No cert-manager installed; `tls.useTraefikDefaultCertificate: true` — Traefik's own self-signed default certificate. Browsers show a certificate warning; this is expected. |
| Ingress access | Standard ports via a real LoadBalancer/DNS | NodePort — see [Access via NodePort](#access-via-nodeport) below |
| Monitoring | `monitoring.enabled: true`, existing kube-prometheus-stack | `monitoring.enabled: false` — Prometheus Operator/`ServiceMonitor` CRD not installed on `ok2-rmf` yet (tracked separately, OK-79) |
| RMF mode | Either, per site | `ENABLE_RMF_SIM: true` / `ENABLE_RMF: false` (simulation only) |
| Credentials | Chart defaults (documented as needing replacement before handover, see [Security Considerations](#10-security-considerations)) | Freshly generated per-installation, not the committed defaults |
| Values | Chart defaults, no overlay | `values-ok2-rmf.yaml` — uncommitted, gitignored |

### `values-ok2-rmf.yaml` Overlay

```yaml
hostName: rmf.openkubes.local
baseUrl: https://rmf.openkubes.local

ENABLE_RMF_SIM: true
ENABLE_RMF: false

ingress:
  provider: traefik
  className: ok-ingress

tls:
  enabled: true
  useTraefikDefaultCertificate: true

monitoring:
  enabled: false

rmf_web:
  API_SERVER_DB_PASSWD: <generated>
  ADMIN_PASSWD: <generated>

keycloak:
  KEYCLOAK_ADMIN_PASSWD: <generated>
  KEYCLOAK_DB_PASSWD: <generated>
```

Deploy with the Makefile's `VALUES` override:

```bash
make install VALUES=charts/rmf-deployment/values-ok2-rmf.yaml NAMESPACE=rmf
make wait NAMESPACE=rmf
```

### Access via NodePort

`ok2-rmf` has no LoadBalancer controller (e.g. MetalLB), so Traefik's
`Service` (`type: LoadBalancer`) never gets an `EXTERNAL-IP` — it's reachable
only via its NodePorts (`30080` HTTP, `30443` HTTPS) on any node's internal
IP, from a network/VPN that actually routes to that IP range.

`/etc/hosts`:
```
<node-internal-ip>   rmf.openkubes.local
```

Browser URLs need the NodePort explicitly, e.g.
`https://rmf.openkubes.local:30443/dashboard` — plain `:443` will not work.

If a request to the NodePort hangs/times out (rather than a cert warning or
a 404), suspect a firewall/security-group between the operator's network and
`ok2-rmf` that allows the Kubernetes API port but not the NodePort range —
this is an infrastructure issue, not a chart issue. `kubectl` working while a
raw TCP test to `<node-ip>:30443` hangs is the diagnostic signature.

### Known Issue: `ingress-class` Annotation on `IngressRoute`

**Symptom:** every public route (`/dashboard`, `/auth`, `/rmf/api/v1`,
`/trajectory`) returned 404, despite `IngressRoute`, `Service`, and backend
Pods all existing and looking correct, and despite the earlier NodePort
firewall issue above being separately ruled out.

**Root cause:** every `IngressRoute` template carried
`kubernetes.io/ingress.class: {{ .Values.ingress.className | quote }}` in
its annotations, inherited from the belief documented (incorrectly, until
2026-07-17) in [4. Infrastructure Components → Traefik](#traefik) that
Traefik's Kubernetes CRD provider needs this annotation to avoid ignoring
routes. In fact the opposite is true for `IngressRoute`: it does not support
IngressClass filtering at all, and Traefik v3 silently drops any
`IngressRoute` carrying that annotation. Confirmed on `ok2-rmf`, Traefik
v3.7.6 / chart 41.0.2. `Middleware` objects were not affected — only
`IngressRoute`.

**Fix:** removed `kubernetes.io/ingress.class` from all 6 `IngressRoute`
blocks in the chart (`rmf-web.yaml` ×2, `rmf-sim.yaml`, `rmf-core-modules.yaml`,
`keycloak.yaml`, `http-redirect.yaml`'s `IngressRoute`). Left untouched on
the 3 `Middleware` objects (`redirect-https`, `rmf-strip-api`,
`rmf-strip-trajectory`) and the generic/nginx `Ingress` branch, where the
annotation is valid. Applied live via `kubectl annotate ... "kubernetes.io/ingress.class-"`
as an immediate fix, then via `helm upgrade` once the chart itself was
corrected — the manual `kubectl annotate` alone would not have survived the
next upgrade, since Helm re-renders the annotation from the template on
every release.

**If you hit this again:** check whether an `IngressRoute` you added (or an
upstream merge that reintroduces one) carries `kubernetes.io/ingress.class`.
It shouldn't. See the corresponding row in
[9. Troubleshooting](#9-troubleshooting).

