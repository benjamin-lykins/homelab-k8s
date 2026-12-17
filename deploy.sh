#!/usr/bin/env bash
# Deploy a component's Helm release onto the homelab cluster.
#
#   ./deploy.sh <component> [diff|apply|template]
#
#   diff      (default) show what would change on the cluster (kubectl diff)
#   apply     helm upgrade --install
#   template  print the rendered manifests
#
# Components: longhorn, nfs, openbao, otf, forgejo
#
# Uses ./homelab.yaml as the kubeconfig unless KUBECONFIG is already set.
set -euo pipefail

cd "$(dirname "$0")"
export KUBECONFIG="${KUBECONFIG:-$PWD/homelab.yaml}"

component="${1:-}"
action="${2:-diff}"

values=(-f "$component/values.yaml")
repo_args=()
case "$component" in
  longhorn)
    release=longhorn; namespace=longhorn-system
    chart=longhorn; version=1.12.1
    repo_args=(--repo https://charts.longhorn.io)
    ;;
  nfs)
    release=csi-driver-nfs; namespace=kube-system
    chart=csi-driver-nfs; version=4.13.6
    repo_args=(--repo https://raw.githubusercontent.com/kubernetes-csi/csi-driver-nfs/master/charts)
    ;;
  openbao)
    release=openbao; namespace=openbao
    chart=openbao; version=0.30.2
    repo_args=(--repo https://openbao.github.io/openbao-helm)
    ;;
  otf)
    release=otfd; namespace=otf
    chart=./otf; version=0.1.0
    secrets=otf/secrets.yaml
    if [[ ! -f "$secrets" ]]; then
      # Reuse the site-admin token of a running install, else generate one.
      token="$(kubectl -n "$namespace" get deploy otfd \
        -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="OTF_SITE_TOKEN")].value}' 2>/dev/null || true)"
      [[ -n "$token" ]] || token="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 40)"
      (umask 077; printf 'otfd:\n  siteToken: "%s"\n' "$token" >"$secrets")
      echo "Wrote $secrets (site-admin token, gitignored)" >&2
    fi
    values+=(-f "$secrets")
    [[ -d otf/charts ]] || helm dependency build otf >&2
    ;;
  forgejo)
    release=forgejo; namespace=forgejo
    chart=./forgejo; version=0.1.0
    [[ -d forgejo/charts ]] || helm dependency build forgejo >&2
    ;;
  *)
    sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//' >&2
    exit 1
    ;;
esac

common=("$release" "$chart" --version "$version" "${repo_args[@]}" --namespace "$namespace" "${values[@]}")

case "$action" in
  template)
    helm template "${common[@]}" --dry-run=server --take-ownership --skip-tests
    ;;
  diff)
    # --dry-run=server lets templates lookup() existing Secrets, so the diff
    # shows the values that would really be applied.
    helm template "${common[@]}" --dry-run=server --take-ownership --skip-tests --no-hooks --is-upgrade \
      | kubectl diff --namespace "$namespace" -f - && echo "No changes."
    ;;
  apply)
    # --take-ownership lets a release adopt objects that already exist on the
    # cluster without Helm's ownership annotations (e.g. created by kubectl).
    helm upgrade --install "${common[@]}" --create-namespace --take-ownership \
      --wait --timeout 10m
    ;;
  *)
    echo "unknown action: $action (expected diff, apply or template)" >&2
    exit 1
    ;;
esac
