#!/usr/bin/env bash
# Deploys one image tag (git SHA or semver) to the cluster.
# Runs on the k3s server (as root); the CD workflow calls it through SSM.
#   sudo ops/deploy.sh <image-tag>        e.g. 3f2c1ab... or v0.1.0
# Rollback = run it again with the previous tag (or: kubectl rollout undo).
set -euo pipefail

PREFIX="${PREFIX:-dv-amir-dzhiembayev-2188}"
NS="$PREFIX"
KUBECTL="/usr/local/bin/k3s kubectl"
HERE="$(cd "$(dirname "$0")/.." && pwd)"

TAG="${1:-}"
if [ -z "$TAG" ]; then echo "usage: sudo $0 <image-tag>" >&2; exit 2; fi
if [ "$TAG" = "latest" ]; then echo "refusing to deploy 'latest': use a git SHA or a semver tag" >&2; exit 2; fi
[ "$(id -u)" -eq 0 ] || { echo "run as root (sudo)" >&2; exit 2; }

echo "== secrets from SSM"
bash "$HERE/ops/sync-secrets.sh"
echo "== ECR pull secret"
/usr/local/sbin/ecr-pull-secret.sh

echo "== apply manifests with image tag $TAG"
cd "$HERE/k8s"
sed -i "s|^    newTag: .*|    newTag: $TAG|; s|APP_VERSION=.*|APP_VERSION=$TAG|" kustomization.yaml
$KUBECTL apply -k .

echo "== wait for rollout"
$KUBECTL -n "$NS" rollout status "statefulset/$PREFIX-postgres" --timeout=300s
$KUBECTL -n "$NS" rollout status "deployment/$PREFIX-app" --timeout=300s
$KUBECTL -n "$NS" get pods -o wide
echo "deployed $TAG"
