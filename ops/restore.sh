#!/usr/bin/env bash
# Restores the database from a backup in S3 (the latest one by default).
# On the k3s server:   sudo ops/restore.sh [s3-key]
#   e.g.               sudo ops/restore.sh postgres/campus-20261210T042900Z.dump
set -euo pipefail

PREFIX="${PREFIX:-dv-amir-dzhiembayev-2188}"
NS="$PREFIX"
BUCKET="$PREFIX-db-backups"
REGION="${AWS_REGION:-ap-southeast-2}"
POD="$PREFIX-postgres-0"
KUBECTL="/usr/local/bin/k3s kubectl"
AWS=/snap/bin/aws

[ $# -le 1 ] || { echo "usage: sudo $0 [s3-key]" >&2; exit 2; }
[ "$(id -u)" -eq 0 ] || { echo "run as root (sudo)" >&2; exit 2; }

KEY="${1:-}"
if [ -z "$KEY" ]; then
  KEY="$($AWS s3 ls "s3://$BUCKET/postgres/" --region "$REGION" | sort | tail -n 1 | awk '{print "postgres/" $4}')"
fi
if [ -z "$KEY" ] || [ "$KEY" = "postgres/" ]; then
  echo "no backup found in s3://$BUCKET/postgres/" >&2
  exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
echo "== download s3://$BUCKET/$KEY"
$AWS s3 cp "s3://$BUCKET/$KEY" "$TMP/campus.dump" --region "$REGION"

echo "== restore into database campus (as the owner role admin)"
$KUBECTL -n "$NS" exec -i "$POD" -- pg_restore -U admin -d campus --clean --if-exists --no-owner --role=admin \
  < "$TMP/campus.dump"

echo "== rows in recipes after restore"
$KUBECTL -n "$NS" exec "$POD" -- psql -U admin -d campus -tAc "SELECT count(*) FROM recipes"
echo "restored $KEY"
