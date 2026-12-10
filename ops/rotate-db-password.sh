#!/usr/bin/env bash
# Rotates the app_rw password end to end. Run on your laptop:
#   SERVER_INSTANCE_ID=i-... ops/rotate-db-password.sh
# 1) new password (policy: >= 15 chars + symbol) -> SSM Parameter Store
# 2) on the server: SSM -> Kubernetes Secret, ALTER ROLE in PostgreSQL, restart the app
# 3) the app keeps answering /readyz with the new password
set -euo pipefail

PREFIX="${PREFIX:-dv-amir-dzhiembayev-2188}"
REGION="${AWS_REGION:-ap-southeast-2}"
[ -n "${SERVER_INSTANCE_ID:-}" ] || { echo "usage: SERVER_INSTANCE_ID=i-... $0" >&2; exit 2; }

NEW="$(printf '%sAa#%s' "$(openssl rand -hex 12)" "$(openssl rand -hex 4)")"
[ "${#NEW}" -ge 15 ] && [[ "$NEW" =~ [^A-Za-z0-9] ]] || { echo "generated password breaks the policy" >&2; exit 1; }

echo "== 1. new app_rw password -> SSM /$PREFIX/db_password (version before/after)"
aws ssm get-parameter --region "$REGION" --name "/$PREFIX/db_password" --query Parameter.Version --output text
aws ssm put-parameter --region "$REGION" --name "/$PREFIX/db_password" --type SecureString --value "$NEW" --overwrite \
  --query Version --output text
unset NEW

echo "== 2. apply it in the cluster"
"$(dirname "$0")/remote-run.sh" apply-db-password.sh
