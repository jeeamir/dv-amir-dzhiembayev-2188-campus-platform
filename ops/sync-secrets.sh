#!/usr/bin/env bash
# Runs on the k3s server (as root, via SSM). Reads the secrets from SSM Parameter
# Store with the node's IAM role and creates/updates the Kubernetes Secrets.
# Nothing secret is stored in git, in images or in CI logs.
set -euo pipefail

PREFIX="${PREFIX:-dv-amir-dzhiembayev-2188}"
NS="$PREFIX"
REGION="${AWS_REGION:-ap-southeast-2}"
AWS=/snap/bin/aws
KUBECTL="/usr/local/bin/k3s kubectl"

[ "$(id -u)" -eq 0 ] || { echo "usage: sudo $0   (on the k3s server)" >&2; exit 2; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

for name in db_superuser_password db_admin_password db_password db_ro_password grafana_admin_password secret_key; do
  value="$($AWS ssm get-parameter --region "$REGION" --name "/$PREFIX/$name" --with-decryption --query Parameter.Value --output text)"
  if [ "$value" = "CHANGE_ME" ]; then
    echo "SSM /$PREFIX/$name is still CHANGE_ME: run ops/init-secrets.sh on your laptop first" >&2
    exit 1
  fi
  printf '%s' "$value" > "$TMP/$name"
done

$KUBECTL get namespace "$NS" >/dev/null 2>&1 || $KUBECTL create namespace "$NS"

apply_secret() {
  local secret="$1"; shift
  local args=()
  for key in "$@"; do args+=("--from-file=$key=$TMP/$key"); done
  $KUBECTL -n "$NS" create secret generic "$secret" "${args[@]}" --dry-run=client -o yaml | $KUBECTL apply -f -
}

apply_secret "$PREFIX-db-secrets" db_superuser_password db_admin_password db_password db_ro_password
apply_secret "$PREFIX-app-secrets" db_password secret_key
apply_secret "$PREFIX-grafana-secrets" grafana_admin_password
echo "secrets synced from SSM into namespace $NS"
