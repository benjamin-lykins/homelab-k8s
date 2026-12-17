# OTF (self-hosted Terraform Cloud alternative)

[OTF](https://github.com/leg100/otf) speaks the Terraform Cloud/Enterprise API.
It stores remote state and runs plans and applies, and you use it with a
normal `cloud {}` block. It is deployed by the `otf/` local Helm chart
(`./deploy.sh otf apply`); first installed 2026-12-15 with Terraform, moved to
plain Helm 2026-12-16.

## What's deployed (namespace `otf`)

- Helm release `otfd`: the local umbrella chart in `otf/`, which pulls in
  chart `otfd` 0.4.2 (OTF 0.6.3) from `https://leg100.github.io/otf-charts`
  as a dependency (values under `otfd:` in `otf/values.yaml`). The older `otf` chart in that repo
  is stale, so don't use it. It runs one replica, and runs execute inside
  the otfd pod (the default executor).
- `otf-postgres`: a single-instance Postgres 17 StatefulSet with a 5Gi
  **Longhorn** PVC (`data-otf-postgres-0`). The chart's bundled Postgres has
  no volume, so it isn't used. Because Longhorn holds the DB, OTF is down
  whenever Longhorn is. Longhorn backups to the NAS (see longhorn.md) cover
  this volume.
- Ingress `otfd` (Traefik) at **`https://otf.homelab.internal`**
  (`otfd.hostname`).
- TLS: the chart generates a small CA (Secret `otf-ca`, cert + key) and a
  server cert for the hostname signed by it (Secret `otf-tls`, served by
  Traefik). Both are created once and then read back with Helm `lookup` on
  every upgrade, so they never change on their own. The server cert is valid
  for 2 years (first issued 2026-12-15, so it expires around 2028-12-15). To
  renew it: `kubectl -n otf delete secret otf-tls && ./deploy.sh otf apply`;
  it is re-signed by the same CA, so clients need no changes.
- Credentials: the DB password and OTF's `secret` are generated in-cluster
  into Secret `otf-credentials` (also kept across upgrades via `lookup`). The
  site-admin token is in `otf/secrets.yaml` (gitignored, `otfd.siteToken`),
  which `deploy.sh` creates on first use; it also ends up in the Helm release
  values. All three Secrets are annotated `helm.sh/resource-policy: keep`, so
  `helm uninstall` leaves them (and the Postgres PVC) in place.

## One-time client setup

1. **DNS.** The hostname must resolve to a node IP. Traefik listens on all
   three, so any of 192.168.39.10/.11/.12 works. Add it to the router's DNS,
   or to `/etc/hosts`:

   ```
   192.168.39.10  otf.homelab.internal
   ```

2. **Trust the CA.** The terraform CLI requires valid HTTPS. Save the CA
   certificate:

   ```
   kubectl -n otf get secret otf-ca -o jsonpath='{.data.ca\.crt}' | base64 -d > otf/ca.pem
   ```

   Then either export
   `SSL_CERT_FILE=/path/to/otf/ca.pem` (this replaces the system bundle for
   that process), or install the CA system-wide:

   ```
   sudo cp otf/ca.pem /usr/local/share/ca-certificates/homelab-otf.crt
   sudo update-ca-certificates
   ```

   Import it into your browser too, or accept the warning once.

## Logging in

- **UI:** go to `https://otf.homelab.internal/admin/login` (also linked as
  "site admin" on `/login`) and enter the site token. Get the token with
  `grep siteToken otf/secrets.yaml`.
- The org **`homelab`** already exists (created at install).
- **CLI:** org tokens can't create runs (the API returns `Forbidden`, as on
  Terraform Cloud). Runs need a user-level token. The only user is the
  built-in site admin, because adding real users needs an identity provider
  (GitHub OAuth or OIDC), which isn't configured. So for now use the site
  token: set `TF_TOKEN_otf_homelab_internal` to the `siteToken` from `otf/secrets.yaml`,
  or paste it into `terraform login otf.homelab.internal`. Verified at
  install.

```hcl
terraform {
  cloud {
    hostname     = "otf.homelab.internal"
    organization = "homelab"
    workspaces { name = "my-workspace" }
  }
}
```

## Verification done at install

- otfd migrated the DB schema (0→24) and `/healthz` returned 200 through
  Traefik on the node IPs. `/.well-known/terraform.json` returned the TFE
  service discovery document.
- A `cloud {}` config with one `terraform_data` resource ran
  `terraform init` + `apply` (Terraform 1.14 CLI) remotely on OTF. The test
  workspace was then deleted.

## Migration from Terraform (2026-12-16)

- The Terraform-created `otf-postgres` StatefulSet couldn't be adopted in
  place (its immutable `volumeClaimTemplates` differed), so it was deleted
  with `--cascade=orphan` and recreated by Helm. The PVC
  `data-otf-postgres-0` and its data were kept; Postgres restarted once, and
  otfd was then restarted to reconnect cleanly.
- The CA cert and key were copied from Terraform state into Secret `otf-ca`,
  so the existing `otf-tls` cert and every client's `ca.pem` stay valid
  (SHA-256 fingerprint `4D:19:94:2A:…:62:51`).
- The existing `otf-credentials`, `otf-tls` and site token were taken over
  unchanged. Verified afterwards: `/healthz` 200, the `homelab` org still in
  the DB, and the site token accepted by `/api/v2/organizations`.

