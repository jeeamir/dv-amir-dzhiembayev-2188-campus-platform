#!/usr/bin/env bash
# Runs a backup NOW (same job as the nightly CronJob) and lists the backups in S3.
# On the k3s server:   sudo ops/backup.sh
set -euo pipefail

PREFIX="${PREFIX:-dv-amir-dzhiembayev-2188}"
NS="$PREFIX"
BUCKET="$PREFIX-db-backups"
REGION="${AWS_REGION:-ap-southeast-2}"
KUBECTL="/usr/local/bin/k3s kubectl"
AWS=/snap/bin/aws

[ $# -eq 0 ] || { echo "usage: sudo $0   (no arguments)" >&2; exit 2; }
[ "$(id -u)" -eq 0 ] || { echo "run as root (sudo)" >&2; exit 2; }

JOB="$PREFIX-db-backup-manual-$(date -u +%H%M%S)"
$KUBECTL -n "$NS" create job "$JOB" --from="cronjob/$PREFIX-db-backup"
if ! $KUBECTL -n "$NS" wait --for=condition=complete "job/$JOB" --timeout=300s; then
  echo "backup job $JOB failed:" >&2
  $KUBECTL -n "$NS" logs "job/$JOB" --all-containers >&2 || true
  exit 1
fi
$KUBECTL -n "$NS" logs "job/$JOB" --all-containers
echo "== backups in s3://$BUCKET/postgres/"
$AWS s3 ls "s3://$BUCKET/postgres/" --region "$REGION"
