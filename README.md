# Open-RMF RKE2 Deployment

This repository is a fork of [open-rmf/rmf_deployment_template](https://github.com/open-rmf/rmf_deployment_template) adapted for production deployment on RKE2 Kubernetes.

Key differences from the upstream deployment:
- **Ingress**: Uses RKE2 Traefik `IngressRoute` CRDs instead of nginx ingress
- **TLS**: Explicit cert-manager `Certificate` CRDs (no ingress-shim dependency)
- **Monitoring**: Integrates with existing kube-prometheus-stack via `ServiceMonitor`
- **Metrics**: Custom `api-server-metrics` image with Prometheus instrumentation and Grafana dashboards

> See the [**RKE2 Deployment Guide**](./docs/RKE2-DEPLOYMENT.md) for full operations, deployment, and troubleshooting documentation.

## Quick Start

```bash
helm upgrade --install rmf charts/rmf-deployment --namespace rmf --create-namespace
```

Refer to [RKE2-DEPLOYMENT.md](./docs/RKE2-DEPLOYMENT.md) for prerequisites and validation steps.

## Project Links

- [Upstream Repository](https://github.com/open-rmf/rmf_deployment_template)
- [Open-RMF](https://github.com/open-rmf/rmf)
