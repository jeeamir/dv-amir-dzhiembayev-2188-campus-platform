#!/usr/bin/env bash
# Runs on a CI runner (or your laptop): asks the k3s server, through SSM Run Command,
# to check out the repo at <git-ref> and run ops/deploy.sh <image-tag>.
# No SSH, no open Kubernetes API, no kubeconfig in CI.
#   SERVER_INSTANCE_ID=i-... ops/remote-deploy.sh <image-tag> [git-ref]
set -euo pipefail

TAG="${1:-}"
REF="${2:-origin/main}"
INSTANCE="${SERVER_INSTANCE_ID:-}"
REGION="${AWS_REGION:-ap-southeast-2}"
REPO_URL="${REPO_URL:-https://github.com/jeeamir/dv-amir-dzhiembayev-2188-campus-platform.git}"

if [ -z "$TAG" ] || [ -z "$INSTANCE" ]; then
  echo "usage: SERVER_INSTANCE_ID=i-... $0 <image-tag> [git-ref]" >&2
  exit 2
fi
# Only safe characters go into the remote command.
for v in "$TAG" "$REF"; do
  [[ "$v" =~ ^[A-Za-z0-9._/-]+$ ]] || { echo "invalid tag/ref: $v" >&2; exit 2; }
done

REMOTE=$(cat <<EOS
set -eu
export HOME=/root
if [ ! -d /opt/recipe-book/.git ]; then git clone --quiet $REPO_URL /opt/recipe-book; fi
git -C /opt/recipe-book fetch --quiet --tags --force origin
git -C /opt/recipe-book checkout --quiet --force $REF
bash /opt/recipe-book/ops/deploy.sh $TAG
EOS
)
PARAMS="$(python3 -c 'import json,sys; print(json.dumps({"commands":[sys.argv[1]],"executionTimeout":["900"]}))' "$REMOTE")"

CMD_ID="$(aws ssm send-command --region "$REGION" --instance-ids "$INSTANCE" \
  --document-name AWS-RunShellScript --comment "deploy $TAG" \
  --parameters "$PARAMS" --query Command.CommandId --output text)"
echo "SSM command $CMD_ID: deploying $TAG (ref $REF) on $INSTANCE"

STATUS=Pending
for _ in $(seq 1 90); do
  STATUS="$(aws ssm get-command-invocation --region "$REGION" --command-id "$CMD_ID" \
    --instance-id "$INSTANCE" --query Status --output text 2>/dev/null || echo Pending)"
  case "$STATUS" in Success|Failed|Cancelled|TimedOut) break ;; esac
  sleep 10
done

aws ssm get-command-invocation --region "$REGION" --command-id "$CMD_ID" --instance-id "$INSTANCE" \
  --query StandardOutputContent --output text || true
if [ "$STATUS" != "Success" ]; then
  aws ssm get-command-invocation --region "$REGION" --command-id "$CMD_ID" --instance-id "$INSTANCE" \
    --query StandardErrorContent --output text >&2 || true
  echo "deploy failed: $STATUS" >&2
  exit 1
fi
