# OpenRMF deployment chart

This chart does not ship usable credential defaults. RMF Web always requires:

```yaml
rmf_web:
  API_SERVER_DB_PASSWD: <generated>
  ADMIN_PASSWD: <generated>
```

The default bundled-Keycloak mode additionally requires:

```yaml
keycloak:
  KEYCLOAK_ADMIN_PASSWD: <generated>
  KEYCLOAK_DB_PASSWD: <generated>
```

Supply them through a protected values file or a secret-backed deployment
mechanism such as Crossplane provider-helm `set[].valueFrom.secretKeyRef`.
Environment-specific `values-*.yaml` files are excluded from packaged chart
archives by `.helmignore`.

## External Keycloak

The bundled Keycloak remains enabled by default. To use an externally managed
Keycloak realm instead, disable it and provide the public dashboard URL, exact
token issuer, and realm signing public key:

```yaml
keycloak:
  enabled: false
  externalUrl: https://keycloak.example.internal
  issuer: https://keycloak.example.internal/realms/rmf-web
  jwtPublicKey: |-
    -----BEGIN PUBLIC KEY-----
    <realm signing public key>
    -----END PUBLIC KEY-----
```

`externalUrl` is configured without a trailing slash; the chart keeps the
dashboard's existing trailing slash when rendering `KEYCLOAK_URL`. `issuer`
must match the token's `iss` claim exactly. The external realm must already
provide the `rmf-web` realm and a public `dashboard` client whose root URL is
the RMF base URL, redirect URIs allow `<baseUrl>/*`, and web origins allow the
RMF base URL. Tokens for that client must carry the `dashboard` audience, and
the realm must provide the `admin` user expected by RMF Web. The bundled setup
also creates a `smart_cart` client, but no runtime workload in this chart
consumes it.

In bundled mode, Helm creates an empty `jwt-pub-key` ConfigMap and the
`keycloak-setup` Job writes the realm key into it. In external mode the Job and
its RBAC are absent, and Helm is the sole writer of that ConfigMap's key data
from `keycloak.jwtPublicKey`. Rotating the external realm signing key requires
updating this value and upgrading the release; otherwise RMF Web will reject
newly signed tokens.

The bundled-only `KEYCLOAK_ADMIN_PASSWD` and `KEYCLOAK_DB_PASSWD` values are
ignored when `enabled=false`. This is intentional for compatibility with
secret-backed releases that already set all four historical chart credentials.
