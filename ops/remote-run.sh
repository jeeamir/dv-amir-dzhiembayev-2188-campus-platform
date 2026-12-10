#!/usr/bin/env bash
# Runs one ops script on the k3s server through SSM Run Command (no SSH) and prints its output.
#   SERVER_INSTANCE_ID=i-... ops/remote-run.sh backup.sh
#   SERVER_INSTANCE_ID=i-... ops/remote-run.sh restore.sh postgres/campus-....dump
set -euo pipefail

INSTANCE="${SERVER_INSTANCE_ID:-}"
REGION="${AWS_REGION:-ap-southeast-2}"
SCRIPT="${1:-}"
if [ -z "$INSTANCE" ] || [ -z "$SCRIPT" ]; then
  echo "usage: SERVER_INSTANCE_ID=i-... $0 <ops-script.sh> [args]" >&2
  exit 2
fi
shift
for v in "$SCRIPT" "$@"; do
  [[ "$v" =~ ^[A-Za-z0-9._/-]+$ ]] || { echo "invalid argument: $v" >&2; exit 2; }
done

REMOTE="set -eu; export HOME=/root; git -C /opt/recipe-book fetch --quiet origin; git -C /opt/recipe-book checkout --quiet --force origin/main; bash /opt/recipe-book/ops/$SCRIPT $*"
PARAMS="$(python3 -c 'import json,sys; print(json.dumps({"commands":[sys.argv[1]],"executionTimeout":["900"]}))' "$REMOTE")"
CMD_ID="$(aws ssm send-command --region "$REGION" --instance-ids "$INSTANCE" --document-name AWS-RunShellScript \
  --comment "ops $SCRIPT" --parameters "$PARAMS" --query Command.CommandId --output text)"

STATUS=Pending
for _ in $(seq 1 90); do
  STATUS="$(aws ssm get-command-invocation --region "$REGION" --command-id "$CMD_ID" --instance-id "$INSTANCE" \
    --query Status --output text 2>/dev/null || echo Pending)"
  case "$STATUS" in Success|Failed|Cancelled|TimedOut) break ;; esac
  sleep 5
done
aws ssm get-command-invocation --region "$REGION" --command-id "$CMD_ID" --instance-id "$INSTANCE" \
  --query StandardOutputContent --output text
if [ "$STATUS" != "Success" ]; then
  aws ssm get-command-invocation --region "$REGION" --command-id "$CMD_ID" --instance-id "$INSTANCE" \
    --query StandardErrorContent --output text >&2
  echo "remote $SCRIPT: $STATUS" >&2
  exit 1
fi
