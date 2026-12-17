# Forgejo (self-hosted Git forge)

[Forgejo](https://forgejo.org/) hosts Git repositories, issues and pull
requests. It is deployed by the `forgejo/` local Helm chart
(`./deploy.sh forgejo apply`); first installed 2026-12-16.

## What's deployed (namespace `forgejo`)

- Helm release `forgejo`: the local umbrella chart in `forgejo/`, which pulls
  in chart `forgejo` 17.3.4 (Forgejo 15.0.13) from
  `oci://code.forgejo.org/forgejo-helm` as a dependency (values under
  `forgejo:` in `forgejo/values.yaml`). One replica, rootless image.
- Storage: a single 10Gi **Longhorn** PVC `forgejo-data` holding the repos,
  the SQLite database, `app.ini` and the level queue. The chart annotates it
  `helm.sh/resource-policy: keep`. Forgejo is down whenever Longhorn is;
  Longhorn backups to the NAS (see longhorn.md) cover this volume.
- Ingress `forgejo` (Traefik) at **`https://forgejo.homelab.internal`**.
- Git over SSH: Service `forgejo-ssh` is a `LoadBalancer`, so k3s ServiceLB
  exposes it on port **2222** of every node IP (port 22 is the nodes' own
  sshd).
- TLS: same scheme as OTF, with its own CA. The chart generates Secret
  `forgejo-ca` (CA cert + key) and Secret `forgejo-tls` (server cert for the
  hostname, signed by that CA, served by Traefik). Both are created once and
  read back with Helm `lookup`, so they don't change on upgrade. The server
  cert is valid for 2 years (expires around 2028-12-16). To renew:
  `kubectl -n forgejo delete secret forgejo-tls && ./deploy.sh forgejo apply`.
- Admin account `forgejo_admin`: its password is generated in-cluster into
  Secret `forgejo-admin` (kept across upgrades via `lookup`). It is only used
  to create the user (`passwordMode: initialOnlyNoReset`), so a password
  changed in the UI later sticks and the Secret then goes stale.
- Self-registration is disabled; create users as the admin
  (Site administration → User accounts).
- Forgejo's own secret keys (`SECRET_KEY`, `INTERNAL_TOKEN`, …) are generated
  by the chart's init container into `app.ini` on the PVC, not into a Secret.
  Losing the PVC loses them along with everything else.

## One-time client setup

1. **DNS.** Point `forgejo.homelab.internal` at any node IP (router DNS or
   `/etc/hosts`):

   ```
   192.168.39.10  forgejo.homelab.internal
   ```

2. **Trust the CA** (for `git` over HTTPS and the browser):

   ```
   kubectl -n forgejo get secret forgejo-ca -o jsonpath='{.data.ca\.crt}' | base64 -d > forgejo/ca.pem
   sudo cp forgejo/ca.pem /usr/local/share/ca-certificates/homelab-forgejo.crt
   sudo update-ca-certificates
   ```

   Or just for git: `git config --global http.https://forgejo.homelab.internal/.sslCAInfo /path/to/forgejo/ca.pem`.

3. **SSH remotes** use port 2222:
   `git clone ssh://git@forgejo.homelab.internal:2222/<owner>/<repo>.git`.
   Add your public key under Settings → SSH / GPG keys first.

## Logging in

```
kubectl -n forgejo get secret forgejo-admin -o jsonpath='{.data.password}' | base64 -d
```

User `forgejo_admin` at `https://forgejo.homelab.internal/user/login`.

## Verification done at install

- `/api/healthz` returned 200 through Traefik on the node IPs, with the
  generated CA validating the certificate.
- `GET /api/v1/user` with the admin credentials returned `forgejo_admin`,
  `is_admin: true`.
- `ssh -p 2222 git@192.168.39.10` reached Forgejo's SSH server (publickey
  auth requested).
- A second `./deploy.sh forgejo diff` showed no changes (generated Secrets
  are stable).

## Notes

- `helm dependency build` pulls the chart from an OCI registry. If your
  `~/.docker/config.json` names a credential helper that isn't installed
  (e.g. `docker-credential-desktop`), helm fails; run it with
  `DOCKER_CONFIG` pointed at a directory holding an empty `config.json`.
