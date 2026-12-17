# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

Workloads installed onto a homelab Kubernetes cluster. Most components use Helm values and charts,
deployed with plain `helm` via `./deploy.sh`; n8n uses Terraform. One folder per component:

- `longhorn/` — `values.yaml` for the Longhorn chart, giving replicated block storage built from
  each node's local disk. See `docs/longhorn.md`.
- `nfs/` — `values.yaml` for `csi-driver-nfs`, including the `nfs` StorageClass backed by the
  rasppi NAS. See `docs/nfs.md`.
- `openbao/` — `values.yaml` for the OpenBao chart in **dev mode**: a single in-memory,
  auto-unsealed server (plus the agent injector and UI Service). All secrets are lost whenever the
  `openbao-0` pod restarts; the root token is `server.dev.devRootToken` (`root`).
- `n8n/` — n8n as plain Kubernetes resources managed by Terraform: a single-replica Deployment on
  SQLite with its data on a 5Gi `longhorn` PVC. The credential encryption key is kept in Terraform
  state; losing the state while keeping the PVC makes stored credentials unreadable. See `docs/n8n.md`.
- `otf/` — a local umbrella chart: the `otfd` chart (OTF, an open-source Terraform Cloud/Enterprise
  alternative) as a dependency, plus its own Postgres StatefulSet on a Longhorn PVC, generated
  credentials, and a private CA + server cert for the Traefik Ingress at
  `https://otf.homelab.internal`. See `docs/otf.md`.
- `forgejo/` — a local umbrella chart: the upstream `forgejo` chart (OCI, `code.forgejo.org`) as a
  dependency on SQLite with a 10Gi `longhorn` PVC, plus a generated admin Secret and a private CA +
  server cert for the Traefik Ingress at `https://forgejo.homelab.internal`; git-over-SSH on port
  2222 of every node via ServiceLB. See `docs/forgejo.md`.

(A previous `grafana/` component shipped telemetry to Grafana Cloud via the `k8s-monitoring` chart;
it was removed 2026-09-21 before it was ever successfully redeployed post cluster-rebuild.)

## Commands

For Helm components, from the repo root:

```
./deploy.sh <component>            # diff against the cluster (default)
./deploy.sh <component> apply      # helm upgrade --install
./deploy.sh <component> template   # print rendered manifests
helm lint otf -f otf/values.yaml   # lint the local chart
```

Chart versions, release names and namespaces are pinned in `deploy.sh`; values live in each
Helm component's `values.yaml`. There is no test suite or CI — validate with `./deploy.sh <c> diff`.
After changing `otf/Chart.yaml` or `forgejo/Chart.yaml` dependencies run `helm dependency update <component>`.

For n8n, run `terraform init`, `terraform validate` and `terraform plan` from `n8n/`;
use `terraform apply` to deploy.

## Configuration

- `homelab.yaml` (repo root, gitignored) is the kubeconfig `deploy.sh` uses (unless `KUBECONFIG`
  is set); it contains live cluster client-certificate credentials. Treat it, `otf/secrets.yaml`
  and `terraform.tfstate*` as secrets — never print their contents or paste them
  into commits, PRs, or chat. It must be regenerated from a live node
  (`/etc/rancher/k3s/k3s.yaml`, world-readable) after any cluster rebuild, with its `server:` field
  pointed at the control-plane VIP (`192.168.39.20`) instead of `127.0.0.1`.
- `otf/secrets.yaml` (gitignored) holds OTF's site-admin token (`otfd.siteToken`); `deploy.sh`
  creates it on first use. All other OTF secrets are generated in-cluster by the chart (Helm
  `lookup` keeps them stable across upgrades) and annotated `helm.sh/resource-policy: keep`.
- n8n defaults to `n8n/homelab.yaml` for its kubeconfig; its Terraform state contains the
  encryption key and must be preserved alongside the PVC data.

## Underlying cluster

`longhorn/` deploys *onto* an existing 3-node k3s cluster that isn't managed by this repo. See
`docs/` for its node inventory, network config, k3s bootstrap details, and the control-plane VIP
setup.

## Architecture notes

- `persistence.defaultClass` is left `false` in `longhorn/values.yaml` so it doesn't
  conflict with k3s's built-in `local-path-provisioner`, which stays the default StorageClass —
  request Longhorn explicitly with `storageClassName: longhorn` on a PVC.
- Longhorn data lives on each node's root filesystem (`/var/lib/longhorn`), not the leftover
  unmounted data disks present on two of the three nodes — see `docs/longhorn.md` for why.
- Longhorn requires `open-iscsi`/`iscsid` running on every node; this is host OS state (like the
  k3s install itself), not tracked by this repo, and must be reinstalled after any node rebuild.
