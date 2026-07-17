# OpenRMF deployment chart

This chart requires four credentials and does not ship usable defaults:

```yaml
rmf_web:
  API_SERVER_DB_PASSWD: <generated>
  ADMIN_PASSWD: <generated>
keycloak:
  KEYCLOAK_ADMIN_PASSWD: <generated>
  KEYCLOAK_DB_PASSWD: <generated>
```

Supply them through a protected values file or a secret-backed deployment
mechanism such as Crossplane provider-helm `set[].valueFrom.secretKeyRef`.
Environment-specific `values-*.yaml` files are excluded from packaged chart
archives by `.helmignore`.
