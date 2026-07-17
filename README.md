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
helm upgrade --install rmf charts/rmf-deployment \
  --namespace rmf \
  --create-namespace \
  -f <secure-values.yaml>
```

Refer to [RKE2-DEPLOYMENT.md](./docs/RKE2-DEPLOYMENT.md) for prerequisites and validation steps.

The secure values source must set all four required credentials:

```yaml
rmf_web:
  API_SERVER_DB_PASSWD: <generated>
  ADMIN_PASSWD: <generated>
keycloak:
  KEYCLOAK_ADMIN_PASSWD: <generated>
  KEYCLOAK_DB_PASSWD: <generated>
```

The chart intentionally contains no usable default passwords. Do not commit
the secure values file.

## Versioned Helm chart releases

The `openrmf-deployment` chart is published as a GitHub release asset. A release
tag must use `openrmf-deployment-v<chart-version>` and match the version in
`charts/rmf-deployment/Chart.yaml` exactly.

For example, after the `openrmf-deployment-v1.0.0` release exists:

```bash
helm upgrade --install rmf \
  https://github.com/openkubes/rmf_deployment_template/releases/download/openrmf-deployment-v1.0.0/openrmf-deployment-1.0.0.tgz \
  --namespace rmf \
  --create-namespace \
  -f <secure-values.yaml>
```

Environment-specific `values-*.yaml` overlays are excluded by `.helmignore`.
The release workflow fails if such a file is found in the packaged archive.
Do not publish an environment overlay or usable credential in a chart release.

## Project Links

- [Upstream Repository](https://github.com/open-rmf/rmf_deployment_template)
- [Open-RMF](https://github.com/open-rmf/rmf)
