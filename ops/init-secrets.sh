#!/usr/bin/env bash
# Run ONCE on your laptop (AWS CLI with your admin profile).
# Replaces every CHANGE_ME placeholder in SSM Parameter Store with a strong
# random value that meets the variant policy (>= 15 chars, has a symbol).
# Values are never printed and never written to disk.
set -euo pipefail

PREFIX="${PREFIX:-dv-amir-dzhiembayev-2188}"
REGION="${AWS_REGION:-ap-southeast-2}"
MIN_LENGTH=15

usage() { echo "usage: $0            (no arguments; env: PREFIX, AWS_REGION)" >&2; exit 2; }
[ $# -eq 0 ] || usage
command -v aws >/dev/null || { echo "aws CLI not found" >&2; exit 1; }
command -v openssl >/dev/null || { echo "openssl not found" >&2; exit 1; }

gen_password() { printf '%sAa#%s' "$(openssl rand -hex 12)" "$(openssl rand -hex 4)"; }  # 35 chars: lower, upper, digit, symbol

check_password() {
  local pw="$1"
  [ "${#pw}" -ge "$MIN_LENGTH" ] && [[ "$pw" =~ [^A-Za-z0-9] ]]
}

for name in db_superuser_password db_admin_password db_password db_ro_password grafana_admin_password secret_key; do
  param="/$PREFIX/$name"
  current="$(aws ssm get-parameter --region "$REGION" --name "$param" --with-decryption --query Parameter.Value --output text)"
  if [ "$current" != "CHANGE_ME" ]; then
    echo "skip   $param (already set)"
    continue
  fi
  if [ "$name" = "secret_key" ]; then
    value="$(openssl rand -hex 32)"  # 64 chars, app needs >= 32
  else
    value="$(gen_password)"
    check_password "$value" || { echo "generated password breaks the policy" >&2; exit 1; }
  fi
  aws ssm put-parameter --region "$REGION" --name "$param" --type SecureString --value "$value" --overwrite >/dev/null
  echo "set    $param"
done
