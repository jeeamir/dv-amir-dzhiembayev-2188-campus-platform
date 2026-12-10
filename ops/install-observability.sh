#!/usr/bin/env bash
# Installs monitoring (kube-prometheus-stack) and logging (Fluent Bit -> CloudWatch) on the cluster.
# Runs on the k3s server (as root):   sudo ops/install-observability.sh
# Idempotent: run it again to apply changes from monitoring/*.
set -euo pipefail

PREFIX="${PREFIX:-dv-amir-dzhiembayev-2188}"
NS="$PREFIX-monitoring"
REGION="${AWS_REGION:-ap-southeast-2}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
KUBECTL="/usr/local/bin/k3s kubectl"
AWS=/snap/bin/aws
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml

[ $# -eq 0 ] || { echo "usage: sudo $0" >&2; exit 2; }
[ "$(id -u)" -eq 0 ] || { echo "run as root (sudo)" >&2; exit 2; }

if ! command -v helm >/dev/null; then
  echo "== install helm"
  curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
fi
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null
helm repo add fluent https://fluent.github.io/helm-charts >/dev/null
helm repo update >/dev/null

$KUBECTL get namespace "$NS" >/dev/null 2>&1 || $KUBECTL create namespace "$NS"

echo "== Grafana admin secret from SSM"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
printf 'admin' > "$TMP/admin-user"
$AWS ssm get-parameter --region "$REGION" --name "/$PREFIX/grafana_admin_password" --with-decryption \
  --query Parameter.Value --output text | tr -d '\n' > "$TMP/admin-password"
$KUBECTL -n "$NS" create secret generic "$PREFIX-grafana-admin" \
  --from-file=admin-user="$TMP/admin-user" --from-file=admin-password="$TMP/admin-password" \
  --dry-run=client -o yaml | $KUBECTL apply -f -

echo "== kube-prometheus-stack"
helm upgrade --install kps prometheus-community/kube-prometheus-stack -n "$NS" \
  -f "$HERE/monitoring/kube-prometheus-stack.values.yaml" --wait --timeout 15m

echo "== ServiceMonitors, alert rules, dashboard"
$KUBECTL apply -f "$HERE/monitoring/servicemonitors.yaml" -f "$HERE/monitoring/alerts.yaml"
$KUBECTL -n "$NS" create configmap "$PREFIX-dashboard" --from-file=recipe-book.json="$HERE/monitoring/dashboard.json" \
  --dry-run=client -o yaml | $KUBECTL label --local -f - grafana_dashboard=1 -o yaml | $KUBECTL apply -f -

echo "== Fluent Bit -> CloudWatch Logs"
helm upgrade --install fluent-bit fluent/fluent-bit -n "$NS" \
  -f "$HERE/monitoring/fluent-bit.values.yaml" --wait --timeout 5m

helm list -n "$NS"
$KUBECTL -n "$NS" get pods -o wide
echo "Grafana: http://<server-public-ip>/grafana  (user admin, password in SSM /$PREFIX/grafana_admin_password)"
