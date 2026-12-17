# Homelab docs

Documentation of the current homelab Kubernetes setup, as distinct from the
Helm components in the repo root (which deploy workloads *onto* this cluster).

- [cluster.md](cluster.md) — node inventory, network config, k3s bootstrap details
- [kube-vip.md](kube-vip.md) — control-plane VIP setup and a gotcha to avoid
- [nfs.md](nfs.md) — `nfs` StorageClass (csi-driver-nfs) backed by the rasppi NAS, plus the Longhorn backup target
- [otf.md](otf.md) — OTF (self-hosted Terraform Cloud alternative) at `https://otf.homelab.internal`, Postgres on Longhorn, private CA
- [rasppi.md](rasppi.md) — Raspberry Pi 4 NAS running OpenMediaVault at 192.168.39.30 (wired) / .31 (WiFi), not part of the cluster
- [manifests/](manifests/) — reference copies of manifests applied directly via
  `kubectl` (not stored as auto-deploying k3s manifests on any node — see
  cluster.md for why)
