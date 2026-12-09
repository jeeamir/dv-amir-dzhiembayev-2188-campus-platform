#!/usr/bin/env bash
# Server side of the rotation: SSM -> Kubernetes Secrets, ALTER ROLE app_rw, rolling restart.
#   sudo ops/apply-db-password.sh
set -euo pipefail

PREFIX="${PREFIX:-dv-amir-dzhiembayev-2188}"
NS="$PREFIX"
POD="$PREFIX-postgres-0"
KUBECTL="/usr/local/bin/k3s kubectl"
HERE="$(cd "$(dirname "$0")" && pwd)"

[ $# -eq 0 ] || { echo "usage: sudo $0" >&2; exit 2; }
[ "$(id -u)" -eq 0 ] || { echo "run as root (sudo)" >&2; exit 2; }

bash "$HERE/sync-secrets.sh"

NEW="$($KUBECTL -n "$NS" get secret "$PREFIX-app-secrets" -o jsonpath='{.data.db_password}' | base64 -d)"
if [ "${#NEW}" -lt 15 ] || ! [[ "$NEW" =~ [^A-Za-z0-9] ]]; then
  echo "password policy: the new app_rw password is rejected (>= 15 chars + symbol)" >&2
  exit 1
fi
printf '%s' "$NEW" | $KUBECTL -n "$NS" exec -i "$POD" -- bash -c \
  'pw="$(cat)"; psql -v ON_ERROR_STOP=1 -U postgres -d campus -v pw="$pw" <<< "ALTER ROLE app_rw PASSWORD :'"'"'pw'"'"';"'
unset NEW
echo "ALTER ROLE app_rw: done"

$KUBECTL -n "$NS" rollout restart "deployment/$PREFIX-app"
$KUBECTL -n "$NS" rollout status "deployment/$PREFIX-app" --timeout=180s
echo "rotation applied; the app reconnected with the new password"
